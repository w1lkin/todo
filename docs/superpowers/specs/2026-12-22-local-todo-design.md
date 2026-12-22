# LocalTodo：本地待办应用设计（参考 Microsoft To Do）

- 日期：2026-12-22
- 状态：设计已确认，待制定实施计划
- 背景：Microsoft To Do 将于 2027 年 6 月下线，应用市场缺少可接受的替代品。自研一个 macOS 本地待办应用，不登录、数据全本地，功能对齐 Microsoft To Do，界面按 macOS 原生风格重做。
- 工作名：`LocalTodo`（后续可改名）

## 1. 目标与范围

### 1.1 必做（本期，仅 macOS）
- 列表（含主题色/图标、排序设置、显示已完成开关、拖拽排序）
- 待办：标题、完成、截止日期、提醒、重复、重要（星标）、备注、步骤、附件、#标签
- 「我的一天」：手动加入 + 建议区 + 跨天自动失效
- 智能列表：我的一天、重要、计划、所有、已完成
- 搜索（标题、备注、步骤、标签）
- 拖拽排序、多选批量操作、行内添加与粘贴多行建多条任务
- 删除 Undo（软删除 + 5 秒撤销）
- 本地通知提醒（含通知操作：完成 / 延后 1 小时 / 延后到明天上午）
- 深色模式与跟随系统
- 本地备份/还原（zip）与自动备份（7 天一次，保留最近 5 份）
- 从本机 Microsoft To Do 数据迁移（一次性导入，含附件）

### 1.2 不做（本期明确排除）
- 不做登录、云同步、分享列表、指派他人、移动端
- 不做富文本备注（纯文本 + 自动链接识别）
- 不做 Microsoft To Do 的在线智能推荐
- 不修改、不注入原 Microsoft To Do App；逆向仅用于确认功能语义和字段映射

### 1.3 后续可选（不在本期）
- iPhone 端（受免费账号 7 天重签名限制，方案另定；若未来做，可复用 iCloud Drive 文件夹同步）
- 富文本备注、日历视图、导出 Markdown

## 2. 技术选型与架构

- 平台：macOS 14+（本机为 macOS 26.6.2 / arm64）
- 语言与框架：Swift 6 + SwiftUI + AppKit 辅助 + SQLite3（C API 轻封装）+ UserNotifications
- 工程形态：SwiftPM executable 工程（`Package.swift`），本机已安装完整 Xcode，可直接用 Xcode 打开开发；`swift build` 与 `scripts/build-app.sh` 可独立构建。无第三方依赖。
- 分层（每层单一职责）：
  - `Models`：纯数据结构（`TaskList`、`TaskItem`、`Step`、`Attachment`、`Tag`）
  - `Store`：`SQLiteDB` 封装、`Schema` 版本迁移、各 Repository（所有 SQL 只出现在此层）
  - `Services`：`NotificationService`、`RecurrenceService`、`AttachmentStore`、`LegacyImporter`、`BackupService`、`SearchService`
  - `Views` + `AppModel`（`@Observable`）：界面与状态，不直接访问 SQL
- 数据目录：`~/Library/Application Support/LocalTodo/`
  - `todo.sqlite`（主库）
  - `attachments/<uuid>/<原文件名>`（附件副本）
  - `backups/`（自动/手动备份）
- 单机离线运行，不发起网络请求（仅系统打开附件时才交给默认应用）。

### 2.1 数据流与并发
- 单写连接 + 串行队列；UI 层 `@MainActor`。
- 写操作走 Repository 事务 → 成功后更新 `AppModel` → Services 执行副作用（重排通知、生成重复下一实例、维护标签）。
- 读：直接按视图（列表/智能列表/搜索）执行 SQL，6k+ 任务量配合索引足够。

## 3. SQLite Schema

字段名采用 snake_case；所有实体的时间戳为本地时区 ISO8601 字符串，日期为 `YYYY-MM-DD`。

### 3.1 `lists`
`id TEXT PK`、`name`、`theme_color`、`theme_background`、`position TEXT`、`sort_order TEXT`（position / created / due / importance / alpha）、`sort_direction TEXT`（asc / desc）、`show_completed INTEGER`、`is_default INTEGER`、`created_at`、`updated_at`、`deleted_at`。

