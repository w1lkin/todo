import { SyncDO } from './do'

export { SyncDO }

export interface Env {
  SYNC_DO: DurableObjectNamespace
}

export default {
  async fetch(_req: Request, _env: Env): Promise<Response> {
    return new Response('not implemented', { status: 501 })
  },
} satisfies ExportedHandler<Env>
