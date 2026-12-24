# Todo：多端同步设计（CRDT + 共享列表 + Cloudflare 免费方案）

- 日期：2026-12-24
- 状态：设计已确认（含家庭共享与私有列表需求），待制定实施计划
- 背景：现有 macOS / iOS（`TodoCore` + SwiftUI，SQLite）与 web（React + localStorage）三端数据各自独立。本期新增可选的多端同步，支持「与家人共享部分列表 + 各自保留私有列表」，满足「在线实时 + 离线增量」两条路径，并严格遵守成本约束：**Cloudflare 不付费，仅使用免费额度内可用的能力**。
- 与 `2026-12-22-local-todo-design.md` 的关系：该设计的「不做云同步、不发起网络请求」仍是默认行为——同步是**可选开关，默认关闭**；关闭时不初始化任何网络组件，行为与现状完全一致。

## 1. 目标与范围

### 1.1 本期做
- 同步实体：`lists`、`list_groups`、`tasks`、`steps`（含软删除字段 `deleted_at`）
- **空间模型**：每个用户有自己的个人空间（私有列表，仅本人设备可见）；共享列表放进共享空间（家人共用一个密钥共同编辑）；三端可同时显示「我的列表 + 共享列表」
- 冲突模型：**字段级 LWW（Last-Write-Wins）+ HLC（混合逻辑时钟）**，即 CRDT；同字段并发收敛到同一结果，不同字段并发互不覆盖
- 在线：WebSocket 实时推送（Cloudflare Durable Object，免费方案）
- 离线：本地 outbox 暂存，联网后按游标增量拉取 + 批量推送
- 无账号体系：用「同步密钥」在设备间配对/分享；服务端不存用户表与邀请记录
- 分享粒度：**列表级**（共享空间内所有列表对所有成员可见可编辑）

### 1.2 本期不做
- 附件（file / image / link）与二进制文件同步（v2 扩展点见 §9）
- 共享空间内的角色/权限区分（成员权限一致：都可读可写可删除；不做只读成员、不做成员管理界面，v2 预留）
- 列表级单条分享权限（共享空间内不支持「只给某人某一个列表」，见 §3.5）
- 端到端加密（密钥仅用于鉴权，服务端可见明文 payload；后续可叠加客户端 AES-GCM）
- 服务端搜索 / 聚合 / 历史版本
- 同步 `settings`（设备本地偏好）、`tags` / `task_tags`（由标题/备注派生，见 §3.4）
- 后台常驻同步：iOS 退后台、macOS 休眠时不联网，回到前台/联网后走离线增量

## 2. 总体架构

```
┌─────────────── 设备 A (macOS/iOS, TodoCore) ───────────────┐
│ View / AppModel → Repository → SQLite(domain 表)            │
│   └→ ChangeRecorder ⇄ crdt_fields(按空间) / outbox(按空间)   │
│   └→ Merger（字段级 LWW）                                    │
│   SyncEngine：个人空间 + 每个已加入共享空间各一条 WS/游标      │
└──────────────────────────┬──────────────────────────────────┘
                           │ TLS: WS / HTTP
┌──────────────────────────▼──────────────────────────────────┐
│ Cloudflare Worker (Free，一个部署服务所有用户与空间)          │
│  └─ 每个空间一个 SyncDO（SQLite 后端）                       │
│       个人空间 DO：只含私有列表 ops，密钥只在本人设备          │
│       共享空间 DO：只含共享列表 ops，家人持同一密钥            │
│       ops 表 = 追加式 op 日志；Hibernation API 维持 WS       │
└──────────────────────────▲──────────────────────────────────┘
                           │
┌──────────────────────────┴──────────────────────────────────┐
│ 家人设备 B (本人 + 其个人空间 + 共享空间) / web 端 / 家人设备 C │
└─────────────────────────────────────────────────────────────┘
```

- **服务端极简**：DO 只做「追加 op 日志 + 按 seq 增量读取 + 向同空间其它连接广播」，**不做合并、不维护业务状态、不做权限判断**（持有空间密钥即成员）。合并全部在客户端确定性完成。
- **私有与共享天然隔离**：私有列表 op 只写入个人空间的 DO；共享列表 op 只写入共享空间的 DO。家人持有共享空间密钥也读不到个人空间任何数据。
- 服务通过 `wrangler deploy` 部署到 `*.workers.dev`（免费子域，无需信用卡）；App 的 Worker 地址在设置中可配（默认填部署者的地址）。

