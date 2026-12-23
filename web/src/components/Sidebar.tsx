import { useEffect, useMemo, useRef, useState } from 'react'
import {
  Check,
  CircleCheck,
  CalendarDays,
  ChevronRight,
  FolderPlus,
  ListTodo,
  Plus,
  Search,
  Settings,
  Star,
  Sun,
  X,
} from 'lucide-react'
import {
  isSidebarItemVisible,
  listDisplayIcon,
  listIncompleteCounts,
  listSelection,
  listsInGroup,
  smartSelection,
  ungroupedLists,
  visibleSmartViews,
  visibleUserLists,
} from '../logic'
import {
  DEFAULT_ICON,
  ICON_PRESETS,
  THEMES,
  THEME_ORDER,
  type AppState,
  type ListGroup,
  type SmartView,
  type TodoList,
} from '../types'
import ContextMenu, { type MenuEntry } from './ContextMenu'

interface SidebarProps {
  state: AppState
  selection: string
  query: string
  searched: boolean
  open: boolean
  focusSearchTick: number
  newListTick: number
  onSelect: (selection: string) => void
  onQueryChange: (value: string) => void
  onClearSearch: () => void
  onCreateList: (rawName: string) => void
  onUpdateList: (id: string, patch: Partial<TodoList>) => void
  onDeleteListRequest: (list: TodoList) => void
  onCustomIconRequest: (list: TodoList) => void
  onCreateGroup: (name: string) => void
  onRenameGroupRequest: (group: ListGroup) => void
  onUpdateGroup: (id: string, patch: Partial<Pick<ListGroup, 'name' | 'collapsed'>>) => void
  onDeleteGroupRequest: (group: ListGroup) => void
  onReorderLists: (orderedIds: string[]) => void
  onOpenSettings: () => void
  onClose: () => void
}

function SmartIcon({ view }: { view: SmartView }) {
  switch (view) {
    case 'myDay':
      return <Sun size={13} />
    case 'important':
      return <Star size={13} />
    case 'planned':
      return <CalendarDays size={13} />
    case 'all':
      return <ListTodo size={13} />
    case 'completed':
      return <CircleCheck size={13} />
  }
}

