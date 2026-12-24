import { SELF } from 'cloudflare:test'
import { describe, expect, it } from 'vitest'
import { LIMITS, base32Encode, spaceIdForKey } from '../src/protocol'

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

function makeOp(opId: string, overrides: Record<string, unknown> = {}) {
  return {
    opId,
    entity: 'task',
    entityId: `task-${opId}`,
    stamp: stamp(Date.now()),
    fields: { title: `title ${opId}` },
    ...overrides,
  }
}

async function httpPush(spaceId: string, key: string, ops: unknown[]) {
  return SELF.fetch(`https://example.com/v1/spaces/${spaceId}/sync`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${key}`, 'content-type': 'application/json' },
    body: JSON.stringify({ ops }),
  })
}

async function httpPull(spaceId: string, key: string, since = 0) {
  const res = await SELF.fetch(`https://example.com/v1/spaces/${spaceId}/sync?since=${since}`, {
    headers: { Authorization: `Bearer ${key}` },
  })
  return (await res.json()) as { ops: Array<{ seq: number; opId: string }>; next: number }
}

interface WsClient {
  ws: WebSocket
  next(timeoutMs?: number): Promise<unknown>
  send(obj: unknown): void
  closed: Promise<number>
}

async function connect(spaceId: string): Promise<WsClient> {
  const res = await SELF.fetch(`https://example.com/v1/spaces/${spaceId}/ws`, {
    headers: { Upgrade: 'websocket' },
  })
  expect(res.status).toBe(101)
  const ws = res.webSocket
  if (!ws) throw new Error('missing webSocket on upgrade response')
  ws.accept()

  const queue: unknown[] = []
  const waiters: Array<(m: unknown) => void> = []
  let resolveClosed: (code: number) => void = () => {}
  const closed = new Promise<number>((resolve) => {
    resolveClosed = resolve
  })

  ws.addEventListener('message', (ev) => {
    const parsed = JSON.parse(ev.data as string) as unknown
    const waiter = waiters.shift()
    if (waiter) waiter(parsed)
    else queue.push(parsed)
  })
  ws.addEventListener('close', (ev) => {
    resolveClosed((ev as unknown as { code?: number }).code ?? 0)
  })

  return {
    ws,
    send: (obj: unknown) => ws.send(JSON.stringify(obj)),
    closed,
    next: (timeoutMs = 2000) => {
      if (queue.length > 0) return Promise.resolve(queue.shift())
      return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error('timeout waiting for ws message')), timeoutMs)
        waiters.push((m) => {
          clearTimeout(timer)
          resolve(m)
        })
      })
    },
  }
}

async function hello(client: WsClient, key: string, since: number, deviceId = 'devA') {
  client.send({ t: 'hello', key, deviceId, since })
}