### 3.2 `tasks`
- `id TEXT PK`、`list_id TEXT`、`title`、`notes`
- `completed_at TEXT NULL`（NULL = 未完成）
- `due_date TEXT NULL`（仅日期，对齐原版「截止日期只有天」）
- `importance INTEGER`（0 普通 / 1 高）
- `reminder_at TEXT NULL`（本地日期时间；延后即改写此字段）
- 重复：`recurrence_type TEXT`（none / daily / weekly / monthly / yearly）、`recurrence_interval INTEGER`、`recurrence_interval_type TEXT`、`recurrence_days_of_week TEXT`（如 `1,3,5`，周一为 1）
- 我的一天：`my_day_date TEXT NULL`（归属日期）、`my_day_position TEXT NULL`
- `position TEXT`（字符串分数索引，拖拽只改一条）
- `source TEXT`（manual / imported / recurrence）
- `created_at`、`updated_at`、`deleted_at`
- 索引：`(list_id, deleted_at)`、`(deleted_at, completed_at)`、`(my_day_date)`、`(due_date)`、`(deleted_at, importance)`、`(reminder_at)`

### 3.3 `steps`
`id TEXT PK`、`task_id TEXT`、`title`、`completed INTEGER`、`position TEXT`、`created_at`、`deleted_at`。

### 3.4 `attachments`
`id TEXT PK`、`task_id TEXT`、`kind TEXT`（file / image / link）、`display_name`、`stored_path TEXT`（相对数据目录路径，link 类为空）、`web_link TEXT`、`mime TEXT`、`size INTEGER`、`created_at`、`deleted_at`。
文件一律复制进应用数据目录，不引用外部路径。

### 3.5 `tags` / `task_tags`
`tags(id, name UNIQUE)`、`task_tags(task_id, tag_id, PRIMARY KEY(task_id, tag_id))`。
从标题和备注中按 `#` + 连续有效字符（字母/数字/汉字/下划线）解析，保存任务时同步维护。

### 3.6 `settings`
`key TEXT PK`、`value TEXT`（主题、行为偏好、`legacy_import_done`、`last_backup_at` 等）。

### 3.7 排序位（字符串分数索引）
- 新任务/插入：生成介于相邻两个 position 之间的字符串，无需批量重排。
- 拖拽移动只更新被移动一项的 position。

## 4. 界面结构

单窗口三栏 `NavigationSplitView`，原生 macOS 风格，跟随明暗模式。

### 4.1 左栏（侧边栏）
- 顶部搜索框（`⌘F`）。
- 智能列表（固定顺序）：我的一天、重要、计划、所有、已完成。
- 用户列表：按拖拽顺序，左侧彩色圆点/图标 + 名称 + 未完成数；右键：重命名、主题色、删除；底部「＋ 新建列表」。
- 底部设置入口（`⌘,`）。

### 4.2 中栏（任务区）
- 头部：当前视图标题（用户列表可双击重命名）+「…」菜单（排序方式、显示/隐藏已完成、主题色、删除列表）。
- 删除列表需确认框：
  - **仅删除列表**：列表中未完成任务移入默认列表（`is_default = 1`），已完成任务软删除；
  - **连同任务一起删除**：列表中全部任务及其附件软删除；
  - 删除后若已无任何列表，自动创建一个默认列表（名称「任务」）。
- 行内添加框：回车创建并保持焦点；粘贴多行一次创建多条任务。
- 任务行：复选框、标题（完成划线）、徽标（截止日期、提醒、步骤进度 `n/m`、附件数、重要星标）；双击标题行内编辑。
- 拖拽排序；`⌘`/`Shift` 多选后出现批量操作条：完成/取消完成、移动到列表、加入我的一天、删除。
- 列表底部「已完成」可折叠区（受 `show_completed` 控制）。
- 智能列表呈现：
  - 我的一天：今天加入的任务（按 `my_day_position`）+「建议」区（未完成且截止日期 ≤ 今天或提醒在今天、且不在今天的任务，点击即加入）。
  - 重要：`importance = 1` 且未完成，已完成折叠在下方。
  - 计划：未完成且（有截止日期或提醒），按 已过期 / 今天 / 明天 / 本周 / 以后 分组，组内按日期升序。
  - 所有：全部未完成任务，行上显示所属列表。
  - 已完成：全部已完成任务，按列表分组，按完成时间倒序。
- 已完成任务在所有列表视图一律沉底；排序只作用于未完成区。
- 空状态：无任务、无搜索结果、无已完成。
- 搜索视图：实时搜索标题、备注、步骤、标签，结果按列表分组并高亮命中；搜索框为空时展示全部标签 chips，点击即按该标签过滤；任务行内高亮的标签同样可点击过滤。

### 4.3 右栏（任务详情，选中任务时出现）
- 标题（多行编辑）、重要开关、加入/移出我的一天。
- 步骤：勾选、编辑、拖拽排序、删除、「＋ 添加步骤」；全部步骤完成不自动完成任务。
- 属性行：截止日期、提醒（日期时间 + 快捷「今天晚些/明天早」）、重复规则选择器、所属列表。
- 备注：纯文本，自动识别链接。
- 附件：选择器多选文件、拖拽文件、粘贴剪贴板图片、添加网页链接；图片显示缩略图；支持打开、在访达显示、删除。
- 底部「删除任务」。

