import { spaceIdForKey } from './protocol'
import { SyncDO, type Env } from './do'

export { SyncDO }
export type { Env }

const ROUTE_RE = /^\/v1\/spaces\/([0-9a-f]{32})\/(sync|ws)$/

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const url = new URL(req.url)
    const match = url.pathname.match(ROUTE_RE)
    if (!match) return new Response('not found', { status: 404 })
    const [, spaceId, action] = match

    // HTTP endpoints authenticate statelessly: Authorization: Bearer <syncKey>.
    // WebSocket auth happens in the first `hello` message inside the DO.
    if (action === 'sync') {
      const header = req.headers.get('Authorization') ?? ''
      const key = header.startsWith('Bearer ') ? header.slice('Bearer '.length).trim() : ''
      const derived = key ? await spaceIdForKey(key) : null
      if (derived !== spaceId) return new Response('unauthorized', { status: 401 })
    }

    const stub = env.SYNC_DO.get(env.SYNC_DO.idFromName(spaceId))
    return stub.fetch(req)
  },
} satisfies ExportedHandler<Env>
