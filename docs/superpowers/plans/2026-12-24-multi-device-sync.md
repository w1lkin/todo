# Todo 多端同步（CRDT + 家庭共享）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 macOS / iOS / web 三端交付可选的跨端同步：字段级 LWW CRDT 合并、在线 WebSocket 实时 + 离线增量、个人空间私有列表与家庭共享空间列表，全部运行在 Cloudflare Workers Free 额度内。

**Architecture:** Cloudflare Worker（免费）把每个同步空间路由到一个 SQLite 后端的 Durable Object；DO 只保存追加式 `ops` 日志（`seq` 自增），提供 HTTP 增量拉取/推送与 WebSocket（Hibernation API）广播，不做合并与权限状态。客户端（Swift `TodoCore/Sync` 与 web `src/sync`）在本地维护 `crdt_fields`/`outbox`/空间游标，写操作经 `ChangeRecorder` 生成 op，收到远端 op 经 `Merger` 按字段级 LWW 合并并按「列表归属空间」落回业务表。

**Tech Stack:** Swift 6（语言模式 v5）+ SQLite3 + CryptoKit + URLSession/URLSessionWebSocketTask + Security（Keychain）；web: React + TypeScript + Vite + vitest + WebCrypto + IndexedDB；Worker: TypeScript + wrangler + `@cloudflare/vitest-pool-workers`（仅 `services/sync-worker` 有 npm 依赖，三端本体仍零第三方依赖）。

**Spec:** `docs/superpowers/specs/2026-12-24-multi-device-sync-design.md`

## Global Constraints

- **不付费**：只用 Workers Free 能力。`wrangler.toml` 迁移必须是 `new_sqlite_classes = ["SyncDO"]`；禁止 KV 后端 DO、R2/D1 作为必需依赖、付费功能、`alarm`/常驻定时器。
- **免费额度护栏**（每个评审点逐条核对）：1 op 恰好 1 行写入；服务端不维护设备游标/ack/成员/邀请表；客户端无轮询；WS 用 `ctx.acceptWebSocket`（Hibernation）而非 `ws.accept()`；WS push ≤ 200 ops 且 ≤ 256 KB，HTTP push ≤ 500 ops 且 ≤ 512 KB；拉取 `limit` 默认 200、上限 500。
- **同步默认关闭**：`settings.sync_enabled != "1"` 时 `ChangeRecorder` 不写任何同步表、`SyncEngine` 不建任何连接（保持现有纯离线行为）；未开启时现有测试与行为不得变化。
- 空间标识：`syncKey` = 16 字节随机数的 Crockford Base32（26 字符）；`spaceId = lower(hex(SHA-256(base32Decode(key))))[0..32]`。服务端无状态校验，不落任何密钥。
- 同步实体与字段见 spec §4.1；`tags`/`task_tags`/`settings`/`attachments` 不同步；`updated_at` 不同步。
- Wire 值编码：时间戳 UTC ISO8601 带毫秒（`2026-12-24T08:00:00.000Z`）、日期 `YYYY-MM-DD`、`position`/`myDayPosition` 为 Swift `FractionalPosition` 风格字符串；`crdt_fields` 墓碑永不删除。
- 不自动生成/保存截图；UI 验证走人工冒烟清单。
- 每个 Task 完成必须通过对应命令的测试（worker: `npm test`；核心: `swift test --package-path TodoCore`；macOS: `swift test --package-path macOS`；web: `npm test && npm run build`）并做一次 git commit。
- 跨端互通测试向量（`spaceId`、`stamp` 比较、`FractionalPosition`）必须写死在 Swift 与 TS 两侧测试里，避免实现漂移。

## File Structure

新增：

- `services/sync-worker/`：`package.json`、`wrangler.toml`、`tsconfig.json`、`vitest.config.ts`、`src/protocol.ts`、`src/index.ts`、`src/do.ts`、`test/*.test.ts`
- `TodoCore/Sources/TodoCore/Sync/`：`SyncCrypto.swift`、`HLC.swift`、`SyncOp.swift`、`WireMapping.swift`、`SyncStore.swift`、`ChangeRecorder.swift`、`Merger.swift`、`SpaceMigrator.swift`、`SyncTransport.swift`、`SyncEngine.swift`、`KeychainStore.swift`
- `TodoCore/Sources/TodoCore/Sync/` 单测：`TodoCore/Tests/TodoCoreTests/Sync*.swift`
- `macOS/Sources/Todo/Services/SyncController.swift`、`macOS/Sources/Todo/Views/SyncSettingsView.swift`
- `web/src/sync/`：`fractional.ts`、`crypto.ts`、`hlc.ts`、`protocol.ts`、`wire.ts`、`idb.ts`、`merger.ts`、`migrator.ts`、`engine.ts`、`*.test.ts`

修改：

- `TodoCore/Sources/TodoCore/Store/Schema.swift`（v4 表）、`ListRepository.swift`、`TaskRepository.swift`、`StepRepository.swift`、`SettingsRepository.swift`（新增 `SettingsKey.syncEnabled`）
- `macOS/Sources/Todo/Views/SettingsView.swift`、`SidebarView.swift`、`App/AppModel.swift`
- `iOS/TodoIOS/SettingsView.swift`、`IOSSidebarView.swift`、`IOSAppModel.swift`（或对应名称）
- `web/src/types.ts`、`store.ts`、`logic.ts`、`App.tsx`、`components/SettingsDialog.tsx`、`components/Sidebar.tsx`、`components/ContextMenu.tsx`（分享菜单）
- `scripts/`（可选部署说明）、`README.md`、`docs/superpowers/specs/2026-12-24-multi-device-sync-design.md` 如有偏差

---

## M0 — Cloudflare Worker（`services/sync-worker`）

### Task 1: Worker 工程骨架与协议层

**Files:**
- Create: `services/sync-worker/package.json`、`wrangler.toml`、`tsconfig.json`、`vitest.config.ts`、`src/protocol.ts`、`src/index.ts`、`test/protocol.test.ts`

**Interfaces:**
- Consumes: 无
- Produces:
  - `type EntityKind = 'list' | 'list_group' | 'task' | 'step'`
  - `interface SyncOp { opId: string; entity: EntityKind; entityId: string; stamp: string; fields: Record<string, unknown> }`
  - `interface StoredOp extends SyncOp { seq: number }`
  - `spaceIdForKey(key: string): string | null`（Crockford Base32 规范化并解码 16 字节 → SHA-256 → hex 前 32 位；非法密钥返回 null）
  - `normalizeKey(input: string): string | null`（去空格/分组的 `-`、转大写、校验 26 字符 Crockford 字母表 `0123456789ABCDEFGHJKMNPQRSTVWXYZ`，把 `I/L→1`、`O→0`）
  - `parseOps(raw: unknown, max: number): SyncOp[] | null`、`parseClientMessage(raw: string): ClientMessage | null`
  - `ClientMessage = { t: 'hello'; key: string; deviceId: string; since: number } | { t: 'push'; ops: SyncOp[] }`

- [ ] **Step 1: 建工程与测试配置**

`package.json`（scripts：`dev`/`deploy`/`test`，devDependencies：`wrangler`、`vitest`、`@cloudflare/vitest-pool-workers`、`typescript`）；`tsconfig.json` 用 `@cloudflare/workers-types`（或 wrangler 生成的类型）。

`wrangler.toml`：

```toml
name = "todo-sync"
main = "src/index.ts"
compatibility_date = "2026-12-01"

[durable_objects]
bindings = [{ name = "SYNC_DO", class_name = "SyncDO" }]

[[migrations]]
tag = "v1"
new_sqlite_classes = ["SyncDO"]
```

`vitest.config.ts`：

```ts
import { defineWorkersConfig } from '@cloudflare/vitest-pool-workers/config'

export default defineWorkersConfig({
  test: { poolOptions: { workers: { wrangler: { configPath: './wrangler.toml' } } } },
})
```

- [ ] **Step 2: 写失败的 `test/protocol.test.ts`**

