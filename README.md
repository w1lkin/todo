# Todo

macOS 本地待办应用（参考 Microsoft To Do 的功能模型，SwiftUI 原生实现）。无账号、无网络，数据全部保存在本机。

## 功能

- 列表（主题色、排序、显示/隐藏已完成）、待办、步骤、截止日期、提醒（本地通知）、重复任务、重要标记、备注
- 我的一天（手动加入 + 建议区，跨天自动失效）、计划、所有、已完成、全局搜索与 #标签
- 附件（文件复制本地、拖拽/粘贴图片、网页链接）、批量操作、拖拽排序、删除撤销
- 本地备份/还原（zip），首次启动自动备份且每 7 天一次（保留最近 5 份）
- 从本机 Microsoft To Do 数据一次性导入（设置 → 数据）

## 环境与构建

- macOS 14+，Xcode / Swift 6 工具链
- 构建 App：`./scripts/build-app.sh`，产物 `Todo.app`（ad-hoc 签名，可拖入 `/Applications` 长期使用）
- 运行测试：`swift test`
- 直接用 Xcode 打开 `Package.swift` 也可开发调试

## 数据位置

`~/Library/Application Support/Todo/`

- `todo.sqlite`：主数据库
- `attachments/`：附件副本
- `backups/`：自动/手动备份

详细设计见 `docs/superpowers/specs/2026-12-22-local-todo-design.md`。
