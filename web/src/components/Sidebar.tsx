import { useMemo, useRef } from 'react'
import {
  CalendarDays,
  Check,
  CircleCheck,
  Download,
  ListTodo,
  Pencil,
  Plus,
  Star,
  Sun,
  Upload,
  X,
} from 'lucide-react'
import { listDisplayIcon, listSelection, listTaskCounts, smartSelection } from '../logic'
import { SMART_VIEWS, type AppState, type SmartView, type TodoList } from '../types'

interface SidebarProps {
  state: AppState
  selection: string
  today: string
  open: boolean
  onSelect: (selection: string) => void
  onNewList: () => void
  onEditList: (list: TodoList) => void
  onExport: () => void
  onImport: (file: File) => void
  onClose: () => void
}

function SmartIcon({ view }: { view: SmartView }) {
  switch (view) {
    case 'myDay':
      return <Sun size={18} />
    case 'important':
      return <Star size={18} />
    case 'planned':
      return <CalendarDays size={18} />
    case 'all':
      return <ListTodo size={18} />
    case 'completed':
      return <CircleCheck size={18} />
  }
}

export default function Sidebar({
  state,
  selection,
  today,
  open,
  onSelect,
  onNewList,
  onEditList,
  onExport,
  onImport,
  onClose,
}: SidebarProps) {
  const counts = useMemo(() => listTaskCounts(state, today), [state, today])
  const fileInputRef = useRef<HTMLInputElement>(null)

  return (
    <aside className={`sidebar ${open ? 'open' : ''}`} aria-label="导航">
      <div className="brand-row">
        <div className="brand">
          <div className="brand-mark" aria-hidden="true">
            <Check size={19} strokeWidth={3} />
          </div>
          <div>
            <div className="brand-name">Todo</div>
            <div className="brand-sub">本地待办</div>
          </div>
        </div>
        <button className="icon-btn mobile-only" onClick={onClose} aria-label="关闭侧边栏">
          <X size={20} />
        </button>
      </div>

      <div className="sidebar-scroll">
        <nav className="nav-group" aria-label="智能列表">
          {SMART_VIEWS.map((item) => {
            const key = smartSelection(item.key)
            const active = selection === key
            const count = counts[key] ?? 0
            return (
              <button
                key={item.key}
                className={`nav-item ${active ? 'active' : ''}`}
                onClick={() => onSelect(key)}
                aria-current={active ? 'page' : undefined}
              >
                <span className="nav-icon">
                  <SmartIcon view={item.key} />
                </span>
                <span className="nav-label">{item.label}</span>
                {count > 0 && <span className="nav-count">{count}</span>}
              </button>
            )
          })}
        </nav>

        <div className="sidebar-section-head">
          <span>我的列表</span>
          <button className="icon-btn small" onClick={onNewList} aria-label="新建列表" title="新建列表">
            <Plus size={16} />
          </button>
        </div>

        <nav className="nav-group" aria-label="我的列表">
          {state.lists.map((list) => {
            const key = listSelection(list.id)
            const active = selection === key
            const count = counts[key] ?? 0
            return (
              <div key={list.id} className={`list-nav-row ${active ? 'active' : ''}`}>
                <button
                  className="nav-item list-nav-main"
                  onClick={() => onSelect(key)}
                  aria-current={active ? 'page' : undefined}
                >
                  <span className="list-emoji" aria-hidden="true">
                    {listDisplayIcon(list)}
                  </span>
                  <span className="nav-label">{list.name}</span>
                  {count > 0 && <span className="nav-count">{count}</span>}
                </button>
                <button
                  className="icon-btn list-edit-btn"
                  onClick={() => onEditList(list)}
                  aria-label={`编辑列表 ${list.name}`}
                  title="编辑列表"
                >
                  <Pencil size={14} />
                </button>
              </div>
            )
          })}
        </nav>

        <button className="new-list-btn" onClick={onNewList}>
          <Plus size={16} />
          新建列表
        </button>
      </div>

      <div className="sidebar-footer">
        <div className="data-actions">
          <button className="footer-action" onClick={onExport} title="导出 JSON 备份">
            <Download size={15} />
            导出备份
          </button>
          <button
            className="footer-action"
            onClick={() => fileInputRef.current?.click()}
            title="导入 JSON 备份"
          >
            <Upload size={15} />
            导入备份
          </button>
          <input
            ref={fileInputRef}
            type="file"
            accept="application/json,.json"
            className="sr-only"
            onChange={(event) => {
              const file = event.target.files?.[0]
              if (file) onImport(file)
              event.target.value = ''
            }}
          />
        </div>
        <p className="privacy-note">数据仅保存在当前浏览器，不会上传</p>
      </div>
    </aside>
  )
}