export default function Sidebar({
  state,
  selection,
  query,
  searched,
  open,
  focusSearchTick,
  newListTick,
  onSelect,
  onQueryChange,
  onClearSearch,
  onCreateList,
  onUpdateList,
  onDeleteListRequest,
  onCustomIconRequest,
  onCreateGroup,
  onRenameGroupRequest,
  onUpdateGroup,
  onDeleteGroupRequest,
  onReorderLists,
  onOpenSettings,
  onClose,
}: SidebarProps) {
  const counts = useMemo(() => listIncompleteCounts(state), [state])
  const smartViews = useMemo(() => visibleSmartViews(state), [state])
  const userLists = useMemo(() => visibleUserLists(state), [state])
  const ungrouped = useMemo(() => ungroupedLists(state), [state])
  const defaultList = state.lists.find((list) => list.isDefault) ?? state.lists[0]

  const searchRef = useRef<HTMLInputElement>(null)
  const addInputRef = useRef<HTMLInputElement>(null)
  const renameInputRef = useRef<HTMLInputElement>(null)
  const renameCancelledRef = useRef(false)

  const [adding, setAdding] = useState<'list' | 'group' | null>(null)
  const [addDraft, setAddDraft] = useState('')
  const [renamingId, setRenamingId] = useState<string | null>(null)
  const [renameText, setRenameText] = useState('')
  const [menu, setMenu] = useState<{ x: number; y: number; items: MenuEntry[] } | null>(null)
  const [draggingId, setDraggingId] = useState<string | null>(null)
  const [dropTargetId, setDropTargetId] = useState<string | null>(null)

  useEffect(() => {
    if (focusSearchTick > 0) searchRef.current?.focus()
  }, [focusSearchTick])

  useEffect(() => {
    if (newListTick > 0) beginAdd('list')
  }, [newListTick])

  useEffect(() => {
    if (adding) addInputRef.current?.focus()
  }, [adding])

  useEffect(() => {
    if (renamingId) {
      renameInputRef.current?.focus()
      renameInputRef.current?.select()
    }
  }, [renamingId])

  function beginAdd(kind: 'list' | 'group') {
    setAdding(kind)
    setAddDraft('')
  }

  function cancelAdd() {
    setAdding(null)
    setAddDraft('')
  }

  function submitAdd() {
    const trimmed = addDraft.trim()
    const kind = adding
    if (!trimmed) {
      cancelAdd()
      return
    }
    setAdding(null)
    setAddDraft('')
    if (kind === 'list') onCreateList(trimmed)
    else if (kind === 'group') onCreateGroup(trimmed)
  }

  function beginRename(list: TodoList) {
    renameCancelledRef.current = false
    setRenamingId(list.id)
    setRenameText(list.name)
  }

  function commitRename(list: TodoList) {
    if (renameCancelledRef.current) {
      renameCancelledRef.current = false
      return
    }
    const name = renameText.trim()
    setRenamingId(null)
    if (name && name !== list.name) onUpdateList(list.id, { name })
  }

  function openListMenu(event: React.MouseEvent, list: TodoList) {
    event.preventDefault()
    event.stopPropagation()
    const currentIcon = listDisplayIcon(list)
    const items: MenuEntry[] = [
      { label: '重命名', action: () => beginRename(list) },
      {
        label: '更改图标',
        submenu: [
          ...ICON_PRESETS.map((preset) => ({
            label: `${preset.icon}  ${preset.title}`,
            checked: currentIcon === preset.icon,
            action: () => onUpdateList(list.id, { icon: preset.icon }),
          })),
          { type: 'divider' as const },
          { label: '自定义图标…', action: () => onCustomIconRequest(list) },
          { label: '恢复默认图标', action: () => onUpdateList(list.id, { icon: DEFAULT_ICON }) },
        ],
      },
      {
        label: '更改颜色',
        submenu: THEME_ORDER.map((color) => ({
          label: THEMES[color].label,
          checked: list.color === color,
          action: () => onUpdateList(list.id, { color }),
        })),
      },
      {
        label: '移动到分组',
        submenu: [
          {
            label: '无分组',
            disabled: list.groupId == null,
            action: () => onUpdateList(list.id, { groupId: null }),
          },
          ...state.groups.map((group) => ({
            label: group.name,
            disabled: list.groupId === group.id,
            action: () => onUpdateList(list.id, { groupId: group.id }),
          })),
        ],
      },
      {
        label: list.showCompleted ? '隐藏已完成' : '显示已完成',
        action: () => onUpdateList(list.id, { showCompleted: !list.showCompleted }),
      },
      { type: 'divider' },
      { label: '删除列表…', danger: true, action: () => onDeleteListRequest(list) },
    ]
    setMenu({ x: event.clientX, y: event.clientY, items })
  }

  function openGroupMenu(event: React.MouseEvent, group: ListGroup) {
    event.preventDefault()
    event.stopPropagation()
    setMenu({
      x: event.clientX,
      y: event.clientY,
      items: [
        { label: '重命名分组', action: () => onRenameGroupRequest(group) },
        { type: 'divider' },
        { label: '删除分组', danger: true, action: () => onDeleteGroupRequest(group) },
      ],
    })
  }

  function handleListDrop(target: TodoList) {
    if (!draggingId || draggingId === target.id) return
    const ids = ungrouped.map((list) => list.id)
    const from = ids.indexOf(draggingId)
    const to = ids.indexOf(target.id)
    if (from < 0 || to < 0) return
    const [moved] = ids.splice(from, 1)
    ids.splice(to, 0, moved)
    const groupedIds = userLists
      .filter((list) => list.groupId != null && list.id !== draggingId)
      .map((list) => list.id)
    onReorderLists([...ids, ...groupedIds])
  }

  const renderListRow = (list: TodoList, indented = false, showCount = true) => {
    const key = listSelection(list.id)
    const active = selection === key
    const renaming = renamingId === list.id
    const draggable = !list.isDefault && !indented && list.groupId == null && !renaming
    return (
      <div
        key={list.id}
        className={`nav-row-wrap ${draggable ? 'draggable' : ''} ${draggingId === list.id ? 'dragging' : ''} ${dropTargetId === list.id ? 'drop-target' : ''} ${indented ? 'indented' : ''}`}
        draggable={draggable}
        onDragStart={(event) => {
          if (!draggable) return
          event.dataTransfer.effectAllowed = 'move'
          event.dataTransfer.setData('text/plain', list.id)
          setDraggingId(list.id)
        }}
        onDragEnd={() => {
          setDraggingId(null)
          setDropTargetId(null)
        }}
        onDragOver={(event) => {
          if (draggingId && draggingId !== list.id && list.groupId == null) {
            event.preventDefault()
            setDropTargetId(list.id)
          }
        }}
        onDrop={(event) => {
          event.preventDefault()
          handleListDrop(list)
          setDraggingId(null)
          setDropTargetId(null)
        }}
      >
        {renaming ? (
          <div className="nav-row renaming">
            <span className="nav-icon" aria-hidden="true">
              {listDisplayIcon(list)}
            </span>
            <input
              ref={renameInputRef}
              className="inline-rename-input"
              value={renameText}
              onChange={(event) => setRenameText(event.target.value)}
              onBlur={() => commitRename(list)}
              onKeyDown={(event) => {
                if (event.key === 'Enter') {
                  event.preventDefault()
                  event.currentTarget.blur()
                } else if (event.key === 'Escape') {
                  event.preventDefault()
                  renameCancelledRef.current = true
                  setRenamingId(null)
                }
              }}
              aria-label="列表名称"
            />
            {showCount && <span className="nav-count">{counts[list.id] ?? 0}</span>}
          </div>
        ) : (
          <button
            type="button"
            className={`nav-row ${active ? 'active' : ''}`}
            onClick={() => onSelect(key)}
            onContextMenu={(event) => openListMenu(event, list)}
            aria-current={active ? 'page' : undefined}
          >
            <span className="nav-icon" aria-hidden="true">
              {listDisplayIcon(list)}
            </span>
            <span className="nav-label">{list.name}</span>
            {showCount && <span className="nav-count">{counts[list.id] ?? 0}</span>}
          </button>
        )}
      </div>
    )
  }

  return (
    <aside className={`sidebar ${open ? 'mobile-open' : ''}`} aria-label="导航">
      <div className="sidebar-top">
        <div className="account-row">
          <div className="account-avatar" aria-hidden="true">
            <Check size={15} strokeWidth={3} />
          </div>
          <div className="account-copy">
            <div className="account-name">Todo</div>
            <div className="account-sub">本地待办</div>
          </div>
          <button
            type="button"
            className="icon-btn"
            onClick={onOpenSettings}
            aria-label="设置"
            title="设置"
          >
            <Settings size={15} />
          </button>
          <button
            type="button"
            className="icon-btn mobile-only"
            onClick={onClose}
            aria-label="关闭侧边栏"
          >
            <X size={18} />
          </button>
        </div>

        <label className="sidebar-search">
          <Search size={11} className="sidebar-search-icon" aria-hidden="true" />
          <input
            ref={searchRef}
            value={query}
            onChange={(event) => onQueryChange(event.target.value)}
            placeholder="搜索"
            aria-label="搜索"
            autoComplete="off"
            onKeyDown={(event) => {
              if (event.key === 'Escape' && (query || searched)) {
                event.preventDefault()
                onClearSearch()
              }
            }}
          />
          {(query || searched) && (
            <button
              type="button"
              className="search-clear-btn"
              onClick={onClearSearch}
              aria-label="清除搜索"
              title="清除搜索"
            >
              <X size={12} />
            </button>
          )}
        </label>
      </div>

      <div className="sidebar-scroll">
        <div className="sidebar-section">
          {smartViews.map((item) => {
            const key = smartSelection(item.key)
            const active = selection === key
            return (
              <div key={item.key} className="nav-row-wrap">
                <button
                  type="button"
                  className={`nav-row ${active ? 'active' : ''}`}
                  onClick={() => onSelect(key)}
                  aria-current={active ? 'page' : undefined}
                >
                  <span className="nav-icon" aria-hidden="true">
                    <SmartIcon view={item.key} />
                  </span>
                  <span className="nav-label">{item.label}</span>
                </button>
              </div>
            )
          })}
          {defaultList &&
            isSidebarItemVisible(state, `list:${defaultList.id}`) &&
            renderListRow(defaultList, false, false)}
        </div>

        <div className="sidebar-divider" role="separator" />

        <div className="sidebar-section">
          {ungrouped.map((list) => renderListRow(list))}

          {state.groups.map((group) => (
            <div key={group.id} className="sidebar-group">
              <button
                type="button"
                className="group-header"
                onClick={() => onUpdateGroup(group.id, { collapsed: !group.collapsed })}
                onContextMenu={(event) => openGroupMenu(event, group)}
                aria-expanded={!group.collapsed}
              >
                <ChevronRight
                  size={9}
                  strokeWidth={2.5}
                  className={`group-chevron ${group.collapsed ? '' : 'open'}`}
                />
                <span className="group-name">{group.name}</span>
              </button>
              {!group.collapsed && listsInGroup(state, group.id).map((list) => renderListRow(list, true))}
            </div>
          ))}
        </div>
      </div>

      <div className="sidebar-bottom">
        {adding ? (
          <div className="add-inline-row">
            <input
              ref={addInputRef}
              className="add-inline-input"
              value={addDraft}
              onChange={(event) => setAddDraft(event.target.value)}
              placeholder={adding === 'list' ? '列表名称' : '分组名称'}
              aria-label={adding === 'list' ? '列表名称' : '分组名称'}
              onKeyDown={(event) => {
                if (event.key === 'Enter') {
                  event.preventDefault()
                  submitAdd()
                } else if (event.key === 'Escape') {
                  event.preventDefault()
                  cancelAdd()
                }
              }}
            />
            <button
              type="button"
              className="icon-btn small"
              onClick={submitAdd}
              disabled={!addDraft.trim()}
              aria-label="确认"
              title="确认"
            >
              <Check size={14} />
            </button>
            <button
              type="button"
              className="icon-btn small"
              onClick={cancelAdd}
              aria-label="取消"
              title="取消"
            >
              <X size={14} />
            </button>
          </div>
        ) : (
          <div className="sidebar-bottom-row">
            <button type="button" className="new-list-btn" onClick={() => beginAdd('list')}>
              <Plus size={13} />
              新建列表
            </button>
            <span className="spacer" />
            <button
              type="button"
              className="icon-btn small"
              onClick={() => beginAdd('group')}
              aria-label="新建分组"
              title="新建分组"
            >
              <FolderPlus size={15} />
            </button>
          </div>
        )}
      </div>

      {menu && (
        <ContextMenu
          x={menu.x}
          y={menu.y}
          items={menu.items}
          onClose={() => setMenu(null)}
        />
      )}
    </aside>
  )
}