## 3. 空间、密钥与分享模型

### 3.1 空间与密钥

- 一个**空间（space）**= 一个独立的 op 日志 + 一套密钥。
  - `personal` 个人空间：每个用户首次开启同步时创建，只放私有列表；密钥默认只留在本人设备（可用同一密钥配对本人多台设备）。
  - `shared` 共享空间：为分享列表而创建（如「家庭」），所有成员设备持有同一个密钥。
- 密钥：客户端本地生成 16 字节随机数，编码为 **Crockford Base32 26 字符**（大写、排除易混字符），展示时按 5 字符分组并配二维码，方便家人输入/扫码。
- 空间 ID：`spaceId = lower(hex(SHA-256(key)))[0..32]`（128 bit）。
- 鉴权为**无状态推导**：Worker 收到请求后重算 `spaceId` 与 URL 路径比对，不一致返回 401 / 关闭 4401。DO 不存任何密钥、会话或成员记录，**零额外写入**。
- 持有密钥即拥有该空间全部读写权；密钥通过 iMessage/AirDrop/二维码人工传递，不经服务端。
- 本地密钥保存：macOS/iOS 存 Keychain；web 存 localStorage（本地应用可接受）。
- 设备标识：每台设备本地生成随机 `deviceId`（UUID），存在 `sync_meta`，不随备份迁移。

### 3.2 实体归属空间

- 列表是空间归属的锚点：每个列表属于且只属于一个空间（个人空间或某个共享空间）；其下 `tasks`、`steps` 跟随列表的空间；`list_group` 属于所在空间。
- 本地维护 `list_space(list_id, space_id, owner_stamp)` 与 `list_group_space(group_id, space_id, owner_stamp)` 映射，用于：新 op 路由到正确空间、合并时判断哪一空间的字段可以落到 domain 表。
- 每个 op 带 `space` 维度（见 §5、§6）：`crdt_fields`、`outbox`、`last_seq` 都按空间隔离存储。

### 3.3 分享流程（列表移入共享空间）

1. 本人选中私有列表 → 「分享给家人」→ 选择**新建共享空间**（生成新密钥、可命名「家庭」）或**加入已有的共享空间**（输入密钥）。
2. 客户端执行「迁移」：给该列表及其 tasks/steps 在共享空间生成**全字段 create op**（stamp 取新 HLC，比原字段更新时间大）；同时给原个人空间生成对应实体的 `deletedAt = now` op。整体作为一次本地操作，UI 上列表立即显示「共享」标记。
3. 把共享空间密钥给家人（复制文本/二维码）；家人在自己设备「加入共享空间」，输入密钥后拉取到共享列表，出现在其侧边栏「共享」区域，同时其「我的空间」里的私有列表不受影响。
4. 家人对共享列表的新增/编辑/删除/完成等 op 都写入共享空间，所有成员实时/离线同步；每个成员同时也能在自己个人空间建私有列表，仅本人可见。

### 3.4 取消分享 / 退出 / 移出成员

- **取消分享单个列表**：反向迁移——在个人空间生成全字段 create op、在共享空间生成 delete op（本人在共享空间的 delete 生效；若本人想保留该列表的私有副本，其个人空间新副本使用同一 id，见 §7.1 的归属规则）。其他成员端该列表消失（变为删除态，30 天后本地物理清理）。
- **退出共享空间**：本机删除该空间的密钥与同步元数据（保留已下载的列表数据为只读本地副本或删除，由用户选择；v1 固定为删除本地共享空间数据）。
- **移出某个成员**：v1 不支持按成员吊销——密钥在成员设备本地，无法远端收回。可行做法是新建共享空间并迁移需要继续共享的列表、把新密钥发给其余成员，旧共享空间不再使用。v2 可增设每空间成员密钥列表（需服务端存成员记录，增加写入行数，暂不做）。
- **共享空间内权限**：所有成员同等权限（可新增/编辑/删除列表）。适合家人朋友互信场景；防误删依靠各端 5 秒 Undo 与软删除。

### 3.5 为什么按「共享空间」而不是按「单列表 ACL」

- 服务端零状态：持有密钥即空间成员，DO 无需成员表、无需按人过滤日志。
- 私密性边界清晰：私有 op 与共享 op 存在不同 DO，互不可见。
- 共享列表之间可共用一套密钥（一次分享多个列表只需发一次密钥）；不同圈子（如「家庭」「朋友」）各建一个共享空间即可。
- 代价：同一共享空间内无法做到「成员甲只看见列表 1、成员乙只看见列表 2」，需要隔离的列表请分到不同共享空间。

