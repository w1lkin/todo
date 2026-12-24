import { DurableObject } from 'cloudflare:workers'
import {
  LIMITS,
  parseOps,
  parseStampMs,
  type AckedOp,
  type StoredOp,
  type SyncOp,
} from './protocol'

export interface Env {
  SYNC_DO: DurableObjectNamespace
}

const SPACE_PATH_RE = /^\/v1\/spaces\/([0-9a-f]{32})\/(sync|ws)$/
const CLOCK_SKEW_LIMIT_MS = 10 * 60 * 1000

interface OpRow extends Record<string, SqlStorageValue> {
  seq: number
  op_id: string
  entity: string
  entity_id: string
  stamp: string
  payload: string
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  })
}

function parseNonNegativeInt(raw: string | null, fallback: number): number | null {
  if (raw === null || raw === '') return fallback
  if (!/^\d+$/.test(raw)) return null
  const n = Number.parseInt(raw, 10)
  return Number.isSafeInteger(n) ? n : null
}

export class SyncDO extends DurableObject<Env> {
  private sql: SqlStorage

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env)
    this.sql = ctx.storage.sql
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS ops (
        seq        INTEGER PRIMARY KEY AUTOINCREMENT,
        op_id      TEXT NOT NULL UNIQUE,
        entity     TEXT NOT NULL,
        entity_id  TEXT NOT NULL,
        stamp      TEXT NOT NULL,
        payload    TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
    `)
  }

  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url)
    const match = url.pathname.match(SPACE_PATH_RE)
    if (!match) return json({ error: 'not_found' }, 404)
    const action = match[2]

    if (action === 'sync') {
      if (req.method === 'GET') return this.handlePull(url)
      if (req.method === 'POST') return this.handlePush(req)
      return json({ error: 'method_not_allowed' }, 405)
    }
    return json({ error: 'not_implemented' }, 501)
  }

  private handlePull(url: URL): Response {
    const since = parseNonNegativeInt(url.searchParams.get('since'), 0)
    const requestedLimit = parseNonNegativeInt(url.searchParams.get('limit'), 200)
    if (since === null || requestedLimit === null || requestedLimit < 1) {
      return json({ error: 'invalid_query' }, 400)
    }
    const limit = Math.min(requestedLimit, 500)
    const rows = this.sql
      .exec<OpRow>(
        'SELECT seq, op_id, entity, entity_id, stamp, payload FROM ops WHERE seq > ? ORDER BY seq ASC LIMIT ?',
        since,
        limit + 1,
      )
      .toArray()
    const hasMore = rows.length > limit
    const page = hasMore ? rows.slice(0, limit) : rows
    const ops = page.map(shapeStoredOp)
    const next = ops.length > 0 ? ops[ops.length - 1].seq : since
    return json({ ops, next, hasMore })
  }

  private async handlePush(req: Request): Promise<Response> {
    const contentLength = req.headers.get('content-length')
    if (contentLength && Number.parseInt(contentLength, 10) > LIMITS.httpBodyBytes) {
      return json({ error: 'payload_too_large' }, 413)
    }
    const raw = await req.arrayBuffer()
    if (raw.byteLength > LIMITS.httpBodyBytes) {
      return json({ error: 'payload_too_large' }, 413)
    }
    let body: unknown
    try {
      body = JSON.parse(new TextDecoder().decode(raw))
    } catch {
      return json({ error: 'invalid_json' }, 400)
    }
    if (typeof body !== 'object' || body === null || Array.isArray(body)) {
      return json({ error: 'invalid_body' }, 400)
    }
    const rawOps = (body as { ops?: unknown }).ops
    if (Array.isArray(rawOps) && rawOps.length > LIMITS.httpPushOps) {
      return json({ error: 'payload_too_large' }, 413)
    }
    const ops = parseOps(rawOps, LIMITS.httpPushOps)
    if (!ops) return json({ error: 'invalid_ops' }, 400)
    if (this.hasClockSkew(ops)) return json({ error: 'clock_skew' }, 400)
    return json({ acked: this.insertOps(ops) })
  }

  private hasClockSkew(ops: SyncOp[]): boolean {
    const limit = Date.now() + CLOCK_SKEW_LIMIT_MS
    for (const op of ops) {
      const ms = parseStampMs(op.stamp)
      if (ms === null || ms > limit) return true
    }
    return false
  }

  /**
   * Append ops idempotently; each new op writes exactly one row.
   * Duplicates are resolved with a read first so `seq` stays contiguous on retries.
   */
  insertOps(ops: SyncOp[]): AckedOp[] {
    const now = Date.now()
    const acked: AckedOp[] = []
    for (const op of ops) {
      const existing = this.sql
        .exec<Record<string, SqlStorageValue>>('SELECT seq FROM ops WHERE op_id = ?', op.opId)
        .toArray()
      if (existing.length > 0) {
        acked.push({ opId: op.opId, seq: existing[0].seq as number })
        continue
      }
      const inserted = this.sql
        .exec<Record<string, SqlStorageValue>>(
          `INSERT INTO ops(op_id, entity, entity_id, stamp, payload, created_at)
           VALUES(?, ?, ?, ?, ?, ?)
           RETURNING seq`,
          op.opId,
          op.entity,
          op.entityId,
          op.stamp,
          JSON.stringify(op.fields),
          now,
        )
        .one()
      acked.push({ opId: op.opId, seq: inserted.seq as number })
    }
    return acked
  }

  headSeq(): number {
    return this.sql.exec<{ head: number }>('SELECT COALESCE(MAX(seq), 0) AS head FROM ops').one().head
  }
}

function shapeStoredOp(row: OpRow): StoredOp {
  return {
    seq: row.seq,
    opId: row.op_id,
    entity: row.entity as StoredOp['entity'],
    entityId: row.entity_id,
    stamp: row.stamp,
    fields: JSON.parse(row.payload) as Record<string, unknown>,
  }
}
