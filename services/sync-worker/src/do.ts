import { DurableObject } from 'cloudflare:workers'
import type { Env } from './index'

export class SyncDO extends DurableObject<Env> {}