describe('WebSocket sync channel', () => {
  it('closes with 4401 when hello carries the wrong key', async () => {
    const space = await newSpace()
    const other = await newSpace()
    const client = await connect(space.spaceId)
    await hello(client, other.key, 0)
    expect(await client.closed).toBe(4401)
  })

  it('closes with 4401 when push is sent before hello', async () => {
    const space = await newSpace()
    const client = await connect(space.spaceId)
    client.send({ t: 'push', ops: [makeOp('devA:1')] })
    expect(await client.closed).toBe(4401)
  })

  it('welcomes, streams history and relays live ops with ack and broadcast', async () => {
    const space = await newSpace()
    await httpPush(space.spaceId, space.key, [makeOp('devA:1'), makeOp('devA:2')])

    const a = await connect(space.spaceId)
    await hello(a, space.key, 0, 'devA')
    expect(await a.next()).toEqual({ t: 'welcome', head: 2 })
    const history = (await a.next()) as { t: string; ops: Array<{ seq: number }> }
    expect(history.t).toBe('ops')
    expect(history.ops.map((o) => o.seq)).toEqual([1, 2])

    const b = await connect(space.spaceId)
    await hello(b, space.key, 2, 'devB')
    expect(await b.next()).toEqual({ t: 'welcome', head: 2 })

    const liveOp = makeOp('devB:1', { fields: { title: 'from B' } })
    b.send({ t: 'push', ops: [liveOp] })
    expect(await b.next()).toEqual({ t: 'ack', acked: [{ opId: 'devB:1', seq: 3 }] })

    const broadcast = (await a.next()) as {
      t: string
      ops: Array<{ seq: number; opId: string; fields: Record<string, unknown> }>
    }
    expect(broadcast.t).toBe('ops')
    expect(broadcast.ops).toHaveLength(1)
    expect(broadcast.ops[0]).toMatchObject({ seq: 3, opId: 'devB:1', fields: { title: 'from B' } })

    const pulled = await httpPull(space.spaceId, space.key, 2)
    expect(pulled.ops.map((o) => o.seq)).toEqual([3])
  })

  it('only streams ops newer than since on reconnect', async () => {
    const space = await newSpace()
    await httpPush(
      space.spaceId,
      space.key,
      Array.from({ length: 6 }, (_, i) => makeOp(`devA:${i + 1}`)),
    )
    const client = await connect(space.spaceId)
    await hello(client, space.key, 5)
    expect(await client.next()).toEqual({ t: 'welcome', head: 6 })
    const page = (await client.next()) as { ops: Array<{ seq: number }> }
    expect(page.ops.map((o) => o.seq)).toEqual([6])
  })

  it('rejects pushes with more than 200 ops and keeps the socket usable', async () => {
    const space = await newSpace()
    const client = await connect(space.spaceId)
    await hello(client, space.key, 0)
    await client.next() // welcome

    const tooMany = Array.from({ length: LIMITS.wsPushOps + 1 }, (_, i) => makeOp(`devA:${i}`))
    client.send({ t: 'push', ops: tooMany })
    expect(await client.next()).toEqual({ t: 'error', error: 'too_many_ops' })
    expect((await httpPull(space.spaceId, space.key)).ops).toHaveLength(0)

    client.send({ t: 'push', ops: [makeOp('devA:ok')] })
    expect(await client.next()).toEqual({ t: 'ack', acked: [{ opId: 'devA:ok', seq: 1 }] })
  })

  it('closes with 1009 when a frame exceeds the message size limit', async () => {
    const space = await newSpace()
    const client = await connect(space.spaceId)
    await hello(client, space.key, 0)
    await client.next() // welcome
    const huge = makeOp('devA:big', { fields: { notes: 'x'.repeat(LIMITS.wsMessageBytes) } })
    client.send({ t: 'push', ops: [huge] })
    expect(await client.closed).toBe(1009)
  })

  it('replies clock_skew per op on WS push without writing it', async () => {
    const space = await newSpace()
    const client = await connect(space.spaceId)
    await hello(client, space.key, 0)
    await client.next() // welcome

    const future = makeOp('devA:skew', { stamp: stamp(Date.now() + 60 * 60 * 1000) })
    client.send({ t: 'push', ops: [future, makeOp('devA:fine')] })
    expect(await client.next()).toEqual({
      t: 'ack',
      acked: [
        { opId: 'devA:skew', seq: null, error: 'clock_skew' },
        { opId: 'devA:fine', seq: 1 },
      ],
    })
    expect((await httpPull(space.spaceId, space.key)).ops).toHaveLength(1)
  })

  it('broadcasts HTTP pushes to connected websockets', async () => {
    const space = await newSpace()
    const client = await connect(space.spaceId)
    await hello(client, space.key, 0)
    await client.next() // welcome (no history)

    await httpPush(space.spaceId, space.key, [makeOp('devA:1', { fields: { title: 'via http' } })])
    const event = (await client.next()) as { t: string; ops: Array<{ seq: number; fields: Record<string, unknown> }> }
    expect(event.t).toBe('ops')
    expect(event.ops[0]).toMatchObject({ seq: 1, fields: { title: 'via http' } })
  })
})