## 4. 数据模型与合并语义

### 4.1 实体与字段

`entity` 取值：`list`、`list_group`、`task`、`step`。`entity_id` 为对应行 `id`（UUID）。可同步字段如下（其余字段为本地簿记或派生数据）：

| entity | 字段 |
|---|---|
| `list` | `name`, `icon`, `themeColor`, `themeBackground`, `position`, `sortOrder`, `sortDirection`, `showCompleted`, `isDefault`, `groupId`, `deletedAt`, `createdAt` |
| `list_group` | `name`, `position`, `collapsed`, `deletedAt`, `createdAt` |
| `task` | `listId`, `title`, `notes`, `completedAt`, `dueDate`, `importance`, `reminderAt`, `recurrence`（整体对象）, `myDayDate`, `myDayPosition`, `position`, `source`, `deletedAt`, `createdAt` |
| `step` | `taskId`, `title`, `completed`, `position`, `deletedAt`, `createdAt` |

字段值编码（跨端规范）：

- 时间戳类（`createdAt`/`completedAt`/`reminderAt`/`deletedAt`）：**UTC ISO8601 带毫秒**，如 `2026-12-24T08:00:00.000Z`。两端存储格式仍是本地时区/原格式，由边界映射层转换（Swift 与 web 各自实现 `toWire` / `fromWire`）。
- 日期类（`dueDate`/`myDayDate`）：`YYYY-MM-DD`。
- `position`/`myDayPosition`：统一为 **Swift `FractionalPosition` 的字符串分数索引**（62 进制、字典序即顺序），两端使用同一算法与同一组互通测试向量。web 端把状态里的 position 字段由 `number` 迁移为 `string`（localStorage 载入时按现有先后顺序把数值重排为等价分数串），否则两端产生的序号不可比较。
- `null` 表示该字段为空（如 `completedAt=null` 未完成）；`recurrence` 为对象 `{type, interval, intervalType, daysOfWeek}`。
- `updatedAt` 不同步（本地保存最近一次应用 op 的墙钟）。

不同步的数据：

- `tags` / `task_tags`：由 `title + notes` 解析派生，两端每次保存/合并后本地重算（`TaskRepository.syncTags`），不同步。
- `attachments` 表、附件文件：见 §9。
- `settings`：设备本地。
- 物理清理（软删除 30 天）属本地行为；`crdt_fields` 中的墓碑**永不删除**，避免旧 op 复活已清理实体。

### 4.2 字段级 LWW + HLC

- **HLC**：`(ms, counter)`，以字符串 `stamp = "ms(13位补零).counter(5位补零).deviceId"` 表示，字典序即全序（`ms` 优先，同毫秒比 `counter`，再比 `deviceId` 打破平局）。
- 本地记录变更时：`ms = max(now, lastMs)`；若 `ms == lastMs` 则 `counter+1`，否则 `counter=0`；持久化回 `sync_meta`。收到远端 op 时把 `lastMs = max(lastMs, op.ms)`（吸收时钟）。
- **op**：
  ```json
  {
    "opId": "<deviceId>:<monotonicCounter>",
    "entity": "task",
    "entityId": "<uuid>",
    "stamp": "001767000000000.00000.<deviceId>",
    "fields": {"title": "买牛奶", "dueDate": "2026-12-25"}
  }
  ```
  一次本地事务内对同一实体的所有改动合并为**一个 op**（多字段共享同一 stamp）；`opId` 单调递增且全局唯一，重发幂等。
- **合并规则**：对 op 中每个字段，与本地 `crdt_fields(space_id, entity, entity_id, field)` 的已有 `stamp` 比较：
  - 更大的 `stamp` → 覆盖本地字段值；
  - 不大于 → 丢弃该字段（op 仍记录为已处理）。
  - 合并是交换、结合、幂等的，op 到达顺序不影响最终状态。
- 实体创建 = 一条含全部初始字段的 op；软删除/恢复都是对 `deletedAt` 字段的普通 LWW 赋值。

### 4.3 跨空间归属与落表规则