### 4.4 快捷键与菜单
- `⌘N` 新建任务、`⇧⌘N` 新建列表、`⌘F` 搜索、`⌘,` 设置、`⌘↩` 完成任务、`⌥⌘I` 显隐详情栏、上下键切换任务、`⌫` 删除选中任务（走 Undo）。
- 设置窗口：通用（启动选中视图、通知权限状态与发送测试通知）、数据（导入微软 To Do、备份/还原、打开数据目录）、外观（跟随系统/浅色/深色）。

## 5. 功能行为

### 5.1 提醒
- `reminder_at` 变化后由 `NotificationService` 全量重排：先按任务 id 前缀移除旧挂起通知，再为所有未完成且有提醒的任务挂 `UNCalendarNotificationTrigger`；重复任务只挂当前实例。
- 应用退出后，系统仍投递已挂起通知；首次使用时引导授权通知。
- 通知操作：完成、延后 1 小时、延后到明天上午；由 `UNUserNotificationCenterDelegate` 处理，应用未运行时先由系统启动应用。延后即更新 `reminder_at` 并重排。

### 5.2 重复
- 完成重复任务：当前任务置为完成，`RecurrenceService` 计算严格晚于今天且晚于当前截止日的下一次到期日，在同列表创建新任务：复制标题、备注、重要度、重复规则、附件（含文件副本）、标签，步骤重置为未完成。
- 提醒按原「截止日 → 提醒」偏移平移到新到期日并重新挂通知。
- 无截止日期的重复任务：首次设置重复时自动将截止日期补为今天。
- 应用关闭期间的 recurrence 不补偿生成，与 Microsoft To Do 行为一致；取消已完成的前一实例不会删除后一实例。

### 5.3 我的一天
- 归属由 `my_day_date` 决定，跨天自然失效，无需清理历史数据。
- 手动加入：详情太阳按钮、右键菜单、批量操作。
- 建议区口径：未完成 +（`due_date ≤ 今天` 或 `reminder_at` 在今天）+ 未加入今天。不做自动保留等额外规则。

### 5.4 步骤、附件
- 步骤进度徽标 `完成数/总数`；无步骤不显示。
- 附件入库即复制到数据目录（重名自动加序号）；删除任务时软删除附件记录，物理清理随软删除清理进行且跳过仍被引用的文件。

### 5.5 删除与 Undo
- 任务与步骤软删除（`deleted_at`），删除后底部 Undo 条存在 5 秒可撤销。
- 启动时清理 `deleted_at` 超过 30 天的记录及无引用附件文件。
- 删除列表弹确认框：仅删除列表 / 连同任务一起删除。

### 5.6 备份与还原
- 备份：`VACUUM INTO` 生成一致性 SQLite 快照，连同 `attachments/` 和 `manifest.json`（格式版本、导出时间）打包 zip，经保存面板导出。
- 还原：选择 zip → 校验 manifest 与 schema 版本 → 自动备份当前数据 → 整体替换 → 重新加载；失败回滚。
- 自动备份：启动时若距上次超过 7 天，在 `backups/` 静默生成，保留最近 5 份。

### 5.7 异常处理
- 数据库打不开或 schema 版本高于程序：显示可读错误并提供「还原备份」入口，不静默丢数据。
- 导入/还原全在事务内执行，失败回滚。

## 6. 旧数据迁移（Microsoft To Do 导入）

### 6.1 数据来源（只读）
- 数据库：`~/Library/Group Containers/UBF8T346G9.com.microsoft.to-do-mac/AccountData/userdatabase.db`（先复制 db、`-wal`、`-shm` 到临时目录再读）。
- 附件：`…/Documents/attachments/<账号ID>/<任务UUID>/<文件名>`。
- 入口：设置 → 数据 → 「从 Microsoft To Do 导入」；默认自动定位，权限受限时允许手动选择数据库文件与附件目录。

### 6.2 导入策略
- 替换式一次性导入：导入前强制自动备份当前数据，导入在单事务内完成；重复执行即覆盖。
- 导入结束展示报告：列表/任务/步骤/附件导入数量、仅云端无本地文件的附件清单。