用例：
1. 固定向量：`key` = 已知 26 字符 Base32（由 `openssl rand -hex 16` 生成后 Base32 编码一次写死），断言 `spaceIdForKey(key)` 等于事先用 `node -e "crypto.createHash('sha256')..."` 算出的 32 位 hex；同一向量同时写进 Swift 侧 Task 5 测试。
2. `normalizeKey('ab-cd ...')` 大小写/分组/易混字符规范化正确；长度不对或含非法字符返回 null。
3. `parseOps`：缺字段、entity 非法、fields 非对象、opId 过长（>128）、stamp 不匹配 `/^\d{13}\.\d{5}\.[0-9A-Za-z_-]{1,64}$/`、超过 `max` 条 → 返回 null；正常批量通过。
4. `parseClientMessage`：hello/push 正常、未知 `t` 或多余字段类型错误 → null。

Run: `cd services/sync-worker && npm install && npm test`
Expected: FAIL（`src/protocol.ts` 不存在）

- [ ] **Step 3: 实现 `src/protocol.ts` 与占位 `src/index.ts`**

`src/protocol.ts` 用纯 TS 实现（SHA-256 用 WebCrypto `crypto.subtle.digest`，`spaceIdForKey` 改为 async 或直接使用同步的纯 JS 实现以便在 Worker/测试中同步调用——推荐内置一个小的 sha256 纯函数或 async 版本并在调用处 await；统一用 async `spaceIdForKey(key: string): Promise<string | null>`）。

`src/index.ts` 先导出最小 Worker：

```ts
import { SyncDO } from './do'
export { SyncDO }
export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    return new Response('not implemented', { status: 501 })
  },
} satisfies ExportedHandler<Env>
```

- [ ] **Step 4: 跑测试通过并提交**

Run: `cd services/sync-worker && npm test`
Expected: protocol 用例全绿（其余 501 相关暂不测）。
Commit: `feat(sync-worker): scaffold worker and wire protocol`

### Task 2: SyncDO 存储与 HTTP 增量/推送接口

**Files:**
- Create: `services/sync-worker/src/do.ts`、`test/http.test.ts`
- Modify: `services/sync-worker/src/index.ts`

**Interfaces:**
- Consumes: Task 1 的 `SyncOp`、`spaceIdForKey`、`parseOps`
- Produces:
  - Worker 路由：`GET|POST /v1/spaces/{spaceId}/sync`、`GET /v1/spaces/{spaceId}/ws`；校验 `Authorization: Bearer {key}` → `spaceIdForKey(key) === path.spaceId`，否则 401；通过后 `env.SYNC_DO.get(env.SYNC_DO.idFromName(spaceId)).fetch(req)`。
  - DO 内部路径：`/sync`（GET `?since=&limit=` → `{ops: StoredOp[], next: number, hasMore: boolean}`；POST `{ops}` → `{acked: [{opId, seq}]}`）、`/ws`。
  - DO 存储：`CREATE TABLE IF NOT EXISTS ops (seq INTEGER PRIMARY KEY AUTOINCREMENT, op_id TEXT NOT NULL UNIQUE, entity TEXT NOT NULL, entity_id TEXT NOT NULL, stamp TEXT NOT NULL, payload TEXT NOT NULL, created_at INTEGER NOT NULL)`。

- [ ] **Step 1: 写失败的 `test/http.test.ts`**

用 `SELF.fetch`（vitest pool workers 内置）+ 固定测试 key/spaceId：
1. 无 Authorization 或 key 推导的 spaceId 不匹配 → 401。
2. 空空间 GET `?since=0&limit=200` → `{ops: [], next: 0, hasMore: false}`。
3. POST 3 条 op → acked 的 seq 递增 1,2,3；再 GET `since=1` 返回后 2 条、`next=3`、`hasMore=false`。
4. 重复 POST 同一批 op（同 opId）→ 不新增（GET 仍只有 3 条），acked 返回原 seq。
5. 分页：写 5 条后 GET `since=0&limit=2` → 2 条、`hasMore=true`；循环取完共 5 条且无重复。
6. 超批量：POST 501 条 → 413；单条 fields 过大（>512KB body）→ 413。
7. 时钟护栏：stamp 的 ms 为服务器时间 + 1 小时 → 400 `{error:'clock_skew'}`，且未写入。
8. 不同空间隔离：另一个 spaceId（另一个 key）写入互不可见。

- [ ] **Step 2: 实现 `src/index.ts` 路由与 `src/do.ts` HTTP 部分**

DO 构造器里 `ctx.blockConcurrencyWhile(() => { this.sql.exec(CREATE TABLE ...) })`；`insertOps` 用 `sql.exec("INSERT OR IGNORE INTO ops(op_id, ...) VALUES (?,?,?,?,?,?)", ...)`，`meta.changes` 为 0 时 `SELECT seq FROM ops WHERE op_id = ?` 取原 seq。推送前检查条数/字节数上限与 `stamp` 时钟偏移（`parseStampMs(stamp) > Date.now() + 10*60*1000` → 整批 400）。

- [ ] **Step 3: 跑测试通过并提交**

Run: `cd services/sync-worker && npm test`
Expected: HTTP 全部用例绿。
Commit: `feat(sync-worker): sqlite-backed op log with incremental sync API`

### Task 3: WebSocket（Hibernation API）实时通道

**Files:**
- Modify: `services/sync-worker/src/do.ts`、`src/index.ts`
- Create: `test/ws.test.ts`

**Interfaces:**
- Consumes: Task 2 的 `insertOps`、协议消息 `hello`/`push`
- Produces:
  - `GET /ws`（Upgrade）：DO 内 `this.ctx.acceptWebSocket(server)`，`ws.serializeAttachment({ authed: false })`；`webSocketMessage(ws, msg)` 处理：
    - 首条必须 `hello`：校验 `key` 的 `spaceIdForKey === 该 DO 的 spaceId`（DO 从 Worker 转发的请求头 `x-space-id` 取期望值，或由 Worker 在转发时注入 query `?spaceId=`）；失败 `ws.close(4401, 'unauthorized')`；成功回 `{"t":"welcome","head":<max seq>}`，然后按 `since+1` 分页（每页 200，页间 `await` 让出事件循环；实现可直接循环 `sql.exec` 后 `ws.send` 每页）下发 `{"t":"ops","ops":[...]}` 直到追平；标记 attachment `authed: true, deviceId`。
    - `push`：批量 ≤ 200 条且 ≤ 256KB，逐条 `INSERT OR IGNORE`（同一 `sql.exec` 批），回 `{"t":"ack","acked":[...]}` 给发送方；向 `this.ctx.getWebSockets()` 中其它已鉴权且非发送方 socket 广播 `{"t":"ops","ops":[带 seq 的 op]}`。时钟偏移单条丢弃并在 ack 里回 `{"opId":..,"seq":null,"error":"clock_skew"}`。
    - 未 hello 前收到 push → `ws.close(4401)`。
  - `webSocketClose`：无需状态清理。

- [ ] **Step 1: 写失败的 `test/ws.test.ts`**

注意：对 `Upgrade: websocket` 的请求需在测试里通过 Worker 发起 upgrade 并使用 `@cloudflare/vitest-pool-workers` 提供的 `fetch`/`WebSocket` 能力或直接对 DO stub 建立 WS（用 `SELF.fetch(url, { headers: { Upgrade: 'websocket' } })` 返回 `response.webSocket` 并 `accept()`）。用例：
1. 错误 key → 收到 close 4401。
2. 正确 hello(since=0) → 收到 `welcome` 与存量 ops，新连接 B 连接后 push → A 收到广播的 `{"t":"ops"}` 且带递增 seq；B 收到 ack。
3. 重连 hello(since=5) 只下发 seq>5 的 ops。
4. 未 hello 发 push → close 4401。
5. 单条消息 201 条 ops → close 1009 或回 error 且不入库（选定并断言其中一种）。
6. HTTP POST 后同空间 WS 连接立刻能收到广播（DO 单实例一致性）。
7. 断言实现使用 Hibernation：源码检查 `src/do.ts` 包含 `acceptWebSocket` 且不含 `.accept()`（可写成 grep 断言测试）。

- [ ] **Step 2: 实现 WS 处理器并让广播复用 `insertOps`**