- 同一实体在不同空间各有一份 `crdt_fields`（key 含 `space_id`），互不覆盖。
- 归属判定：为每个列表/分组记录 `owner_space = 对其实体在所有空间中见过的最大 stamp 所在的 op 的空间`，同时记 `owner_stamp`。因为分享迁移时新空间的 create op stamp > 旧空间的 delete op stamp，归属会确定性收敛到新空间，与两台设备收到两空间 op 的先后顺序无关。
- **只有来自 `owner_space` 的字段会落回 domain 表**；其他空间的 op 只保留在各自的 `crdt_fields` 中。这样旧空间迟到的 delete op 不会把已分享的列表在新空间删掉。
- 任务与步骤跟随其所属列表的 `owner_space`；若收到未知 `listId` 的任务 op，先暂存该空间的 `crdt_fields`，待列表 op 到达后再落表。

### 4.4 冲突语义示例

| 场景 | 结果 |
|---|---|
| 同一人在 A 设备改 `title`，B 设备改 `dueDate` | 两个字段都保留 |
| 两人同时改 A 共享列表里同一任务 `title` | `stamp` 较大者胜（HLC） |
| 甲删除任务（`deletedAt`），乙改标题 | 删除保留（`deletedAt` 独立字段），标题修改也写入但不复活 |
| 甲删除后 5 秒内 Undo（`deletedAt=null` 新 stamp），乙无操作 | 任务恢复 |
| 甲完成，乙同时改标题 | 完成状态与标题都生效 |
| 甲乙同时拖拽同一任务 | `position` 按 LWW 取后者 |

## 5. 云端：Durable Object（免费方案约束）

### 5.1 免费额度与硬约束（Workers Free）

| 维度 | 每日额度（00:00 UTC 重置） | 约束 |
|---|---|---|
| 请求数 | 100,000 | 建 WS 连接算 1 次；**入站 WS 消息按 20:1 折算请求**；出站消息与自动 ping/pong 不计费 |
| 计算时长 | 13,000 GB-s | 按活跃 wall-clock；**空闲连接必须休眠** |
| 行读取 | 5,000,000 | |
| 行写入 | 100,000 | **最紧约束** |
| 存储 | 5 GB | |

- 免费额度按 **Cloudflare 账户**统计，不是按空间/用户：一个 Worker 部署承载全家人的个人空间 + 共享空间，共同消耗这一套额度。
- Free 方案**只能使用 SQLite 后端**的 DO：`wrangler.toml` 中迁移必须是 `new_sqlite_classes`；`new_classes`（KV 后端）在免费方案下不可用。
- 由额度推导出的设计护栏（实现时逐条遵守）：
  1. 使用 **WebSocket Hibernation API**：`ctx.acceptWebSocket(server)`（禁止普通 `ws.accept()`），消息处理放在 `webSocketMessage`/`webSocketClose`；禁止常驻定时器与 alarm 轮询。
  2. **1 个 op 恰好写 1 行**；服务端不维护设备游标、不写 ack 记录、不存会话/密钥/成员表。
  3. 客户端**无轮询**：仅事件驱动（本地编辑、启动/回前台、网络恢复、WS 重连）。
  4. 入站消息合批：本地编辑 300ms 防抖合并；单条 WS push ≤ 200 ops 且 ≤ 256 KB；单次 HTTP push ≤ 500 ops 且 ≤ 512 KB。
  5. 拉取分页：`limit` 默认 200、上限 500 行/次。
- 超限后果：任一维度超限后，账户下所有 SQLite DO 在重置前可能整体不可用（影响全家人）。

### 5.2 容量核算

个人：编辑 200 次/天 → 200 ops → **200 行写入**（额度 0.2%）；WS 连接 ~20 次/天；防抖后 push 消息 ~120 条 ≈ 6 请求；拉取 3 次 × 200 行。

家庭 5 人、每人 2 台设备、每人另有 1 个家庭共享空间：

- 总编辑 ~5 × 250 = 1,250 ops/天 → **约 1,250 行写入/天（1.25%）**，共享列表上的编辑与私有编辑都只记 1 op
- WS 连接：5 人 × 2 设备 ×（1 个人 + 1 共享）= 20 条长连接，重连/切前后台约 100 次请求/天；push 消息 ~30 请求/天 → 远低于 10 万
- 存储：~22 MB/空间/年（200 op/天），5 GB 总量可支撑十年以上
- Hibernation 下时长 ≈ 每次消息处理毫秒级；对比：一个 24h 常驻 DO 要 10,800 GB-s，占 83%

结论：家庭小规模远低于额度；**潜在风险仅在被大量公开用户共用同一 Cloudflare 账户时**（写入 10 万行/天约对应 10 万次编辑），自用/家庭可接受。

### 5.3 DO 存储 Schema

