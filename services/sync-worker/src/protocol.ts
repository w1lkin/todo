// Wire protocol shared by Worker, Swift and web clients.
// Keep in sync with spec §4/§6 and `TodoCore/Sync/SyncOp.swift`.

export type EntityKind = 'list' | 'list_group' | 'task' | 'step'

export const ENTITY_KINDS: readonly EntityKind[] = ['list', 'list_group', 'task', 'step']

export interface SyncOp {
  opId: string
  entity: EntityKind
  entityId: string
  stamp: string
  fields: Record<string, unknown>
}

export interface StoredOp extends SyncOp {
  seq: number
}

export interface AckedOp {
  opId: string
  seq: number | null
  error?: string
}

export type ClientMessage =
  | { t: 'hello'; key: string; deviceId: string; since: number }
  | { t: 'push'; ops: SyncOp[] }

export type ServerMessage =
  | { t: 'welcome'; head: number }
  | { t: 'ops'; ops: StoredOp[] }
  | { t: 'ack'; acked: AckedOp[] }
  | { t: 'error'; error: string }

export const LIMITS = {
  wsPushOps: 200,
  wsMessageBytes: 256 * 1024,
  httpPushOps: 500,
  httpBodyBytes: 512 * 1024,
  fieldCount: 64,
} as const

const CROCKFORD = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
const STAMP_RE = /^\d{13}\.\d{5}\.[0-9A-Za-z_-]{1,64}$/

/** Normalize a user-entered key: strip whitespace/dashes, uppercase, Crockford aliases. */
export function normalizeKey(input: string): string | null {
  if (typeof input !== 'string') return null
  let s = input.trim().toUpperCase().replace(/[\s-]/g, '')
  s = s.replace(/[IL]/g, '1').replace(/O/g, '0')
  if (s.length !== 26) return null
  for (const ch of s) {
    if (!CROCKFORD.includes(ch)) return null
  }
  return s
}

export function base32Encode(bytes: Uint8Array): string {
  let bits = 0
  let value = 0
  let out = ''
  for (const b of bytes) {
    value = (value << 8) | b
    bits += 8
    while (bits >= 5) {
      out += CROCKFORD[(value >>> (bits - 5)) & 31]
      bits -= 5
    }
  }
  if (bits > 0) out += CROCKFORD[(value << (5 - bits)) & 31]
  return out
}

export function base32Decode(text: string): Uint8Array | null {
  const s = normalizeKey(text)
  if (!s) return null
  const bytes: number[] = []
  let bits = 0
  let value = 0
  for (const ch of s) {
    value = (value << 5) | CROCKFORD.indexOf(ch)
    bits += 5
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 0xff)
      bits -= 8
    }
    value &= (1 << bits) - 1
  }
  // Canonical padding: leftover bits must be zero (26 chars => 2 leftover bits).
  if (bits > 0 && (value & ((1 << bits) - 1)) !== 0) return null
  return Uint8Array.from(bytes)
}

/** spaceId = lower(hex(SHA-256(16 raw key bytes)))[0..32]; null for invalid keys. */
export async function spaceIdForKey(key: string): Promise<string | null> {
  const bytes = base32Decode(key)
  if (!bytes || bytes.length !== 16) return null
  const buf = bytes.slice().buffer as ArrayBuffer
  const digest = await crypto.subtle.digest('SHA-256', buf)
  const hex = Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')
  return hex.slice(0, 32)
}

export function parseStampMs(stamp: string): number | null {
  if (!STAMP_RE.test(stamp)) return null
  return Number.parseInt(stamp.slice(0, 13), 10)
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v)
}

export function parseOp(raw: unknown): SyncOp | null {
  if (!isPlainObject(raw)) return null
  const { opId, entity, entityId, stamp, fields } = raw
  if (typeof opId !== 'string' || opId.length === 0 || opId.length > 128) return null
  if (typeof entity !== 'string' || !ENTITY_KINDS.includes(entity as EntityKind)) return null
  if (typeof entityId !== 'string' || entityId.length === 0 || entityId.length > 128) return null
  if (typeof stamp !== 'string' || !STAMP_RE.test(stamp)) return null
  if (!isPlainObject(fields)) return null
  if (Object.keys(fields).length > LIMITS.fieldCount) return null
  return { opId, entity: entity as EntityKind, entityId, stamp, fields }
}

/** Parse an ops array; rejects (null) when not an array, too many ops, or any invalid op. */
export function parseOps(raw: unknown, max: number): SyncOp[] | null {
  if (!Array.isArray(raw) || raw.length > max) return null
  const out: SyncOp[] = []
  for (const item of raw) {
    const op = parseOp(item)
    if (!op) return null
    out.push(op)
  }
  return out
}

export function parseClientMessage(raw: string): ClientMessage | null {
  let data: unknown
  try {
    data = JSON.parse(raw)
  } catch {
    return null
  }
  if (!isPlainObject(data)) return null
  if (data.t === 'hello') {
    const { key, deviceId, since } = data
    if (typeof key !== 'string' || key.length === 0 || key.length > 128) return null
    if (typeof deviceId !== 'string' || deviceId.length === 0 || deviceId.length > 64) return null
    if (typeof since !== 'number' || !Number.isInteger(since) || since < 0) return null
    return { t: 'hello', key, deviceId, since }
  }
  if (data.t === 'push') {
    const ops = parseOps(data.ops, LIMITS.wsPushOps)
    if (!ops || ops.length === 0) return null
    return { t: 'push', ops }
  }
  return null
}