- [ ] **Step 3: 跑测试通过并提交**

Run: `cd services/sync-worker && npm test`
Expected: 全绿。
Commit: `feat(sync-worker): hibernatable websocket channel with broadcast`

---

## M1 — TodoCore 同步核心

### Task 4: Schema v4 与 SyncStore

**Files:**
- Modify: `TodoCore/Sources/TodoCore/Store/Schema.swift`（`version = 4`，新增 `v4Statements`）
- Create: `TodoCore/Sources/TodoCore/Sync/SyncStore.swift`、`TodoCore/Tests/TodoCoreTests/SyncStoreTests.swift`

**Interfaces:**
- Consumes: `SQLiteDB`
- Produces: 表 `sync_spaces`、`crdt_fields`、`outbox`、`sync_meta`、`list_space`、`list_group_space`（DDL 见 spec §7.1）；`SyncStore`（可被 `ChangeRecorder`/`Merger`/`SpaceMigrator` 共用，全部基于同一个 `SQLiteDB`）：
  - `spaces() -> [SyncSpace]`、`space(id:) -> SyncSpace?`、`addSpace(spaceId:kind:alias:joinedAt:)`、`removeSpace(id:)`、`setLastSeq(spaceId:seq:)`、`lastSeq(spaceId:) -> Int`
  - `meta(_ key:) -> String?`、`setMeta(_:value:)`、`listSpace(listId:) -> (spaceId: String, ownerStamp: String)?`、`setListSpace(listId:spaceId:ownerStamp:)`、`allListSpaces() -> [String: (spaceId: String, ownerStamp: String)]`、`listGroupSpace(groupId:)`、`setListGroupSpace(...)`
  - `stamp(spaceId:entity:entityId:field:) -> String?`、`upsertField(spaceId:entity:entityId:field:valueJSON:stamp:)`、`fields(spaceId:entity:entityId:) -> [String: (valueJSON: String?, stamp: String)]`、`allFieldKeys(spaceId:)`
  - `enqueue(op: SpaceOp)`、`pendingOps(spaceId:limit:) -> [SpaceOp]`（按插入顺序 rowid）、`deleteOutbox(opIds:)`、`outboxCount(spaceId:) -> Int`
  - 定义 `public struct SyncSpace: Equatable, Sendable { let spaceId: String; let kind: SyncSpaceKind; var alias: String; var lastSeq: Int; let joinedAt: Date }`、`enum SyncSpaceKind: String { case personal, shared }`、`public struct SpaceOp { let opId: String; let spaceId: String; let entity: String; let entityId: String; let stamp: String; let payloadJSON: String }`

- [ ] **Step 1: 写失败的 `SyncStoreTests.swift`**

用例：v3 库迁移到 v4 后新表存在且旧数据不变；`addSpace`/`spaces()` 往返；`lastSeq` 更新；`crdt_fields` upsert 同主键覆盖、不同空间互不影响；`enqueue` 顺序按插入序、`pendingOps(limit:)` 截断、`deleteOutbox`；`list_space` 读写。

Run: `swift test --package-path TodoCore --filter SyncStoreTests`
Expected: FAIL

- [ ] **Step 2: 修改 `Schema.swift` 增加 `v4Statements` 并实现 `SyncStore.swift`**

- [ ] **Step 3: 跑测试并提交**

Run: `swift test --package-path TodoCore`
Commit: `feat(core): schema v4 and sync store tables`

### Task 5: SyncCrypto（Base32 密钥 / spaceId）与 HLC

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/SyncCrypto.swift`、`HLC.swift`、`TodoCore/Tests/TodoCoreTests/SyncCryptoTests.swift`
- Modify: `SyncStore.swift`（如需要 meta 读写辅助）

**Interfaces:**
- Consumes: CryptoKit（Apple 平台自带）、`SystemRandomNumberGenerator`
- Produces:
  - `enum SyncCrypto`：`newKey() -> String`（16 字节随机 → Crockford Base32 26 字符）、`normalizeKey(_:) -> String?`、`spaceId(forKey:) -> String?`、`base32Encode(_ bytes: [UInt8]) -> String`、`base32Decode(_:) -> [UInt8]?`
  - `struct HLCClock`：`init(deviceId: String, lastMs: Int64 = 0, counter: Int = 0)`；`mutating func next(nowMs: Int64) -> String`（`ms = max(nowMs, lastMs)`，同毫秒 counter+1 否则 0，返回 `"%013lld.%05d.%@".format`）；`mutating func observe(stamp: String)`（把 lastMs 吸收到 `max(lastMs, remoteMs)`，若同毫秒不改变本地 counter 的排序能力——规则：`lastMs = max(lastMs, remoteMs)`，若 `remoteMs > lastMs(旧)` 则 `counter = remoteCounter + 0` 取 `max`；实现按 spec §4.2：`ms = max(now, lastMs)`，观察远端时 `if remoteMs > lastMs { lastMs = remoteMs; counter = remoteCounter }`）
  - `enum Stamp`：`parseMs(_ stamp: String) -> Int64?`、`func < (lhs: String, rhs: String) -> Bool` 语义函数 `isNewer(_ a: String, than b: String?) -> Bool`（字典序；nil 视为最早）
  - HLC 状态持久化辅助：`ChangeRecorder`/`Merger` 读 `sync_meta` 的 `device_id`、`hlc_ms`、`hlc_counter`；`deviceId` 首次生成 UUID 存入 `device_id`。

- [ ] **Step 1: 写失败的 `SyncCryptoTests.swift`**

用例：
1. `newKey()` 26 字符、符合字母表、`spaceId(forKey:)` 非空且 32 位 hex。
2. **互通向量**：与 Worker 测试同一个固定 key 与期望 spaceId；`normalizeKey` 对带空格/小写/`O`/`I` 输入的规范化结果。
3. Crockford Base32 编解码往返（已知字节向量）。
4. HLC：连续 `next(nowMs: 1000)` 得到 `ms=1000,counter=0/1/2`，stamp 递增；时钟回拨 `next(nowMs: 500)` 仍 `ms=1000,counter+1`；`observe("000000000005000.00003.devB")` 后再 `next(nowMs: 1000)` → `ms=5000,counter=4`。
5. `isNewer`：ms 大者新；同 ms counter 大者新；同 ms 同 counter 比 deviceId 字典序。

- [ ] **Step 2: 实现并跑测试**

Run: `swift test --package-path TodoCore --filter SyncCryptoTests`
Commit: `feat(core): crockford base32 keys, spaceId and HLC`

### Task 6: WireOp 与字段映射 `WireMapping`

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/SyncOp.swift`、`WireMapping.swift`、`TodoCore/Tests/TodoCoreTests/SyncOpTests.swift`

**Interfaces:**
- Consumes: 模型 `TaskList`/`ListGroup`/`TaskItem`/`Step`、`DateCodec`、`FractionalPosition`
- Produces:
  - `enum JSONValue: Equatable, Sendable, Codable`（nil/string/bool/int/double/array/object；`encodeToJSONString()` / `decodeFromJSONString(_:)`，object key 排序保证确定性输出）
  - `struct WireOp: Equatable, Sendable, Codable { let opId: String; let entity: String; let entityId: String; let stamp: String; let fields: [String: JSONValue] }`、`struct SequencedOp { let seq: Int; let op: WireOp }`
  - `enum WireMapping`：
    - 字段白名单：`fields(for entity: SyncEntity) -> Set<String>`（spec §4.1 表）
    - `fields(of list: TaskList) -> [String: JSONValue]`、`fields(of task: TaskItem)`、`fields(of step: Step)`、`fields(of group: ListGroup)`（键为 camelCase，与 spec 一致；时间用 UTC 毫秒格式 `DateCodec.utcMilli(date)` 新增于 `DateCodec` 或本文件私有；新增 `DateCodec.date(fromUTCMilli:)`）
    - `changedFields(old: [String: JSONValue], new: [String: JSONValue]) -> [String: JSONValue]`
    - 反向构建：`apply(fields: [String: JSONValue], to entity: SyncEntity, id: String, existing... )` 实际落表由 Merger 的 `materialize` 完成；这里提供 `column(for entity: SyncEntity, field: String) -> String?` 白名单映射（如 `themeColor→theme_color`、`recurrence→4 列`、`dueDate→due_date` 走 `DateCodec.day`）。
    - `encodeOp(_ op: WireOp) -> String`、`decodeOp(_ json: Data) -> WireOp?`
  - `enum SyncEntity: String { case list, listGroup = "list_group", task, step }`