```sql
CREATE TABLE IF NOT EXISTS ops (
  seq        INTEGER PRIMARY KEY AUTOINCREMENT,
  op_id      TEXT NOT NULL UNIQUE,
  entity     TEXT NOT NULL,
  entity_id  TEXT NOT NULL,
  stamp      TEXT NOT NULL,
  payload    TEXT NOT NULL,           -- JSON: op.fields
  created_at INTEGER NOT NULL
);
```

- 写入：`INSERT OR IGNORE INTO ops(op_id, ...) VALUES (...)`；冲突（重发）时 `SELECT seq` 取原 seq 返回。
- 每个空间一个 DO（`env.SYNC_DO.idFromName(spaceId)`），**不按列表/任务拆分**；同一个空间的空间成员共享一个 DO。
- 本期不做压缩/快照（预留 `DELETE FROM ops WHERE seq <= ?` 压缩接口于 v2，且删除本身也算行写入）。

## 6. 传输协议

### 6.1 HTTP（离线增量 / 兜底）

- `GET /v1/spaces/{spaceId}/sync?since={seq}&limit=200`
  - 头：`Authorization: Bearer {spaceKey}`
  - 返回：`{ "ops": [ {seq, opId, entity, entityId, stamp, fields} ... ], "next": <最后一条 seq 或 since>, "hasMore": bool }`
- `POST /v1/spaces/{spaceId}/sync`（离线批量推送 / WS 不可用时兜底）
  - body：`{ "ops": [ {opId, entity, entityId, stamp, fields} ... ] }`
  - 返回：`{ "acked": [ {opId, seq} ... ] }`
- 错误：`401` 鉴权失败；`413` 批量超限；`400 {"error":"clock_skew"}`（stamp 超前服务器时间 10 分钟以上，客户端把 HLC 重置为服务器时间后重新盖章重发）。
- 个人空间与共享空间使用完全相同的接口，仅 `spaceId`/密钥不同。

### 6.2 WebSocket（在线实时）

连接：`GET /v1/spaces/{spaceId}/ws`（Upgrade）。为不让密钥出现在 URL，密钥走首条消息（web 端 `WebSocket` 无法带自定义头）：

```
C→S  {"t":"hello","key":"{spaceKey}","deviceId":"{id}","since":123}
S→C  {"t":"welcome","head":456}              // 鉴权失败则 close(4401)
S→C  {"t":"ops","ops":[...]}                 // 持续下发 seq>since 的历史分页 + 实时广播
C→S  {"t":"push","ops":[...]}                // 一批未同步 op
S→C  {"t":"ack","acked":[{"opId":"..","seq":457},...]}   // 仅发给发送方
                                             // 同空间其它连接收到 {"t":"ops","ops":[{"seq":457,...}]}
```

- 连接流程（客户端，按空间独立）：WS 打开并收到 `welcome` → 若 `head > lastSeq` 先补齐（走 WS 上的 `ops` 流或 HTTP 拉取）→ 补齐后 flush 该空间 outbox（按 outbox 顺序、合批推送）→ 进入实时态。
- 缺口检测：收到 `ops` 时若某条 `seq > lastSeq + 1`，暂停应用并立即 `GET ...?since=lastSeq` 补洞，再继续。
- `seq` 是**空间级**单调递增游标，与设备无关；客户端按空间持久化 `last_seq`。
- 服务端 DO 端（Hibernation 版）：
  - `fetch` 中 WS 升级：`ctx.acceptWebSocket(server)`；`webSocketMessage` 里解析 hello/push；`webSocketClose` 清理（重连由客户端负责）。
  - 广播用 `this.ctx.getWebSockets()` 遍历，跳过发送方 socket。`deviceId`/是否已 hello 用 `ws.serializeAttachment` 保存。
  - 每条 push 在一个隐式事务里逐条 `INSERT OR IGNORE`，收集 seq 后统一回 ack，再广播。
- 心跳与断线：客户端每 30s 发 WebSocket 协议层 ping 控制帧（不计入消息计费；运行时自动 pong，不唤醒休眠 DO）；45s 未收到 pong 判死，指数退避重连（1s/2s/4s…上限 30s，加抖动）；回到前台/网络可达时立即尝试一次重连。
- 多空间连接：每台设备对每个已加入空间各维持一条 WS（个人空间 1 条 + 每个共享空间 1 条）；全部 Hibernation，空闲不计时长。

## 7. 客户端设计

### 7.1 本地同步状态

**Swift（SQLite，Schema v4 迁移新增）**：

