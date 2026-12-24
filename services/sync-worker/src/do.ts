import { DurableObject } from 'cloudflare:workers'
import {
  LIMITS,
  parseClientMessage,
  parseOps,
  parseStampMs,
  spaceIdForKey,
  type AckedOp,
  type StoredOp,
  type SyncOp,
} from './protocol'

export interface Env {
  SYNC_DO: DurableObjectNamespace
}

const SPACE_PATH_RE = /^\/v1\/spaces\/([0-9a-f]{32})\/(sync|ws)$/
const CLOCK_SKEW_LIMIT_MS = 10 * 60 * 1000
const HISTORY_PAGE = 200

interface OpRow extends Record<string, SqlStorageValue> {
  seq: number
  op_id: string
  entity: string
  entity_id: string
  stamp: string
  payload: string
}

interface SocketAttachment {
  authed: boolean
  spaceId: string
  deviceId: string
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
    const spaceId = match[1]
    const action = match[2]

    if (action === 'sync') {
      if (req.method === 'GET') return this.handlePull(url)
      if (req.method === 'POST') return this.handlePush(req)
      return json({ error: 'method_not_allowed' }, 405)
    }
    return this.handleWebSocket(req, spaceId)
  }

  // MARK: HTTP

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
    const acked = this.insertOps(ops)
    const stored: StoredOp[] = ops.map((op, i) => ({ seq: acked[i].seq as number, ...op }))
    this.broadcastOps(null, stored)
    return json({ acked })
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

  private acceptPush(ops: SyncOp[]): { acked: AckedOp[]; stored: StoredOp[] } {
    const limit = Date.now() + CLOCK_SKEW_LIMIT_MS
    const acked: AckedOp[] = []
    const stored: StoredOp[] = []
    for (const op of ops) {
      const ms = parseStampMs(op.stamp)
      if (ms === null || ms > limit) {
        acked.push({ opId: op.opId, seq: null, error: 'clock_skew' })
        continue
      }
      const [ack] = this.insertOps([op])
      acked.push(ack)
      stored.push({ seq: ack.seq as number, ...op })
    }
    return { acked, stored }
  }

  headSeq(): number {
    const row = this.sql
      .exec<Record<string, SqlStorageValue>>('SELECT COALESCE(MAX(seq), 0) AS head FROM ops')
      .one()
    return Number(row.head ?? 0)
  }

  // MARK: WebSocket (Hibernation API)

  private handleWebSocket(req: Request, spaceId: string): Response {
    if ((req.headers.get('Upgrade') ?? '').toLowerCase() !== 'websocket') {
      return json({ error: 'upgrade_required' }, 426)
    }
    const pair = new WebSocketPair()
    const client = pair[0]
    const server = pair[1]
    // Hibernation API: the runtime keeps the socket attached across hibernation.
    this.ctx.acceptWebSocket(server)
    server.serializeAttachment({ authed: false, spaceId, deviceId: '' } satisfies SocketAttachment)
    return new Response(null, { status: 101, webSocket: client })
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    const text = typeof message === 'string' ? message : new TextDecoder().decode(message)
    if (new TextEncoder().encode(text).byteLength > LIMITS.wsMessageBytes) {
      this.closeSocket(ws, 1009, 'message_too_big')
      return
    }

    const attachment = this.attachmentOf(ws)
    if (!attachment) {
      this.closeSocket(ws, 4401, 'unauthorized')
      return
    }

    let raw: unknown
    try {
      raw = JSON.parse(text)
    } catch {
      if (!attachment.authed) this.closeSocket(ws, 4401, 'unauthorized')
      else ws.send(JSON.stringify({ t: 'error', error: 'invalid_json' }))
      return
    }

    if (!attachment.authed) {
      await this.handleHello(ws, raw, attachment)
      return
    }

    if (
      typeof raw === 'object' &&
      raw !== null &&
      (raw as { t?: unknown }).t === 'push' &&
      Array.isArray((raw as { ops?: unknown }).ops) &&
      ((raw as { ops: unknown[] }).ops.length > LIMITS.wsPushOps)
    ) {
      ws.send(JSON.stringify({ t: 'error', error: 'too_many_ops' }))
      return
    }

    const msg = parseClientMessage(text)
    if (!msg || msg.t !== 'push') {
      ws.send(JSON.stringify({ t: 'error', error: 'invalid_message' }))
      return
    }

    const { acked, stored } = this.acceptPush(msg.ops)
    ws.send(JSON.stringify({ t: 'ack', acked }))
    this.broadcastOps(ws, stored)
  }

  private async handleHello(
    ws: WebSocket,
    raw: unknown,
    attachment: SocketAttachment,
  ): Promise<void> {
    const text = JSON.stringify(raw)
    const msg = parseClientMessage(text)
    if (!msg || msg.t !== 'hello') {
      this.closeSocket(ws, 4401, 'unauthorized')
      return
    }
    const derived = await spaceIdForKey(msg.key)
    if (derived !== attachment.spaceId) {
      this.closeSocket(ws, 4401, 'unauthorized')
      return
    }
    ws.serializeAttachment({
      authed: true,
      spaceId: attachment.spaceId,
      deviceId: msg.deviceId,
    } satisfies SocketAttachment)
    ws.send(JSON.stringify({ t: 'welcome', head: this.headSeq() }))
    await this.streamSince(ws, msg.since)
  }

  private async streamSince(ws: WebSocket, since: number): Promise<void> {
    let cursor = since
    for (;;) {
      const rows = this.sql
        .exec<OpRow>(
          'SELECT seq, op_id, entity, entity_id, stamp, payload FROM ops WHERE seq > ? ORDER BY seq ASC LIMIT ?',
          cursor,
          HISTORY_PAGE,
        )
        .toArray()
      if (rows.length === 0) break
      const ops = rows.map(shapeStoredOp)
      ws.send(JSON.stringify({ t: 'ops', ops }))
      cursor = ops[ops.length - 1].seq
      if (rows.length < HISTORY_PAGE) break
    }
  }

  private broadcastOps(exclude: WebSocket | null, ops: StoredOp[]): void {
    if (ops.length === 0) return
    const payload = JSON.stringify({ t: 'ops', ops })
    for (const socket of this.ctx.getWebSockets()) {
      if (socket === exclude) continue
      const attachment = this.attachmentOf(socket)
      if (!attachment || !attachment.authed) continue
      try {
        socket.send(payload)
      } catch {
        // Socket closed between enumeration and send; the client will reconnect.
      }
    }
  }

  private attachmentOf(ws: WebSocket): SocketAttachment | null {
    const raw = ws.deserializeAttachment() as Partial<SocketAttachment> | null
    if (!raw || typeof raw.spaceId !== 'string') return null
    return {
      authed: raw.authed === true,
      spaceId: raw.spaceId,
      deviceId: typeof raw.deviceId === 'string' ? raw.deviceId : '',
    }
  }

  private closeSocket(ws: WebSocket, code: number, reason: string): void {
    try {
      ws.close(code, reason)
    } catch {
      // Already closed.
    }
  }

  webSocketClose(_ws: WebSocket, _code: number, _reason: string, _wasClean: boolean): void {
    // Nothing to clean up: all sync state lives in the ops table.
  }

  webSocketError(_ws: WebSocket, _error: unknown): void {
    // Socket errors are followed by webSocketClose; client reconnects.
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