- [ ] **Step 1: 写失败的 `SyncOpTests.swift`**

用例：
1. 每个模型的 `fields(of:)` 输出键集合与白名单一致、`null` 正确编码（如未完成 `completedAt: null`）、`recurrence` 为对象、时间为 `2026-12-24T08:00:00.000Z` 格式（用固定 UTC 日期断言，注意本地时区无关）。
2. `changedFields` 只返回变化字段（含从 nil 变为有值、变为 nil）。
3. `WireOp` JSON 编解码往返稳定（对象键排序）。
4. `column(for:field:)` 白名单覆盖所有字段且对未知字段返回 nil（防范注入）。

- [ ] **Step 2: 实现并跑测试**

Run: `swift test --package-path TodoCore --filter SyncOpTests`
Commit: `feat(core): sync op wire format and field mapping`

### Task 7: ChangeRecorder 与 Repository 挂接

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/ChangeRecorder.swift`、`TodoCore/Tests/TodoCoreTests/ChangeRecorderTests.swift`
- Modify: `TodoCore/Sources/TodoCore/Store/ListRepository.swift`、`TaskRepository.swift`、`StepRepository.swift`、`SettingsRepository.swift`（`SettingsKey.syncEnabled = "sync_enabled"`）

**Interfaces:**
- Consumes: `SyncStore`、`HLCClock`、`WireMapping`、`SQLiteDB`
- Produces:
  - `public final class ChangeRecorder`：
    - `init(db: SQLiteDB)`
    - `var isEnabled: Bool`（读 `settings.sync_enabled == "1"` 且 `sync_meta` 有 `personal_space_id`/已注册空间）
    - `func record(entity: SyncEntity, id: String, old: [String: JSONValue], new: [String: JSONValue], now: Date = Date())` —— disable 或 diff 为空时直接返回；否则：`deviceId`（sync_meta 缺失则生成 UUID 持久化）、`HLCClock` 从 `sync_meta` 读 `hlc_ms`/`hlc_counter` 并 `next`，写回；取该实体的 `spaceId`（`list`/`list_group` 查 `list_space`；`task` 用 `listId` 查 `list_space`；`step` 用 `taskId`→`listId` 查 `list_space`；缺失或无映射则回退 `personal_space_id`；若 `isEnabled` 但该实体归属未知，回退个人空间并补一条映射）；更新 `crdt_fields`；`outbox` 入队 `opId = "\(deviceId):\(counter)"`；调用 `self.onDirty?(spaceId)` 回调。
    - `var onDirty: ((String) -> Void)?`
    - `static var suppressRecording: Bool`（线程局部/`@TaskLocal` 或 `db` 实例级简单 Bool——同步层调用期间置 true，`defer` 复位；建议用 `SQLiteDB` 上的 `recordingSuppressed` 标志避免全局状态，并保证同线程事务内有效）。
    - `func recordFullSnapshot(entity:id:fields:spaceId:now:)`（给基线/迁移使用：绕过 enable 判断与 suppress，显式设 space）。
  - `sync_spaces` 中的空间状态：`personal_space_id` 存 `sync_meta`。
  - Repository 改动：在 `ListRepository.create/update/move/delete/deleteGroup/createGroup/updateGroup`、`TaskRepository.create/insert/update/delete/restore/move/setMyDay/reorderMyDay/syncDueTodayIntoMyDay`、`StepRepository.add/setCompleted/rename/delete/reorder/move` 中：写前读旧值（模型 → `WireMapping.fields`，含已删除行时直接按已知行构造；若旧行不存在用空字典并标记 create——create 场景直接 `old: [:]`、`new: 完整字段`），写后读新值/构造新模型，在同一事务内调用 `recorder.record(entity:id:old:new:now:)`。批量操作（`delete`、`purge` 等）逐实体记录；`purgeDeleted` 不生成 op。
  - 注意：`recorder.record` 只用于本地用户操作；Merger/Migrator 调用前置 `suppressRecording = true`。

- [ ] **Step 1: 写失败的 `ChangeRecorderTests.swift`**

用例：
1. 关闭时（无 `sync_enabled`）：调 repository 写操作后 `crdt_fields`/`outbox` 为空。
2. 开启后创建任务：`outbox` 1 行、`entity=task`、`fields` 含全部初始字段、`spaceId` 为个人空间；`crdt_fields` 行数与字段数一致。
3. 一次 `update` 改标题+due：只产生 1 条 outbox、`payloadJSON` 只含变化的 2 个字段；再改标题产生新 op 且 opId 递增。
4. 共享列表下的任务：`list_space` 指向共享空间 → 任务 op 的 `spaceId` 为共享空间。
5. `suppressRecording = true` 期间 repository 写入不产生 outbox。
6. 已有任务在开启同步后由基线函数 `recordFullSnapshot` 生成 op。

Run: `swift test --package-path TodoCore --filter ChangeRecorderTests`
Expected: FAIL

- [ ] **Step 2: 实现 `ChangeRecorder` 并逐个挂接 Repository，跑既有全量测试确认不回归**

Run: `swift test --package-path TodoCore`
Expected: 全部既有测试（RepositoryTests、TaskQueriesTests 等）+ 新测试通过。
Commit: `feat(core): change recorder wired into repositories`

### Task 8: Merger（字段级 LWW、归属判定、重建业务行）

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/Merger.swift`、`TodoCore/Tests/TodoCoreTests/MergerTests.swift`

**Interfaces:**
- Consumes: `SyncStore`、`WireMapping`、`HLCClock`、`Stamp.isNewer`
- Produces:
  - `public final class Merger { init(db: SQLiteDB); @discardableResult func apply(spaceId: String, ops: [SequencedOp], now: Date = Date()) throws -> Int }`（按 `seq` 升序处理；返回本批中 `seq` 最大值以保证 `last_seq` 单调；`apply` 内 `suppressRecording = true`，结束时恢复）
  - 核心流程（每条 op）：
    1. `clock.observe(op.stamp)`；`sync_meta` 写回 HLC（取本批最大，结束时统一写一次）。
    2. 字段级比较：对 `op.fields` 每字段读 `crdt_fields(spaceId, entity, entityId, field)` 的 stamp，`Stamp.isNewer(op.stamp, than: existing)` 才 upsert；收集受影响实体集合 `(spaceId, entity, entityId)`。未知字段/未知 entity 忽略（前向兼容）。
    3. 归属更新：对 `list` / `list_group`：若 `Stamp.isNewer(op.stamp, than: ownerStamp)` → `setListSpace(listId:spaceId:ownerStamp:op.stamp)`（或 group 版），并标记需重建该列表及其子任务/步骤。若新归属空间 != 旧归属空间，再从新归属空间自己的 `crdt_fields` 重建。
    4. 落表：对每个受影响实体（及其父链）判定归属空间 `ownerSpace`：`list` 用自身映射；`list_group` 用自身映射；`task` 用 `list_space[listId].spaceId`（无则跳过，等 list op 到达时通过「列表重建」兜底扫描该空间下 `crdt_fields` 中 `entity='task' AND field='listId'` 值等于该 listId 的任务并重建）；`step` 用其 task→list 归属。若 `ownerSpace == 当前重建所用空间`（即实体归属空间），调用 `materialize(spaceId:entity:entityId:now:)`：
       - 从 `crdt_fields(spaceId, entity, entityId)` 读取全部字段 → 组装 domain 行：先 `INSERT OR IGNORE` 骨架（各表必填列给空/默认值，主键 id），再 `UPDATE` 各存在的同步列（列名走 `WireMapping.column` 白名单；`recurrence` 展开 4 列；时间 UTC→`DateCodec.stamp`；日期→`DateCodec.day`）；`updated_at = now`（本地簿记）。
       - `task` 落表后调用 `TaskRepository.syncTags` 等价逻辑重算标签（可把 `syncTags` 改为 `internal` 或公开静态 helper，复用 `TagParser`；不生成 op）。
       - 列表重建后扫描该空间下指向该 `listId` 的任务并重建它们及其步骤。
    5. 全部 op 处理完后写回 `last_seq = max(现有, 本批最大 seq)`（用 `sync_spaces.last_seq`；`apply` 返回该最大值，由调用方/自身写回均可，二选一固定：Merger 自己写回）。
  - 提供 `func rebuildAll(spaceId: String)`（供启用同步/恢复后全量重建用，可选）。