```sql
CREATE TABLE sync_spaces (
  space_id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,              -- personal | shared
  alias TEXT NOT NULL DEFAULT '',  -- 共享空间显示名，如「家庭」
  last_seq INTEGER NOT NULL DEFAULT 0,
  joined_at TEXT NOT NULL
);
CREATE TABLE crdt_fields (
  space_id TEXT NOT NULL,
  entity TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  field TEXT NOT NULL,
  value TEXT,                      -- JSON 编码值
  stamp TEXT NOT NULL,
  PRIMARY KEY (space_id, entity, entity_id, field)
);
CREATE TABLE outbox (
  op_id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL,
  entity TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  stamp TEXT NOT NULL,
  payload TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE sync_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
-- sync_meta: device_id / hlc_ms / hlc_counter / personal_space_id / baseline_done:{spaceId}
CREATE TABLE list_space (
  list_id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL,
  owner_stamp TEXT NOT NULL
);
CREATE TABLE list_group_space (
  group_id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL,
  owner_stamp TEXT NOT NULL
);
```

- 空间密钥存 Keychain（键为 `spaceId`）；`sync_spaces` 不存密钥。
- `list_space` / `list_group_space` 记录归属判定：对该实体见过的最大 stamp 所在的 op 空间（§4.3）。

**web**：同步元数据（按空间的字段时间戳、outbox、游标、HLC、`list_space`）存 **IndexedDB**（库 `todo-sync`，object store：`fields`、`outbox`、`meta`、`spaces`），避免撑爆 localStorage 的 5 MB 配额；业务状态仍留在 `todo-web-state-v1`（domain 数据仍全量一份，按列表所属空间归属）。

### 7.2 本地变更记录（ChangeRecorder）

- 同步未开启：recorder 全部 no-op，**零额外本地写入**。
- 同步开启后，每次通过 Repository（web 为 store 的写操作）落库时，在同一事务内调用 `record(entity, id, changedFields)`：
  1. 解析 op 所属空间：`list` → `list_space` 中的归属空间；`list_group` → `list_group_space`；`task` → 其 `listId` 的归属空间；`step` → 其 `taskId` 的 `listId` 归属空间（缺失则个人空间）；
  2. 取新 `stamp`（HLC 推进）；
  3. upsert `crdt_fields(space, ...)`；
  4. 写一条 `outbox(op_id, space, ...)`；
  5. 由 `SyncEngine` 触发该空间 flush（300ms 防抖）。
- 调用点收敛：Swift 在 `ListRepository`/`TaskRepository`/`StepRepository` 的写方法内；web 在 `store.ts` 的写操作内，**不改动界面层**。

### 7.3 合并应用（Merger）

- 输入某空间的一批带 `seq` 的 op（按 `seq` 升序），在一个事务（web 为一次状态提交）内逐条应用：
  1. 字段级比较 `stamp`，只保留胜出的字段写入 `crdt_fields(space, ...)`；
  2. 更新实体归属：对 `list`/`list_group`，若 op.stamp > 该实体 `owner_stamp`，则更新归属空间与 `owner_stamp`；
  3. 若 op 的空间 == 实体当前归属空间（tasks/steps 取所属列表的归属空间）→ 把胜出字段映射回 domain 表（SQL `UPDATE` 对应列 / web 覆盖对应对象属性），`entity` 缺失时先建骨架行（`INSERT OR IGNORE`）；否则只留在 `crdt_fields`，不改 domain；
  4. `task` 落表后重算 `tags`/`task_tags`（调 `syncTags`）；
  5. 应用结束：更新该空间 `last_seq = max(lastSeq, 已应用的最大 seq)`；触发 UI 刷新与 `NotificationService` / `NotificationPlanner` 全量重排。
- 幂等：同一 op 重复应用无副作用（stamp 比较直接丢弃）；`outbox` 中的 op 被自己的 ack 移除，但 `crdt_fields` 里的 stamp 保留。
- 应用 op 产生的 domain 写入**不得再生成 outbox**（recorder 提供 `suppress` 开关，合并/迁移路径关闭记录）。

### 7.4 触发时机与开关

- 开启路径（设置 → 同步）：
  - 首次开启：显示「我的同步密钥」（个人空间，可配对本人其它设备）。
  - 「加入共享空间」：输入共享空间密钥（或扫码）→ 本地建 `sync_spaces(kind=shared)` → 连接并拉取历史。
