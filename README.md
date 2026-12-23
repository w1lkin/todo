# Todo

macOS、iOS 与网页版本地待办应用（参考 Microsoft To Do 的功能模型）。无账号、无网络，数据全部保存在本地。

## 功能

- 列表（主题色、排序、显示/隐藏已完成）、待办、步骤、截止日期、提醒（本地通知）、重复任务、重要标记、备注
- 我的一天（手动加入 + 建议区，跨天自动失效）、计划、所有、已完成、全局搜索与 #标签
- 附件（文件复制本地、拖拽/粘贴图片、网页链接）、批量操作、拖拽排序、删除撤销
- 本地备份/还原（zip），首次启动自动备份且每 7 天一次（保留最近 5 份）
- 从本机 Microsoft To Do 数据一次性导入（设置 → 数据）

## 环境与构建

- macOS 14+ / iOS 17+，Xcode / Swift 6 工具链
- 工程结构：
  - `TodoCore/`：共享 Swift Package（模型、SQLite 存储、列表/任务/步骤/附件仓库、重复规则、导入与通知规划）
  - `macOS/`：macOS SwiftUI 应用，独立 Swift Package 并依赖 `../TodoCore`
  - `iOS/`：iOS SwiftUI 工程，依赖 `../TodoCore`
  - `web/`：网页版（React + TypeScript + Vite），数据保存在浏览器 `localStorage`
- 构建 macOS App：`./scripts/build-app.sh`，产物 `macOS/Todo.app`（ad-hoc 签名，可拖入 `/Applications` 长期使用）
- 构建 iOS 模拟器：`xcodebuild -project iOS/TodoIOS.xcodeproj -scheme TodoIOS -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`
- 运行共享核心测试：`swift test --package-path TodoCore`
- 运行 macOS 测试：`swift test --package-path macOS`
- 网页版开发：`cd web && npm install && npm run dev`
- 网页版构建：`cd web && npm run build`，产物 `web/dist/`（相对资源路径，可静态托管）
- 网页版测试：`cd web && npm test`
- 用 Xcode 打开 `TodoCore/Package.swift`、`macOS/Package.swift` 或 `iOS/TodoIOS.xcodeproj` 开发调试

## 数据位置

`~/Library/Application Support/Todo/`

- `todo.sqlite`：主数据库
- `attachments/`：附件副本
- `backups/`：自动/手动备份

详细设计见 `docs/superpowers/specs/2026-12-22-local-todo-design.md`。