- [ ] **Step 1: 写失败的 `MergerTests.swift`**

用例：
1. 字段级合并：order 1 `{title:"A"}` stamp 1、order 2 `{dueDate:"2026-12-25"}` stamp 2 → 任务 title=A 且 dueDate=12-25，`crdt_fields` 两字段各有 stamp。
2. 同字段冲突：stamp 2 的 title 后到（或先到）都胜 stamp 1；重复应用同一 op 幂等；`seq` 乱序不改变最终 domain 状态。
3. 删除与编辑并发：`deletedAt` 与 `title` 由不同 op 设置 → 任务 deleted_at 非空且 title 为新值；Undo（`deletedAt:null` 新 stamp）→ 恢复。
4. `last_seq` 单调且等于最大已应用 seq。
5. 乱序/跨空间迁移：在空间 P 有 list L 与任务 T（已落表），依次构造 P 空间 delete 与 S 空间 create-all；分别按 [P-del, S-create] 与 [S-create, P-del] 两种顺序 apply 到两个空库（另一设备视角）→ 两边最终 domain 都是 L/T 存活于 S 归属，`list_space[L]=S`；先收到 task(S) 后收到 list(S) 也收敛。
6. 收敛性属性测试：固定随机种子生成 3 个虚拟客户端的 100 条随机 op（含创建/多字段更新/删除/恢复/移动/迁移），把它们按 6 种不同排列分别 feed 给 6 个空库（含真实设备已有基线），断言所有库的 domain 表快照（按 id 排序序列化）完全一致。

Run: `swift test --package-path TodoCore --filter MergerTests`
Expected: FAIL

- [ ] **Step 2: 实现 `Merger` 并跑测试**

Run: `swift test --package-path TodoCore`
Commit: `feat(core): field-level LWW merger with space ownership`

### Task 9: SpaceMigrator（分享 / 取消分享 / 加入退出共享空间）

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/SpaceMigrator.swift`、`TodoCore/Tests/TodoCoreTests/SpaceMigratorTests.swift`

**Interfaces:**
- Consumes: `SyncStore`、`ChangeRecorder.recordFullSnapshot`、`WireMapping`、`SyncCrypto`、`Merger`
- Produces: `public final class SpaceMigrator { init(db: SQLiteDB)
  func createSharedSpace(alias: String) throws -> (spaceId: String, key: String)
  func ensurePersonalSpace() throws -> (spaceId: String, key: String)
  func joinSharedSpace(key: String, alias: String) throws -> SyncSpace
  func shareList(listId: String, intoSharedSpace spaceId: String, now: Date = Date()) throws
  func unshareList(listId: String, now: Date = Date()) throws
  func leaveSharedSpace(spaceId: String, now: Date = Date()) throws }`
- 行为：
  - `createSharedSpace`：`SyncCrypto.newKey()` → `spaceId(forKey:)` → 若 `sync_spaces` 不存在则插入 `kind=shared, alias`；返回 `(spaceId, key)`（密钥由调用方存 Keychain）。`ensurePersonalSpace` 类似但存 `sync_meta.personal_space_id` 并设置 `settings.sync_enabled=1`。
  - `joinSharedSpace`：校验密钥 → `addSpace(kind: shared, alias:)`；不写 op，不产生任何服务端写入。
  - `shareList`：需 source 空间为个人空间（`list_space[listId]` 无记录或为 personal），target 为已存在的 shared 空间。单事务内：读取列表及其未删除任务、任务下未删除步骤；对每个实体在 target 空间 `recordFullSnapshot`（全字段，新 HLC stamp；列表的 `groupId` 置空）；更新 `list_space[listId] = target`、`list_group_space` 不迁移；对 source 空间生成 delete op（列表、任务、步骤的 `deletedAt = now`）；`onDirty` 两个空间。若列表曾属于某个分组则在新空间无分组（`groupId=null`），原分组保留在个人空间且该列表已移出。
  - `unshareList`：反向（若该列表当前属于 shared 空间 → target 为 personal；生成 personal 全字段 create op + shared delete op；更新 `list_space` 为 personal）。
  - `leaveSharedSpace`：删除 `sync_spaces` 该行、其 `crdt_fields`、其 outbox；删除归属该空间的列表及其任务/步骤（domain 行与 `list_space` 映射）；调用方删除 Keychain 密钥。

- [ ] **Step 1: 写失败的 `SpaceMigratorTests.swift`**

用例：
1. `shareList`：源个人空间列表中生成 `deletedAt` 字段的 op、目标空间生成全字段 op（顺序/数量正确）；`list_space` 指向共享空间；此后对任务的写操作路由到共享空间。
2. `unshareList` 反向回到个人空间，domain 数据（标题/备注/日期/步骤/完成状态）保留不变。
3. 两台"设备"（两个 SQLite 文件）各持相同空间：设备 A `shareList` 后推送给设备 B 的 Merger（两种顺序：先 target 后 source）→ 设备 B 的列表与任务完整且归属 target。
4. `leaveSharedSpace` 后本地该空间列表与任务被删除、个人空间列表不受影响、`sync_spaces` 无残留。
5. 幂等保护：对已在共享空间的列表再次 `shareList` 抛错或 no-op（固定一种并测试）。

Run: `swift test --package-path TodoCore --filter SpaceMigratorTests`
Commit: `feat(core): space migrator for list sharing and unsharing`

---

## M2 — Swift 同步传输与引擎

### Task 10: `SyncTransport` 抽象与 URLSession 实现

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/SyncTransport.swift`、`TodoCore/Tests/TodoCoreTests/SyncTransportTests.swift`

**Interfaces:**
- Consumes: `URLSession`、`URLSessionWebSocketTask`、Foundation
- Produces:
  - `public struct SyncConfig: Sendable { public var baseURL: URL; public var keyProvider: (String) -> String?; public var debounce: TimeInterval = 0.3; public var maxRetries: Int = 6 }` 或等价闭包类型需 `@Sendable`。
  - `public protocol SyncTransport: AnyObject, Sendable`：
    - `func pull(spaceId: String, key: String, since: Int, limit: Int) async throws -> OpsPage`（`OpsPage { ops: [SequencedOp], next: Int, hasMore: Bool }`）
    - `func push(spaceId: String, key: String, ops: [WireOp]) async throws -> PushAck`（`PushAck { acked: [AckedOp] }`，`AckedOp { opId: String; seq: Int?; error: String? }`）
    - `func connect(spaceId: String, onEvent: @escaping @Sendable (SocketEvent) -> Void) async -> SyncSocket`（`enum SocketEvent { case opened(head: Int, backlog: [SequencedOp], hasMore: Bool); case ops([SequencedOp]); case ack([AckedOp]); case closed(code: Int?); case failed(Error) }`；`SyncSocket` 提供 `func hello(key: String, deviceId: String, since: Int) async throws`、`func push(_ ops: [WireOp]) async throws`、`func close()`）。
  - `final class URLSessionSyncTransport: SyncTransport`：HTTP 请求带 `Authorization: Bearer {key}`；WS 用 `URLSessionWebSocketTask`，URL `{base}/v1/spaces/{spaceId}/ws`，连接后立即发送 `hello`，文本帧 JSON 编解码，30s ping（`sendPing`）检测，收到 `welcome` 后再流式收 `ops`；错误码 401/400/413 映射为明确 `SyncTransportError`。

- [ ] **Step 1: 写失败的 `SyncTransportTests.swift`**