- 分享列表（§3.3）与取消分享（§3.4）由专门迁移函数完成，一次本地事务内生成新旧空间两组 op。
- 关闭：断开全部 WS、停止 flush，**保留** `crdt_fields`/`outbox`/`last_seq` 与空间列表，重新开启可续传。
- 触发：应用启动/回前台、网络恢复、本地写操作（防抖）、WS 重连成功。
- 已有本地数据的第二台设备加入同一密钥时：先拉远端再合并，两边数据**并集**合并（不替换本地数据）；同一列表的并发修改按 §4.2 规则收敛。
- 分享/迁移时若列表实体量较大（几百任务）：create op 批量推送（HTTP 分批 ≤ 500 ops/批），仍远低于每日写入额度。

## 8. 冲突语义与已知限制

### 8.1 合并语义示例

见 §4.4。

### 8.2 已知限制（本期接受）

1. **重复任务并发完成**：两台设备各自完成同一个重复任务会各生成一个下一实例（两个不同 UUID 新任务）。后续可用 `(源任务 id, 到期日)` 的幂等规则收敛，本期不处理。
2. **附件不同步**：其他设备（含家人）看不到附件（见 §9）。
3. **多设备各自新建默认列表**：空数据的两台设备各自初始化会得到两个「任务」默认列表；建议先在一台设备开启同步、其余设备输入密钥加入。
4. **替换式导入与同步冲突**：同步开启后，「从 Microsoft To Do 导入」改成**追加导入**语义（新 UUID，不做本地清空）；或先关闭同步并退出空间后导入。备份「还原」清空本地同步元数据（`crdt_fields`/`outbox`/`last_seq` 与空间列表），还原后需重新输入同步密钥走一次全新同步；备份 zip 中**排除同步密钥**（Keychain 之外不落盘到备份）。
5. **长期离线设备的旧编辑**：离线超过 30 天、已被其它设备物理清理的任务，若旧设备再推新 op 会按 LWW 让该实体以新内容复活；属罕见场景，接受。
6. **时钟异常**：设备时钟严重超前会使其编辑在一段时间内持续胜出；服务端对超前 10 分钟以上的 stamp 返回 `clock_skew` 拒收并让客户端重置 HLC。
7. **服务端明文**：payload 未加密，Cloudflare 侧可见；个人/家庭待办场景接受，不提供 E2E。
8. **共享空间密钥管理**：持有密钥即成员，无法单独吊销某个成员（需重建空间，见 §3.4）；每台设备需单独加入共享空间（不随个人空间同步自动下发共享密钥）。
9. **共享空间内无角色**：所有成员可改名/删除共享列表、删除任务；依赖 Undo/软删除与互信。
10. **web 端多标签页**：同一浏览器多标签共享 localStorage，需以 BroadcastChannel 协调「单标签持有各空间 WS 连接、op 记录后广播给其它标签」（实现阶段再落）。

## 9. 附件与后续扩展（v2 预留）

- `attachment` 作为 `entity` 加入同步，字段表：`taskId`, `kind`, `displayName`, `storedPath`(改为内容哈希 id), `webLink`, `mime`, `size`, `deletedAt`, `createdAt`。
- 链接类附件（`kind=link`）纯元数据，可直接同步；文件/图片二进制按 SHA-256 内容寻址，客户端上传/下载走单独的 blob 接口（候选：Cloudflare R2 免费层：10 GB 存储、出站免费；若不使用 R2 则复用 DO 分块存储但受 5 GB 总量与请求额度限制）。
- 共享空间内的附件同样按空间隔离：共享列表的附件上传到共享空间对应的 blob 区；私有附件留在个人空间。
- 本期不实现任何附件同步逻辑，`outbox` 中也不会出现 `attachment` 实体。

## 10. 工程落位

### 10.1 新增目录
- `services/sync-worker/`（Cloudflare Worker 项目，独立 npm 工程，不参与 `swift build`）
  - `wrangler.toml`（`new_sqlite_classes = ["SyncDO"]`）
  - `src/index.ts`（Worker 路由 + `SyncDO` 类 + hibernation 处理器）
  - `src/protocol.ts`（共享的 op/消息类型定义与校验）
  - `test/`（`vitest` + `@cloudflare/vitest-pool-workers`，覆盖鉴权、幂等、增量分页、广播）
