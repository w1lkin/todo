import { describe, expect, it } from 'vitest'
import {
  LIMITS,
  base32Decode,
  base32Encode,
  normalizeKey,
  parseClientMessage,
  parseOps,
  parseStampMs,
  spaceIdForKey,
} from '../src/protocol'

// Cross-platform test vector (also asserted in Swift SyncCryptoTests):
// key bytes = [0x10,0x21,0x32,0x43,0x54,0x65,0x76,0x87,0x98,0xA9,0xBA,0xCB,0xDC,0xED,0xFE,0x0F]
const VECTOR_BYTES = Uint8Array.from([
  0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xa9, 0xba, 0xcb, 0xdc, 0xed, 0xfe, 0x0f,
])
const VECTOR_KEY = '20GK4GTMCNV8F659QB5XSVFY1W'
const VECTOR_SPACE_ID = 'fe59c1e129ae2ab78126e2b0eca377d6'

const validOp = (overrides: Record<string, unknown> = {}) => ({
  opId: 'devA:1',
  entity: 'task',
  entityId: '11111111-1111-1111-1111-111111111111',
  stamp: '1767000000000.00000.devA',
  fields: { title: 'buy milk', dueDate: null },
  ...overrides,
})

describe('protocol key utils', () => {
  it('encodes/decodes Crockford base32 vector', () => {
    expect(base32Encode(VECTOR_BYTES)).toBe(VECTOR_KEY)
    expect(Array.from(base32Decode(VECTOR_KEY)!)).toEqual(Array.from(VECTOR_BYTES))
  })

  it('normalizes keys (case, dashes, spaces, ambiguous chars)', () => {
    const dirty = ' 20gk4-gtmcn-v8f65-9qb5x-svfyi-w '
    expect(normalizeKey(dirty)).toBe(VECTOR_KEY)
    expect(normalizeKey('OOOOO-OOOOO-00000-00000-00000-0')).toBe('00000000000000000000000000')
    expect(normalizeKey('ILLI1-11111-11111-11111-11111-1')).toBe('11111111111111111111111111')
    expect(normalizeKey('too-short')).toBeNull()
    expect(normalizeKey('20GK4GTMCNV8F659QB5XSVFY1*')).toBeNull()
    expect(normalizeKey('')).toBeNull()
  })

  it('derives deterministic spaceId vector', async () => {
    expect(await spaceIdForKey(VECTOR_KEY)).toBe(VECTOR_SPACE_ID)
    expect(await spaceIdForKey(VECTOR_KEY.toLowerCase())).toBe(VECTOR_SPACE_ID)
    expect(await spaceIdForKey('not-a-key')).toBeNull()
  })

  it('rejects non-canonical padding in decode', () => {
    // last char flipped to a value with non-zero padding bits (key ends with W = 28 = 11100b,
    // replace with 29 = 11101b so low 2 bits are non-zero)
    const raw = VECTOR_KEY.slice(0, 25) + 'X'
    expect(base32Decode(raw)).toBeNull()
  })
})

describe('stamp parsing', () => {
  it('parses leading ms', () => {
    expect(parseStampMs('1767000000000.00000.devA')).toBe(1767000000000)
    expect(parseStampMs('001767000000.00000.devA')).toBeNull()
    expect(parseStampMs('001767000000000.0000.devA')).toBeNull()
  })
})

describe('parseOps', () => {
  it('accepts a valid batch', () => {
    const ops = parseOps([validOp(), validOp({ opId: 'devA:2' })], LIMITS.httpPushOps)
    expect(ops).toHaveLength(2)
    expect(ops![0].fields).toEqual({ title: 'buy milk', dueDate: null })
  })

  it('accepts empty array', () => {
    expect(parseOps([], LIMITS.wsPushOps)).toEqual([])
  })

  it.each([
    ['non-array', {}],
    ['bad entity', [validOp({ entity: 'user' })]],
    ['missing field', [{ opId: 'd:1', entity: 'task', entityId: 'e', stamp: 'x', fields: {} }]],
    ['fields not object', [validOp({ fields: [] })]],
    ['opId too long', [validOp({ opId: 'a'.repeat(129) })]],
    ['bad stamp', [validOp({ stamp: '1767000000000.devA' })]],
    ['too many fields', [validOp({ fields: Object.fromEntries(Array.from({ length: 65 }, (_, i) => [`f${i}`, i])) })]],
  ])('rejects %s', (_name, raw) => {
    expect(parseOps(raw, LIMITS.httpPushOps)).toBeNull()
  })

  it('rejects over-limit batch', () => {
    const batch = Array.from({ length: LIMITS.wsPushOps + 1 }, (_, i) => validOp({ opId: `devA:${i}` }))
    expect(parseOps(batch, LIMITS.wsPushOps)).toBeNull()
  })
})

describe('parseClientMessage', () => {
  it('parses hello', () => {
    const msg = parseClientMessage(JSON.stringify({ t: 'hello', key: VECTOR_KEY, deviceId: 'devA', since: 12 }))
    expect(msg).toEqual({ t: 'hello', key: VECTOR_KEY, deviceId: 'devA', since: 12 })
  })

  it('parses push', () => {
    const msg = parseClientMessage(JSON.stringify({ t: 'push', ops: [validOp()] }))
    expect(msg).not.toBeNull()
    expect(msg!.t).toBe('push')
  })

  it.each([
    ['invalid json', '{'],
    ['unknown type', JSON.stringify({ t: 'bye' })],
    ['negative since', JSON.stringify({ t: 'hello', key: VECTOR_KEY, deviceId: 'd', since: -1 })],
    ['float since', JSON.stringify({ t: 'hello', key: VECTOR_KEY, deviceId: 'd', since: 1.5 })],
    ['empty device', JSON.stringify({ t: 'hello', key: VECTOR_KEY, deviceId: '', since: 0 })],
    ['empty push', JSON.stringify({ t: 'push', ops: [] })],
    ['push too many', JSON.stringify({ t: 'push', ops: Array.from({ length: 201 }, (_, i) => validOp({ opId: `d:${i}` })) })],
  ])('rejects %s', (_name, raw) => {
    expect(parseClientMessage(raw)).toBeNull()
  })
})