用 `URLProtocol` stub 或直接针对 `URLSessionSyncTransport` 的纯编码/解码 helper 测试（不依赖真实网络）：
1. `OpsPage`/`PushAck` JSON 解码（含 `ops` 字段映射为 `SequencedOp`、`fields` 保留原样）。
2. HTTP 401/400/413 映射到对应 error。
3. WS 消息解码：`welcome`、`ops`、`ack`。

- [ ] **Step 2: 实现并跑测试**

Run: `swift test --package-path TodoCore --filter SyncTransportTests`
Commit: `feat(core): sync transport abstraction and URLSession implementation`

### Task 11: SyncEngine（多空间、防抖推送、缺口补齐、退避重连）

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/SyncEngine.swift`、`TodoCore/Tests/TodoCoreTests/SyncEngineTests.swift`

**Interfaces:**
- Consumes: `SyncStore`、`Merger`、`SyncTransport`、`SyncConfig`、`ChangeRecorder.onDirty`
- Produces:
  - `public actor SyncEngine`：
    - `init(db: SQLiteDB, transport: SyncTransport, config: SyncConfig)`
    - `func start()`（对每个 `sync_spaces` 行启动一个空间循环 task）
    - `func stop()`（取消全部 task、关 socket、丢弃 pending 定时器；outbox 保留）
    - `func notifyDirty(spaceId: String)`（300ms debounce 后触发该空间 flush）
    - `func syncAllNow()`（回前台/网络恢复时调用：对每个空间立即重连并同步）
    - `func reloadSpaces()`（加入/退出共享空间后重建连接集合）
  - 单空间循环逻辑（伪代码，实现时写成 `SpaceSession` actor/state）：
    1. `guard let key = config.keyProvider(spaceId)`；`since = store.lastSeq(spaceId)`
    2. `socket = await transport.connect(...)` → `hello(key, deviceId, since)`
    3. `opened(head, backlog)`：`merger.apply(spaceId, backlog)`；若 `head > lastSeq` 或 `hasMore` → 循环 `pull(since: lastSeq, limit: 200)` 直到追平（每页 apply）
    4. `flushOutbox(spaceId)`：`pending = store.pendingOps(spaceId, limit: 200)`，为空则结束；`socket.push(ops)`（或 HTTP `push`）；收到 `ack`：`seq != nil` → `deleteOutbox(opIds)` 并 `lastSeq = max(lastSeq, seq)`；`error == "clock_skew"` → `resetClockToServerTime`（把 `hlc_ms` 置为 0 并保留 counter，重新记录这些 op 需重盖 stamp：v1 简化处理为丢弃并重写 outbox 的 stamp，即对该 op 的 `fields` 用新 HLC 重新入队）；循环直到 outbox 空。
    5. 实时事件：`ops(list)` → 顺序校验：若首条 `seq > lastSeq + 1` → `pull(since: lastSeq)` 补洞后再 `merger.apply`；`ack` 同步骤 4；`closed`/`failed` → 指数退避重连（1,2,4,8,16,30s + ±20% 抖动，`maxRetries` 后等待 `syncAllNow`）。
    6. `notifyDirty`：重置 300ms 定时器 → `flushOutbox`（若 socket 未连则仅等待重连后统一 flush）。
  - 应用层刷新：`onApplied: (() -> Void)?` 在 `merger.apply` 后回调（macOS/iOS 用于刷新 `AppModel` 与通知重排）。

- [ ] **Step 1: 写失败的 `SyncEngineTests.swift`**

用 `FakeTransport`（内存字典按 space 维护日志，支持自动 ack、断开、模拟延迟/失败）：
1. 启动时携带本地 outbox 与远端日志：先拉取远端（应用进 domain），再推送本地 outbox（服务端日志增长、outbox 清空、`last_seq` 前进）。
2. 实时：`FakeTransport.emit(ops)` 推给引擎 → domain 更新、`onApplied` 被调。
3. 缺口：emit 一条 `seq=lastSeq+3` 的 op → 引擎自动 `pull(since:)` 补齐后才应用，最终 domain 一致。
4. 防抖：连续 5 次 `notifyDirty`（间隔 <300ms）只产生 1 次 push，且一次 push ≤200 条。
5. 断线重连：socket 关闭后按退避重连（用可注入的时钟/短延时），重连 hello 带最新 `since`。
6. 幂等：ack 丢失后重推同 opId，FakeTransport 按服务端语义返回原 seq，outbox 清空且 `last_seq` 正确。
7. `stop()` 后不再 push/pull；outbox 保留。
8. 双空间：personal + shared 两个 space 各自同步互不串数据。

Run: `swift test --package-path TodoCore --filter SyncEngineTests`
Commit: `feat(core): sync engine with debounce, gap fill and reconnect`

---

## M3 — macOS 接入与共享 UI

### Task 12: Keychain、SyncController 与 macOS 设置面板

**Files:**
- Create: `TodoCore/Sources/TodoCore/Sync/KeychainStore.swift`、`macOS/Sources/Todo/Services/SyncController.swift`、`macOS/Sources/Todo/Views/SyncSettingsView.swift`
- Modify: `macOS/Sources/Todo/Views/SettingsView.swift`、`macOS/Sources/Todo/App/AppModel.swift`（接入 `SyncController` 生命周期与刷新）、`macOS/Sources/Todo/App/TodoApp.swift`（启动/回前台触发 `syncAllNow`）

**Interfaces:**
- Consumes: `SpaceMigrator`、`SyncEngine`、`URLSessionSyncTransport`、`SettingsRepository`、`NotificationService`
- Produces:
  - `public protocol SecretStore: Sendable { func save(key: String, value: String) throws; func load(key: String) -> String?; func delete(key: String) throws }`；`KeychainStore`（`kSecClassGenericPassword`，`service = "local.welkin.todo.sync"`，`account = spaceId`）与测试用 `InMemorySecretStore`。
  - `@MainActor final class SyncController: ObservableObject`：
    - 依赖 `db`、`appModel`；设置项（`settings` 表 `sync_worker_url`、`sync_enabled`）
    - `func enablePersonalSync()`（调用 `ensurePersonalSpace`、保存密钥、写 `sync_enabled=1`、生成基线快照：对当前所有列表/分组/任务/步骤 `recordFullSnapshot` 到个人空间 → `reloadSpaces()` + `engine.start()`；提示基线 op 数量）
    - `func addSharedSpace(keyInput: String, alias: String)`（`joinSharedSpace` + 保存密钥 + `reloadSpaces()`）
    - `func leaveSharedSpace(spaceId: String)`（`SpaceMigrator.leaveSharedSpace` + 删除密钥 + `reloadSpaces()`）
    - `func shareList(listId: String, alias: String?)`（新建共享空间或选已有 → `shareList` + 保存密钥 + `reloadSpaces()`）
    - `func unshareList(listId: String)`
    - `func disableSync()`（停引擎、断开 WS、写 `sync_enabled=0`；不清同步数据）
    - `func syncNow()`
    - 发布属性：`state: enum { off, running, syncing, offline(errorText) }`、`personalKey: String?`、`spaces: [SyncSpace]`、`lastSyncSummary`
    - `onApplied` 回调里调用 `appModel.reloadFromDatabase()` 与 `NotificationService` 重排（复用现有刷新入口，不重复实现）。
  - `SyncSettingsView`：开关、我的同步密钥展示/复制、Worker 地址输入框（默认部署者地址）、共享空间列表（添加/退出）、状态文字。

- [ ] **Step 1: 实现 `KeychainStore`/`SyncController` 并接入 AppModel**

- [ ] **Step 2: 增加 `SyncSettingsView` 到 `SettingsView` 的标签/分区，构建通过**

Run: `swift build --package-path macOS && swift test --package-path macOS`
Expected: 构建成功、既有测试通过。

- [ ] **Step 3: 人工冒烟（见 Task 19 清单第 1 项）并提交**

Commit: `feat(macos): sync settings, keychain and controller`

### Task 13: 共享空间侧边栏与列表分享菜单

**Files:**
- Modify: `macOS/Sources/Todo/Views/SidebarView.swift`、`macOS/Sources/Todo/App/AppModel.swift`（或现有列表上下文菜单文件）、`macOS/Sources/Todo/Views/SettingsView.swift`

**Interfaces:**
- Consumes: `SyncController`、`SyncStore.spaces()`、`SyncStore.listSpace(listId:)`
- Produces:
  - 侧边栏在「我的列表」下新增「共享」区：按共享空间 `alias` 分组展示归属该空间的列表（用 `list_space` 过滤，迁移过来的列表不从「我的」区再显示），共享列表行显示共享图标（如 `person.2`）；无共享空间时不显示该区。
  - 列表右键菜单新增：私有列表显示「分享给家人…」（弹窗可选已有共享空间或新建命名，调 `SyncController.shareList`）；共享列表显示「取消分享」（`unshareList`）。
  - 创建/移动任务到共享列表时走既有 Repository 逻辑，op 自动路由到共享空间（已由 Task 7 覆盖）。
  - 删除共享列表沿用既有 `ListRepository.delete`（会生成 delete op 广播给其他成员）。

- [ ] **Step 1: 实现侧边栏过滤与菜单动作**

- [ ] **Step 2: 构建 + 既有 macOS 测试通过，人工冒烟（Task 19 第 2、5 项）**

Run: `swift build --package-path macOS && swift test --package-path macOS`
Commit: `feat(macos): shared lists sidebar and share menu`

---

## M4 — iOS 接入

### Task 14: iOS 同步设置与共享侧边栏

**Files:**
- Modify: `iOS/TodoIOS/SettingsView.swift`、`IOSSidebarView.swift`、`IOSAppModel.swift`、`TodoIOSApp.swift`
- Create: `iOS/TodoIOS/IOSSyncView.swift`（可选，放同步设置子页）

**Interfaces:**
- Consumes: `TodoCore` 的 `SyncController`（若控制器目前依赖 macOS 的 `AppModel`，把其「刷新回调」抽象为 `onApplied: () -> Void` 放进 `TodoCore/Sync`，macOS/iOS 各自注入；iOS 复用同一 `SyncController` 逻辑，或复制薄壳只保留 `URLSessionSyncTransport` 与 UI 绑定——实现时优先把 `SyncController` 移到 `TodoCore`，macOS 侧仅保留 `@MainActor ObservableObject` 观察包装）
- Produces: iOS 设置页「同步」入口（开启/密钥/加入共享空间/状态）；iOS 侧边栏「共享」区分组；前后台切换触发 `syncAllNow`/`stop`（`scenePhase`）。

- [ ] **Step 1: 把同步控制逻辑迁到 `TodoCore`（如需要）并实现 iOS UI**

- [ ] **Step 2: 构建与测试**

Run: `xcodebuild -project iOS/TodoIOS.xcodeproj -scheme TodoIOS -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`
Run: `swift test --package-path TodoCore`
Commit: `feat(ios): sync settings and shared lists sidebar`

---

## M5 — web 端

### Task 15: web 同步基础（分数位置迁移、HLC、Crypto、协议）

**Files:**
- Create: `web/src/sync/fractional.ts`、`crypto.ts`、`hlc.ts`、`protocol.ts`、`wire.ts`、`web/src/sync/sync.test.ts`
- Modify: `web/src/types.ts`（`Task.position`/`myDayPosition`、`TodoList.position`、`Step.position`/`myDayPosition` 改为 `string`；`TodoList` 增加 `position` 字段或复用现有排序依据——以现有 `logic.ts` 排序逻辑为准调整）、`web/src/store.ts`（`normalizeState` 把旧数值位置按顺序迁移为字符串分数串；所有创建/重排逻辑改用 `fractional.ts`）、`web/src/logic.ts`

**Interfaces:**
- Consumes: WebCrypto `crypto.subtle`、`TextEncoder`
- Produces:
  - `fractional.ts`：`between(lower: string | null, upper: string | null): string`（Swift `FractionalPosition.between` 的逐行移植）；`migrateNumberPositions(values: {id, number}[]) -> Map<id, string>`。
  - `crypto.ts`（async）：`newKey()`、`normalizeKey()`、`spaceIdForKey(key)`、`base32Encode/Decode`（与 Worker `protocol.ts` 相同实现，可复制同一文件逻辑）。
  - `hlc.ts`：`HLCClock` 类（`next(nowMs)`、`observe(stamp)`、`isNewer(a, b)`、`parseMs`）。
  - `protocol.ts`：`WireOp`、`SequencedOp`、`AckedOp`、`OpsPage`、WS 消息类型与解析。
  - `wire.ts`：`fieldsOfList/Task/Step/Group`（把 domain 对象映射为 wire 字段字典，日期 UTC ISO 毫秒、日期字段 `YYYY-MM-DD`、`recurrence` 对象、`position` 字符串）、`changedFields(old,new)`。

- [ ] **Step 1: 写失败的 `sync.test.ts`**

用例：
1. `fractional.between` 与 Swift 测试同一组向量（从 `FractionalPositionTests.swift` 复制输入输出）；插入 a/b 之间字典序保持；连续尾部追加。
2. `spaceIdForKey` 与 Worker/Swift 同一固定 key → 同一 32 位 hex。
3. HLC 与 Swift 同场景（同毫秒递增 counter、时钟回拨、observe 后推进）。
4. `normalizeState` 旧数据迁移：给定含数值 position 的旧 state，载入后同列表任务保持原相对顺序且 position 为字符串；重复载入幂等。
5. `fieldsOf*` 键集合、UTC 时间格式、null 字段、changedFields 行为。

Run: `cd web && npm test`
Expected: FAIL

- [ ] **Step 2: 实现并迁移 `logic.ts`/`store.ts` 中数值位置用法，`npm run build` 通过**

Run: `cd web && npm test && npm run build`
Commit: `feat(web): fractional positions, hlc and sync wire helpers`

### Task 16: web 同步存储（IndexedDB）、Merger 与 Migrator

**Files:**
- Create: `web/src/sync/idb.ts`、`merger.ts`、`migrator.ts`、`web/src/sync/sync-store.test.ts`、`web/src/sync/merger.test.ts`
- Modify: `web/src/sync/wire.ts`（如需）

**Interfaces:**
- Consumes: IndexedDB、`hlc.ts`、`wire.ts`、`protocol.ts`
- Produces:
  - `idb.ts`：库 `todo-sync`，stores：`fields(spaceId, entity, entityId, field) -> {valueJSON, stamp}`、`outbox(opId) -> SpaceOp`（`bySpace` 索引）、`meta(key)`、`spaces(spaceId)`；提供 promise 化读写方法（`getField`、`upsertField`、`fieldsForEntity`、`allListSpaces`、`setListSpace`、`enqueueOp`、`pendingOps(spaceId, limit)`、`deleteOutbox(opIds)`、`getMeta/setMeta`、`spaces/addSpace/removeSpace/setLastSeq`、`removeSpaceData`）。在测试中可用 `fake-indexeddb`（devDependency，仅测试用）或抽 `KeyValueStorage` 接口用内存实现；优先使用内存接口 + 浏览器真实 IndexedDB 实现，保持三端本体零第三方依赖（测试 devDependency 可接受 `fake-indexeddb`）。
  - `merger.ts`：纯函数式 `applyRemote(state: AppState, ops: SequencedOp[], spaceId: string, store: SyncStateStore): Promise<{ state: AppState }>`，算法与 Swift `Merger` 等价：字段级 stamp 比较 → 写 `fields` → 更新 `listSpace/groupSpace` 归属 → 当 op 空间等于归属空间时从 `fields` 重建实体（列表/任务/步骤/分组；web state 无 tombstone 行：`deletedAt` 非空即从数组移除；`deletedAt` 置 null 时从 fields 重建对象重新插入；重建对象缺省字段用类型默认值）；更新空间 `last_seq`。
  - `migrator.ts`：`recordLocalDiff(prev: AppState, next: AppState, store, clock, deviceId)`（比较前后 state 得到新增/修改/删除实体：删除即生成 `deletedAt` 字段 op；路由空间规则同 Swift；入 outbox + 更新 fields）；`shareList`/`unshareList`/`createSharedSpace`/`joinSharedSpace`/`leaveSharedSpace`（与 Swift `SpaceMigrator` 等价，在 state + store 上操作，返回新 state 与新密钥）；`recordFullSnapshot`。
  - 注意与 reducer 的配合：远程应用不在 reducer 内直接做异步 IndexedDB，而是 `engine` 调 `applyRemote` 计算新 state 后 `dispatch({ type: 'SYNC_REPLACE_STATE', payload: { state } })`；`recordLocalDiff` 跳过该 action 以及 `IMPORT_STATE`（还原/导入不产生 op，见 Task 18）。

- [ ] **Step 1: 写失败的 `merger.test.ts` / `sync-store.test.ts`**

用例：
1. 字段级合并、同字段冲突、删除/恢复、幂等、乱序收敛（与 Swift `MergerTests` 同构的纯函数测试）。
2. 删除态重建：远端任务先被删除后又被置 `deletedAt:null` → 从 fields 重建后回到 tasks 数组。
3. 迁移共享：`shareList` 产生 target 全字段 op + source 删除 op，`listSpace` 指向 target；`unshareList` 往返数据保留；另一"设备"按两种顺序 apply 后 state 一致。
4. `recordLocalDiff`：本地改标题+改截止只生成 1 个 op；本地删除生成 `deletedAt` op；`SYNC_REPLACE_STATE`/导入不产生 op。

Run: `cd web && npm test`
Expected: FAIL

- [ ] **Step 2: 实现并跑测试**

Run: `cd web && npm test && npm run build`
Commit: `feat(web): sync store, merger and migrator`

### Task 17: web SyncEngine、store 挂接与 UI

**Files:**
- Create: `web/src/sync/engine.ts`、`web/src/components/SyncSettingsSection.tsx`（或并入 `SettingsDialog.tsx`）
- Modify: `web/src/App.tsx`（创建引擎、挂 `dispatch`/state 变更记录、`SYNC_REPLACE_STATE` action、BroadcastChannel 多标签领导选举）、`web/src/store.ts`（新增 action 类型、`SYNC_REPLACE_STATE`）、`web/src/components/SettingsDialog.tsx`（同步设置区）、`web/src/components/Sidebar.tsx`（共享区）、`web/src/components/ContextMenu.tsx` 与 `App.tsx` 菜单（分享/取消分享列表）

**Interfaces:**
- Consumes: `Browser WebSocket`、`fetch`、IndexedDB、`BroadcastChannel`、`merger`/`migrator`
- Produces:
  - `engine.ts`：`class WebSyncEngine`（start/stop/reloadSpaces/syncAllNow/notifyDirty/joinSpace/shareList/unshareList/leaveSpace/state 订阅），单标签领导：`BroadcastChannel('todo-sync')` 选主（最早打开的标签持连接；leader 变更时重建连接），跟随标签通过 channel 收到 `state-update`/`ops-applied` 后同步 state 到自身 reducer（简化实现：非 leader 只做本地持久化，不做 WS；leader 收到远端 op 后算出新 state 广播给其他标签应用）。
  - 发送给网络前密钥取 `localStorage['todo-web-sync-keys']`（JSON map spaceId→key）；Worker URL 存 `localStorage['todo-web-sync-worker-url']`。
  - `App.tsx`：在 `state` 的 `useEffect` 中与 `prevStateRef` 比较（若是远程应用/导入导致则跳过，用 ref 标记），调 `recordLocalDiff` 入队 + `engine.notifyDirty(spaceId)`；`visibilitychange`/`online` 事件触发 `syncAllNow`。
  - UI：设置对话框「同步」区（Worker 地址、开启我的同步/密钥复制、加入共享空间、退出）、侧边栏「共享」分组、列表右键「分享给家人/取消分享」。
  - 首次开启基线：`recordFullSnapshot` 遍历当前 state 生成 op 并 flush。

- [ ] **Step 1: 写失败的最小单测（engine 用 fake WebSocket/fetch 注入或拆出纯调度函数）**

用例：
1. outbox 按 200 条分批、每次 push 后按 ack 删除并更新 lastSeq（FakeTransport 注入）。
2. 收到 `ops` 触发 `requestStateApply` 回调且缺口时调用 pull。
3. 防抖 300ms 合并本地多次写。

Run: `cd web && npm test`
Expected: FAIL

- [ ] **Step 2: 实现引擎、App 挂接与 UI**

- [ ] **Step 3: 跑测试 + 构建**

Run: `cd web && npm test && npm run build`
Commit: `feat(web): sync engine, UI and multi-tab leadership`

---

## M6 — 收尾

### Task 18: 备份/还原/导入与同步口径

**Files:**
- Modify: `TodoCore` 备份/还原服务与 `LegacyImporter`（Swift）、`macOS`/`iOS` 设置文案、`web` 导入/重置流程
- Create/Extend: 相关测试

**行为：**
- 备份 zip **不包含**同步密钥（密钥本就在 Keychain / web localStorage，不入 `todo.sqlite` 备份；检查 web 导出 JSON 不含 `todo-web-sync-keys`）。
- 还原：Swift 还原 sqlite 后清空同步元数据（`crdt_fields`、`outbox`、`sync_spaces`、`list_space`、`list_group_space`、`sync_meta` 中除 `device_id` 外键），保留 `sync_enabled` 由用户选择重新输入密钥；web 重置 state 时同步清空 IndexedDB `todo-sync`；还原/清空不发送任何 op。
- 导入（LegacyImporter）：同步开启时改为追加模式（不 DELETE 现有表，全部用新 UUID 插入并走 `recordFullSnapshot` 生成 op，分批推送）；未开启同步保持原替换式行为。若开启同步且执行替换导入 → 先按「退出全部空间并清空同步元数据」处理，避免删除他の设备数据（导入后需重新配对/拉取）。测试覆盖两种模式。

- [ ] **Step 1: 写失败的测试（Swift：还原清元数据、导入追加生成 op；web：重置清 IndexedDB）**

- [ ] **Step 2: 实现并跑全部测试**

Run: `swift test --package-path TodoCore && cd web && npm test && npm run build`
Commit: `feat: backup/restore and import behavior with sync`

### Task 19: 部署文档与端到端验证

**Files:**
- Modify: `README.md`（同步章节：部署 `services/sync-worker`、`wrangler deploy`、`wrangler.toml` 的 `new_sqlite_classes`、Worker 地址配置、同步密钥与共享空间用法、免费额度说明）、`docs/superpowers/specs/2026-12-24-multi-device-sync-design.md`（若实现有偏差同步修订）

- [ ] **Step 1: 部署 Worker（本机 Cloudflare 账号）并跑通协议自测**

Run: `cd services/sync-worker && npx wrangler deploy`，记录 `https://todo-sync.<subdomain>.workers.dev`（无需付费计划）。
检查 Cloudflare 控制台确认为 Workers Free，DO 迁移为 SQLite 后端（`wrangler` 输出或 `wrangler d1`/dashboard 可见）。