### 6.3 映射
- `task_folders`（`deleted=0`）→ `lists`：`name`、`theme_color`、`theme_background`、`position`、`sorting_order`→`sort_order`、`sorting_direction`→`sort_direction`、`show_completed_tasks`→`show_completed`、`is_default`。
- `tasks`（`deleted=0`）→ `tasks`：
  - `task_folder_local_id`→`list_id`、`subject`→`title`、`body_content`→`notes`（按 `body_content_type` 将 HTML 转纯文本，保留换行与链接）
  - `status`+`completed_datetime`→`completed_at`；`due_date`→`due_date`；`importance`→`importance`
  - `is_reminder_on`+`reminder_datetime`→`reminder_at`
  - `recurrence_type/interval/interval_type/days_of_week`→对应重复字段
  - `committed_date`/`committed_order`→`my_day_date`/`my_day_position`（仅当天的会显示，其余自然过期）
  - `position`、`created_datetime`、`last_modified_date_time`→对应字段；`postponed_date` 丢弃
  - 标签按 §3.5 从标题/备注重新解析
- `steps`（`deleted=0`）→ `steps`：`task_local_id`、`subject`、`completed`、`position`、`created_datetime`。
- `linked_entities`（`deleted=0`）→ `attachments`：按 `entity_type` 区分文件/图片/链接；本地有文件的复制到数据目录；仅云端链接的保留为 link 附件；本地文件缺失的记录报告。
- 不迁移：`settings`、`assignments`、`members`、`groups`、`activity`，以及 `deleted` 记录。

### 6.4 需用 REA 确认的字段语义（目标二进制：本机 `/Applications/Microsoft To Do.app`）
- `importance` 数值枚举（高/普通）
- `body_content_type` 枚举（Text/HTML 等）
- `recurrence_interval_type` 枚举取值与 `reminder_type` 语义
- `due_date` 及时间字段的格式与时区
- `linked_entities` 与附件目录 UUID 的对应关系（`local_id` 还是 `online_id`）
- 仅做字段语义确认，不修改、不注入、不绕过原 App。

## 7. 工程、打包与验证

### 7.1 工程结构
- `Package.swift`（可执行产物 `LocalTodo`，macOS 14+）
- `Sources/LocalTodo/`：`App/`、`Models/`、`Store/`、`Services/`、`Views/`
- `Tests/LocalTodoTests/`：核心逻辑与存储测试
- `scripts/build-app.sh`：`swift build -c release` → 组装 `LocalTodo.app`（Info.plist：bundle id `local.welkin.localtodo`、`NSPrincipalClass=NSApplication`、通知用途描述）→ `codesign --force --deep --sign -`（ad-hoc）→ 复制到目标位置
- 开发时可用 Xcode 打开 `Package.swift`（Preview、LLDB、Instruments）；无 Xcode 时命令行亦可构建

### 7.2 自动化测试
- `swift test`（或 `xcodebuild test`）覆盖：重复规则下次日期计算、字符串分数排序位插入、`#标签` 解析、HTML 转纯文本、Repository 事务、软删除清理、备份/还原校验逻辑
- 导入器测试：用本机旧库拷贝（只读）核对导入数量与字段抽样

### 7.3 UI 验证
- 构建 `.app` 后人工冒烟清单：启动与窗口、新建列表/任务/步骤、拖拽排序、多选批量、完成/撤销、我的一天跨天逻辑、搜索与标签、附件复制与打开、删除 Undo、备份与还原
- 真实本地通知：授权、到点触发、退出后仍投递、通知操作回写数据

### 7.4 前置技术验证（写主体功能前先做最小验证）
1. SwiftPM 构建的 SwiftUI `.app` 正常启动、菜单栏、窗口恢复。
2. ad-hoc 签名 bundle 的 `UNUserNotificationCenter` 授权、定时触发、退出后投递与操作回调。
3. 读取 Microsoft To Do 组容器是否被系统权限拦截（被拦截则引导授权或手动选文件）。
4. 6k+ 任务下列表查询、排序与滚动的流畅度。

## 8. 风险与兜底

- **通知权限/投递异常**：若 ad-hoc 签名下本地通知受限，依次兜底：把 App 移至 `/Applications` 再授权；用 `LaunchAgent` + 系统通知脚本投递（仅兜底）。
- **旧数据容器读取受限**：手动选择 `userdatabase.db` 与 `attachments/` 目录；导入器同样可用。
- **逆向确认项与预期不符**：映射层集中在一处，按 REA 结论修正映射即可，不改动核心模型。
- **无开发者账号**：Mac 本地 ad-hoc 签名即可长期使用；不依赖付费能力（CloudKit 等均不使用）。

## 9. 非功能约束

- 完全离线、无账号、无遥测。
- 数据可带走：备份 zip 自描述（manifest），还原不依赖原 App。
- 关键操作可逆：删除有 Undo 与软删除清理；导入/还原前自动备份。
- 性能：6k+ 任务列表首屏与搜索即时响应。
