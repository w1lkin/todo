import { SELF } from 'cloudflare:test'
import { describe, expect, it } from 'vitest'
import { base32Encode, spaceIdForKey } from '../src/protocol'

// The plugin shares DO storage across tests in this file, so each test gets a fresh random space.
async function newSpace(): Promise<{ spaceId: string; key: string }> {
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  const key = base32Encode(bytes)
  const spaceId = await spaceIdForKey(key)
  if (!spaceId) throw new Error('failed to derive spaceId')
  return { spaceId, key }
}

function stamp(ms: number, counter = 0, device = 'devA'): string {
  return `${String(ms).padStart(13, '0')}.${String(counter).padStart(5, '0')}.${device}`
}

function makeOp(i: number, overrides: Record<string, unknown> = {}) {
  return {
    opId: `devA:${i}`,
    entity: 'task',
    entityId: `task-${i}`,
    stamp: stamp(Date.now(), i),
    fields: { title: `task ${i}` },
    ...overrides,
  }
}

function syncUrl(spaceId: string, query = ''): string {
  return `https://example.com/v1/spaces/${spaceId}/sync${query}`
}

function postOps(spaceId: string, key: string | null, ops: unknown) {
  const headers: Record<string, string> = { 'content-type': 'application/json' }
  if (key !== null) headers.Authorization = `Bearer ${key}`
  return SELF.fetch(syncUrl(spaceId), { method: 'POST', headers, body: JSON.stringify({ ops }) })
}

function pull(spaceId: string, key: string, query = '') {
  return SELF.fetch(syncUrl(spaceId, query), { headers: { Authorization: `Bearer ${key}` } })
}

describe('HTTP auth', () => {
  it('rejects missing or mismatched Authorization', async () => {
    const a = await newSpace()
    const b = await newSpace()
    expect((await pull(a.spaceId, b.key)).status).toBe(401)
    expect((await SELF.fetch(syncUrl(a.spaceId))).status).toBe(401)
    expect((await postOps(a.spaceId, null, [])).status).toBe(401)
    expect((await SELF.fetch('https://example.com/unknown')).status).toBe(404)
  })

  it('pulls empty space', async () => {
    const { spaceId, key } = await newSpace()
    const res = await pull(spaceId, key, '?since=0&limit=200')
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ ops: [], next: 0, hasMore: false })
  })
})

describe('HTTP sync API', () => {
  it('appends ops with increasing seq and returns them incrementally', async () => {
    const { spaceId, key } = await newSpace()
    const ops = [makeOp(1), makeOp(2), makeOp(3)]
    const pushRes = await postOps(spaceId, key, ops)
    expect(pushRes.status).toBe(200)
    expect(await pushRes.json()).toEqual({
      acked: ops.map((op, i) => ({ opId: op.opId, seq: i + 1 })),
    })

    const page = await (await pull(spaceId, key, '?since=1')).json<{
      ops: Array<{ seq: number; opId: string; fields: Record<string, unknown> }>
      next: number
      hasMore: boolean
    }>()
    expect(page.ops.map((o) => o.seq)).toEqual([2, 3])
    expect(page.ops[0].opId).toBe('devA:2')
    expect(page.ops[0].fields).toEqual({ title: 'task 2' })
    expect(page.next).toBe(3)
    expect(page.hasMore).toBe(false)
  })

  it('is idempotent on duplicate opIds', async () => {
    const { spaceId, key } = await newSpace()
    const ops = [makeOp(1), makeOp(2), makeOp(3)]
    await postOps(spaceId, key, ops)
    const retry = await postOps(spaceId, key, ops)
    expect(retry.status).toBe(200)
    expect(await retry.json()).toEqual({
      acked: ops.map((op, i) => ({ opId: op.opId, seq: i + 1 })),
    })
    const all = await (await pull(spaceId, key)).json<{ ops: unknown[] }>()
    expect(all.ops).toHaveLength(3)

    const mixed = await postOps(spaceId, key, [makeOp(2), makeOp(4)])
    expect(await mixed.json()).toEqual({
      acked: [
        { opId: 'devA:2', seq: 2 },
        { opId: 'devA:4', seq: 4 },
      ],
    })
  })

  it('paginates with limit and hasMore', async () => {
    const { spaceId, key } = await newSpace()
    const ops = Array.from({ length: 5 }, (_, i) => makeOp(i + 1))
    await postOps(spaceId, key, ops)

    let since = 0
    const seen: number[] = []
    let pages = 0
    for (;;) {
      const page = await (await pull(spaceId, key, `?since=${since}&limit=2`)).json<{
        ops: Array<{ seq: number }>
        next: number
        hasMore: boolean
      }>()
      pages += 1
      seen.push(...page.ops.map((o) => o.seq))
      since = page.next
      if (!page.hasMore) break
    }
    expect(pages).toBe(3)
    expect(seen).toEqual([1, 2, 3, 4, 5])
  })

  it('rejects oversized batches and bodies with 413', async () => {
    const { spaceId, key } = await newSpace()
    const tooMany = Array.from({ length: 501 }, (_, i) => makeOp(i + 1))
    expect((await postOps(spaceId, key, tooMany)).status).toBe(413)

    const huge = makeOp(1, { fields: { notes: 'x'.repeat(600 * 1024) } })
    expect((await postOps(spaceId, key, [huge])).status).toBe(413)
  })

  it('rejects invalid payloads with 400', async () => {
    const { spaceId, key } = await newSpace()
    expect((await postOps(spaceId, key, 'nope')).status).toBe(400)
    const bad = await SELF.fetch(syncUrl(spaceId), {
      method: 'POST',
      headers: { Authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: '{bad json',
    })
    expect(bad.status).toBe(400)
    expect((await pull(spaceId, key, '?since=-1')).status).toBe(400)
    expect((await pull(spaceId, key, '?limit=abc')).status).toBe(400)
    const invalidOp = makeOp(1, { stamp: 'bogus' })
    expect((await postOps(spaceId, key, [invalidOp])).status).toBe(400)
  })

  it('rejects clock skew stamps (>10min ahead) without writing', async () => {
    const { spaceId, key } = await newSpace()
    const future = makeOp(1, { stamp: stamp(Date.now() + 60 * 60 * 1000) })
    const res = await postOps(spaceId, key, [future])
    expect(res.status).toBe(400)
    expect(await res.json()).toEqual({ error: 'clock_skew' })
    const page = await (await pull(spaceId, key)).json<{ ops: unknown[] }>()
    expect(page.ops).toHaveLength(0)
  })

  it('isolates spaces', async () => {
    const a = await newSpace()
    const b = await newSpace()
    await postOps(a.spaceId, a.key, [makeOp(1)])
    await postOps(b.spaceId, b.key, [makeOp(9)])
    const pageA = await (await pull(a.spaceId, a.key)).json<{ ops: Array<{ opId: string }> }>()
    const pageB = await (await pull(b.spaceId, b.key)).json<{ ops: Array<{ opId: string }> }>()
    expect(pageA.ops.map((o) => o.opId)).toEqual(['devA:1'])
    expect(pageB.ops.map((o) => o.opId)).toEqual(['devA:9'])
  })

  it('clamps limit to 500 and rejects non-positive limit', async () => {
    const { spaceId, key } = await newSpace()
    expect((await pull(spaceId, key, '?limit=0')).status).toBe(400)
    const res = await pull(spaceId, key, '?limit=10000')
    expect(res.status).toBe(200)
  })
})