- [ ] **Step 2: 照 spec §11.2 完成人工冒烟清单**

1. 本人 macOS 开启同步 → 配对 iOS（我的密钥）→ 私有列表互见；编辑实时到达。
2. macOS 私有列表 A + 共享列表 B：A 仅本人设备可见；B 在家人 iOS 加入共享空间后可见；家人在 B 的编辑回传；家人在自己私有列表 C 的编辑对本人不可见。
3. 断网后两端各改共享列表 B 同一任务不同字段与同字段 → 恢复网络后所有端收敛。
4. 删除/5 秒 Undo 跨端同步正确。
5. 取消分享列表 B：本人设备回到个人空间，家人端列表消失。
6. web 加入家庭共享空间三端互联；关闭同步后确认无网络请求（DevTools Network 为空）。
7. 备份/还原后重新输入密钥能同步且无重复数据。
8. Cloudflare 控制台 DO 指标（请求数、行读写、时长）在免费额度内，空闲时状态为 hibernated；连接空闲 5 分钟后时长不再增长。

- [ ] **Step 3: 全量测试与提交**

Run: `swift test --package-path TodoCore && swift test --package-path macOS && (cd web && npm test && npm run build) && (cd services/sync-worker && npm test)`
Commit: `docs: sync deployment guide and verification notes`