- `TodoCore/Sources/TodoCore/Sync/`
  - `HLC.swift`、`SyncOp.swift`、`Crypto.swift`（SHA-256 / Base32 / 随机源）、`ChangeRecorder.swift`、`Merger.swift`、`SpaceMigrator.swift`（分享/取消分享迁移）、`SyncEngine.swift`（每空间 WS + HTTP + 重连退避）、`SyncSchema.swift`
  - 修改：`Schema.swift`（v4）、三个 Repository 写方法接 recorder、`SettingsRepository` 存空间开关与别名
- `web/src/sync/`
  - `hlc.ts`、`op.ts`、`sha256.ts`、`base32.ts`、`idb.ts`、`merger.ts`、`migrator.ts`、`engine.ts`
  - 修改：`store.ts` 写操作接记录、`SettingsDialog.tsx` 增加同步面板、`App.tsx` 挂载引擎启停、列表侧栏分组（共享空间区域）
- macOS / iOS 设置窗口增加「同步」区块：我的同步密钥、已加入的共享空间列表（添加/退出）、分享列表入口；侧边栏在「我的列表」之下增加「共享」区（按共享空间别名分组，带共享图标）。
- web 侧栏同样增加共享列表分组与来源标记。

### 10.2 实施里程碑
- M0：Worker + DO（SQLite 后端 + Hibernation）跑通协议，单测：鉴权 401、重复 opId 幂等、分页增量、多连接广播、批量上限、`clock_skew` 拒收。
- M1：TodoCore 同步核心：HLC、op、Schema v4（含 `sync_spaces`/`list_space`）、recorder、merger 与归属判定；单测含收敛性属性测试（多客户端随机乱序 op → 最终 `crdt_fields` 与 domain 状态一致），以及跨空间迁移（分享/取消分享）的乱序到达测试。
- M2：TodoCore SyncEngine（多空间连接）+ 设置 UI（我的密钥/开关/状态）：单用户多设备私有同步跑通。
- M3：共享空间与分享：`SpaceMigrator`、加入/退出共享空间、分享/取消分享列表 UI、侧边栏共享区、家人设备联调。
- M4：iOS 共用 TodoCore 同步层，仅补设置与侧边栏 UI。
- M5：web 侧同步（IndexedDB、merger、migrator、engine、设置面板、共享分组、多标签协调）。
- M6：收尾：备份/还原与导入的口径改造、钥匙串/密钥排除策略、手动冒烟与额度观测验证。

## 11. 验证

### 11.1 自动化
- HLC 推进与全序比较（同毫秒、时钟回拨、吸收远端时钟）。
- 合并收敛性：2~3 个客户端随机生成编辑/删除/恢复 op，按任意排列应用到各端与基线状态，断言最终 state 与 `crdt_fields` 一致。
- 跨空间归属：分享迁移的「新空间 create + 旧空间 delete」两空间 op 以任意顺序到达各端，断言最终归属新空间且 domain 正确；取消分享反向同理。
- op 编解码往返（两端的 wire 值映射：时间、日期、position、recurrence）；密钥 Base32 编解码。
- ChangeRecorder：一次事务多字段只产生 1 个 op；按实体正确路由空间；迁移与合并不产生 outbox（suppress 生效）。
- outbox 幂等重发（同 opId 两次 push，服务端只保留 1 行、返回同 seq）。
- Worker 路由鉴权、分页、广播、批量上限、时钟护栏。
- web 端：`logic.test.ts` 风格补充 merger/HLC/迁移测试。

### 11.2 手动冒烟
1. 本人 macOS 开启同步 → 配对 iOS（我的密钥）→ 两端私有列表互见；编辑任务标题/日期的实时到达耗时符合预期。
2. macOS 新建私有列表 A、共享列表 B：A 只在本人的两台设备可见；B 在家人 iOS（加入共享空间）上可见。家人在 B 上的编辑实时同步回本人所有设备；家人在自己「我的空间」新建私有列表 C 对本人不可见。
3. 断网：本人和家人在共享列表 B 上各自编辑同一任务的不同字段与同一字段 → 恢复网络 → 所有端收敛且与预期一致；期间离线编辑的私有列表也增量补齐。
4. 删除后另一端保持删除；5 秒内本端 Undo 恢复；另一端同步恢复。
5. 取消分享列表 B：本人设备该列表回到个人空间；家人端列表消失（删除态）。
6. web 端加入家庭共享空间，三端互联；关闭同步后确认零网络请求。
7. 备份/还原后重新输入密钥能重新同步且无重复数据。
8. 在 Cloudflare 控制台确认 DO 指标（请求数、行读写、时长）在免费额度内，且空闲时处于 hibernated 状态。
