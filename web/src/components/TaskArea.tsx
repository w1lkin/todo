import {
  useEffect,
  useMemo,
  useRef,
  useState,
  type DragEvent as ReactDragEvent,
  type MouseEvent as ReactMouseEvent,
  type ReactNode,
} from 'react'
import {
  Bell,
  Calendar,
  CalendarDays,
  ChevronDown,
  ChevronRight,
  Circle,
  CircleCheck,
  Ellipsis,
  ListChecks,
  ListTodo,
  Menu,
  Paperclip,
  Plus,
  Repeat2,
  Search,
  Star,
  Sun,
  Trash2,
  X,
} from 'lucide-react'
import {
  allTags,
  dueDateTone,
  formatDateKeyLabel,
  formatReminder,
  groupCompletedByList,
  listDisplayIcon,
  listSortLabel,
  parseDateKey,
  parseSelection,
  recurrenceLabel,
  type TaskView,
} from '../logic'
import {
  LIST_SORT_OPTIONS,
  SMART_VIEWS,
  THEMES,
  THEME_ORDER,
  type AppState,
  type Attachment,
  type SortDirection,
  type Step,
  type Task,
  type ThemeColor,
  type TodoList,
} from '../types'
import ContextMenu, { type MenuEntry } from './ContextMenu'
import { PromptDialog } from './Dialogs'
import ListBackground from './ListBackground'

interface TaskAreaProps {
  state: AppState
  selection: string
  today: string
  tagFilter: string | null
  view: TaskView
  selectedTaskId: string | null
  checkedIds: Set<string>
  focusAddTick: number
  undo: { label: string; onUndo: () => void } | null
  onOpenSidebar: () => void
  onSelectTask: (taskId: string, event?: { metaKey?: boolean; ctrlKey?: boolean; shiftKey?: boolean }) => void
  onToggleComplete: (taskId: string) => void
  onToggleImportant: (taskId: string) => void
  onToggleMyDay: (taskId: string) => void
  onUpdateTaskTitle: (taskId: string, title: string) => void
  onMoveTask: (taskId: string, listId: string) => void
  onDeleteTask: (taskId: string) => void
  onReorderTasks: (orderedIds: string[], direction: SortDirection) => void
  onReorderMyDay: (orderedIds: string[]) => void
  onAddTasks: (titles: string[]) => void
  onUpdateList: (id: string, patch: Partial<TodoList>) => void
  onUpdateMyDayColor: (color: ThemeColor) => void
  onTagFilter: (tag: string | null) => void
  onBatchComplete: () => void
  onBatchAddToMyDay: () => void
  onBatchMove: (listId: string) => void
  onBatchDelete: () => void
  onClearChecked: () => void
  onBlankClick: () => void
}

const SMART_TITLES: Record<string, string> = {
  myDay: '我的一天',
  important: '重要',
  planned: '计划',
  all: '所有',
  completed: '已完成',
}

function EmptyState({
  icon,
  title,
  subtitle,
}: {
  icon: ReactNode
  title: string
  subtitle?: string
}) {
  return (
    <div className="empty-state">
      <div className="empty-icon">{icon}</div>
      <div className="empty-title">{title}</div>
      {subtitle && <div className="empty-subtitle">{subtitle}</div>}
    </div>
  )
}

function TaskBadges({
  task,
  list,
  steps,
  attachments,
  today,
  showListName,
}: {
  task: Task
  list?: TodoList
  steps: Step[]
  attachments: Attachment[]
  today: string
  showListName: boolean
}) {
  const hasDue = !!task.dueDate
  const hasReminder = !!task.reminderAt
  const hasRepeat = task.recurrence.type !== 'none'
  const hasSteps = steps.length > 0
  const hasAttach = attachments.length > 0
  const listName = showListName && list ? list.name : null
  if (!hasDue && !hasReminder && !hasRepeat && !hasSteps && !hasAttach && !listName) return null
  const listIcon = showListName && list ? listDisplayIcon(list) : null
  const doneSteps = steps.filter((step) => step.completed).length
  const tone = task.dueDate ? dueDateTone(task.dueDate, today) : 'normal'
  const items: ReactNode[] = []
  if (listName) {
    items.push(
      <span key="list" className="badge">
        <span className="badge-emoji" aria-hidden="true">{listIcon}</span>
        {listName}
      </span>,
    )
  }
  if (hasDue && task.dueDate) {
    items.push(
      <span key="due" className={`badge due-${tone}`}>
        <Calendar size={11} aria-hidden="true" />
        {formatDateKeyLabel(task.dueDate, today)}
      </span>,
    )
  }
  if (hasReminder && task.reminderAt) {
    items.push(
      <span key="reminder" className="badge">
        <Bell size={11} aria-hidden="true" />
        {formatReminder(task.reminderAt, today)}
      </span>,
    )
  }
  if (hasRepeat) {
    items.push(
      <span key="repeat" className="badge" aria-label="重复任务">
        <Repeat2 size={11} aria-hidden="true" />
        {recurrenceLabel(task.recurrence)}
      </span>,
    )
  }
  if (hasSteps) {
    items.push(
      <span key="steps" className="badge">
        {doneSteps === steps.length ? (
          <ListChecks size={11} aria-hidden="true" />
        ) : (
          <ListTodo size={11} aria-hidden="true" />
        )}
        {doneSteps}/{steps.length}
      </span>,
    )
  }
  if (hasAttach) {
    items.push(
      <span key="attach" className="badge">
        <Paperclip size={11} aria-hidden="true" />
        {attachments.length}
      </span>,
    )
  }
  return (
    <div className="task-meta">
      {items.map((item, index) => (
        <span key={index} className="badge-group">
          {index > 0 && <span className="badge-sep" aria-hidden="true">·</span>}
          {item}
        </span>
      ))}
    </div>
  )
}

interface TaskRowProps {
  task: Task
  list?: TodoList
  steps: Step[]
  attachments: Attachment[]
  today: string
  showListName: boolean
  selected: boolean
  canDrag: boolean
  dragging: boolean
  dropTarget: boolean
  onTap: (event: ReactMouseEvent) => void
  onContextMenu: (event: ReactMouseEvent) => void
  onToggleComplete: () => void
  onToggleImportant: () => void
  onUpdateTitle: (title: string) => void
  onDragStart: (event: ReactDragEvent) => void
  onDragOver: (event: ReactDragEvent) => void
  onDrop: (event: ReactDragEvent) => void
  onDragEnd: () => void
}

function TaskRow({
  task,
  list,
  steps,
  attachments,
  today,
  showListName,
  selected,
  canDrag,
  dragging,
  dropTarget,
  onTap,
  onContextMenu,
  onToggleComplete,
  onToggleImportant,
  onUpdateTitle,
  onDragStart,
  onDragOver,
  onDrop,
  onDragEnd,
}: TaskRowProps) {
  const [editing, setEditing] = useState(false)
  const [draft, setDraft] = useState(task.title)
  const editRef = useRef<HTMLInputElement>(null)
  const completed = !!task.completedAt

  useEffect(() => {
    if (editing) {
      editRef.current?.focus()
      editRef.current?.select()
    }
  }, [editing])

  useEffect(() => {
    if (!editing) setDraft(task.title)
  }, [task.title, editing])

  const beginEdit = () => {
    setDraft(task.title)
    setEditing(true)
  }

  const commitEdit = () => {
    setEditing(false)
    const trimmed = draft.trim()
    if (trimmed && trimmed !== task.title) onUpdateTitle(trimmed)
  }

  return (
    <div
      className={`task-row ${completed ? 'completed' : ''} ${selected ? 'selected' : ''} ${dragging ? 'dragging' : ''} ${dropTarget ? 'drop-target' : ''}`}
      role="button"
      tabIndex={0}
      draggable={canDrag && !editing}
      onDragStart={onDragStart}
      onDragOver={onDragOver}
      onDrop={onDrop}
      onDragEnd={onDragEnd}
      onClick={onTap}
      onContextMenu={onContextMenu}
      onKeyDown={(event) => {
        if (event.target !== event.currentTarget) return
        if (event.key === 'Enter' || event.key === ' ') {
          event.preventDefault()
          onTap(event as unknown as ReactMouseEvent)
        }
      }}
      aria-label={`${task.title}${completed ? '，已完成' : ''}`}
      aria-pressed={selected}
    >
      <button
        type="button"
        className="task-check"
        onClick={(event) => {
          event.stopPropagation()
          onToggleComplete()
        }}
        aria-label={completed ? '取消完成' : '完成'}
        title={completed ? '取消完成' : '完成'}
      >
        {completed ? <CircleCheck size={18} /> : <Circle size={18} />}
      </button>
      <div className="task-content">
        {editing ? (
          <input
            ref={editRef}
            className="task-title-input"
            value={draft}
            onClick={(event) => event.stopPropagation()}
            onChange={(event) => setDraft(event.target.value)}
            onBlur={commitEdit}
            onKeyDown={(event) => {
              if (event.key === 'Enter') {
                event.preventDefault()
                commitEdit()
              } else if (event.key === 'Escape') {
                event.preventDefault()
                setDraft(task.title)
                setEditing(false)
              }
              event.stopPropagation()
            }}
            aria-label="标题"
            maxLength={300}
          />
        ) : (
          <div
            className="task-title"
            onDoubleClick={(event) => {
              event.stopPropagation()
              beginEdit()
            }}
          >
            {task.title || '未命名任务'}
          </div>
        )}
        <TaskBadges
          task={task}
          list={list}
          steps={steps}
          attachments={attachments}
          today={today}
          showListName={showListName}
        />
      </div>
      <button
        type="button"
        className={`task-star ${task.important ? 'active' : ''}`}
        onClick={(event) => {
          event.stopPropagation()
          onToggleImportant()
        }}
        aria-label={task.important ? '取消重要' : '标记重要'}
        title={task.important ? '取消重要' : '标记重要'}
        aria-pressed={task.important}
      >
        <Star size={14} fill={task.important ? 'currentColor' : 'none'} />
      </button>
    </div>
  )
}

interface TaskListViewProps {
  tasks: Task[]
  completedTasks: Task[]
  state: AppState
  today: string
  selectedTaskId: string | null
  showListName: boolean
  canAddHere: boolean
  canReorder: boolean
  onSelectTask: TaskAreaProps['onSelectTask']
  onToggleComplete: (taskId: string) => void
  onToggleImportant: (taskId: string) => void
  onUpdateTaskTitle: (taskId: string, title: string) => void
  onContextMenu: (event: ReactMouseEvent, task: Task) => void
  onReorder: (orderedIds: string[]) => void
}

function TaskListView({
  tasks,
  completedTasks,
  state,
  today,
  selectedTaskId,
  showListName,
  canAddHere,
  canReorder,
  onSelectTask,
  onToggleComplete,
  onToggleImportant,
  onUpdateTaskTitle,
  onContextMenu,
  onReorder,
}: TaskListViewProps) {
  const [completedOpen, setCompletedOpen] = useState(true)
  const [draggingId, setDraggingId] = useState<string | null>(null)
  const [dropTargetId, setDropTargetId] = useState<string | null>(null)
  const stepsByTask = useMemo(() => {
    const map = new Map<string, Step[]>()
    for (const step of state.steps) {
      const list = map.get(step.taskId)
      if (list) list.push(step)
      else map.set(step.taskId, [step])
    }
    for (const list of map.values()) {
      list.sort((a, b) => a.position - b.position || a.createdAt.localeCompare(b.createdAt))
    }
    return map
  }, [state.steps])
  const attachmentsByTask = useMemo(() => {
    const map = new Map<string, Attachment[]>()
    for (const attachment of state.attachments) {
      const list = map.get(attachment.taskId)
      if (list) list.push(attachment)
      else map.set(attachment.taskId, [attachment])
    }
    return map
  }, [state.attachments])

  const renderRow = (task: Task, draggable: boolean) => (
    <TaskRow
      key={task.id}
      task={task}
      list={state.lists.find((list) => list.id === task.listId)}
      steps={stepsByTask.get(task.id) ?? []}
      attachments={attachmentsByTask.get(task.id) ?? []}
      today={today}
      showListName={showListName}
      selected={selectedTaskId === task.id}
      canDrag={draggable && canReorder}
      dragging={draggingId === task.id}
      dropTarget={dropTargetId === task.id && draggingId !== task.id}
      onTap={(event) => onSelectTask(task.id, event)}
      onContextMenu={(event) => onContextMenu(event, task)}
      onToggleComplete={() => onToggleComplete(task.id)}
      onToggleImportant={() => onToggleImportant(task.id)}
      onUpdateTitle={(title) => onUpdateTaskTitle(task.id, title)}
      onDragStart={(event) => {
        if (!draggable || !canReorder) {
          event.preventDefault()
          return
        }
        event.dataTransfer.effectAllowed = 'move'
        event.dataTransfer.setData('text/plain', task.id)
        setDraggingId(task.id)
      }}
      onDragOver={(event) => {
        if (!canReorder || !draggingId) return
        event.preventDefault()
        if (draggingId !== task.id) setDropTargetId(task.id)
      }}
      onDrop={(event) => {
        event.preventDefault()
        if (!draggingId || draggingId === task.id) return
        const ids = tasks.map((item) => item.id)
        const from = ids.indexOf(draggingId)
        const to = ids.indexOf(task.id)
        if (from >= 0 && to >= 0) {
          const [moved] = ids.splice(from, 1)
          ids.splice(to, 0, moved)
          onReorder(ids)
        }
        setDraggingId(null)
        setDropTargetId(null)
      }}
      onDragEnd={() => {
        setDraggingId(null)
        setDropTargetId(null)
      }}
    />
  )

  return (
    <>
      {tasks.length > 0 && <div className="task-list">{tasks.map((task) => renderRow(task, true))}</div>}
      {tasks.length === 0 && completedTasks.length === 0 && (
        <EmptyState
          icon={<ListTodo size={32} strokeWidth={1.4} />}
          title="暂无任务"
          subtitle={canAddHere ? '在下方输入内容开始添加' : undefined}
        />
      )}
      {completedTasks.length > 0 && (
        <section className="completed-section">
          <button
            type="button"
            className="completed-head"
            onClick={() => setCompletedOpen((value) => !value)}
            aria-expanded={completedOpen}
          >
            {completedOpen ? (
              <ChevronDown size={10} strokeWidth={2.5} />
            ) : (
              <ChevronRight size={10} strokeWidth={2.5} />
            )}
            <span>已完成 {completedTasks.length}</span>
          </button>
          {completedOpen && (
            <div className="task-list completed-list">
              {completedTasks.map((task) => renderRow(task, false))}
            </div>
          )}
        </section>
      )}
    </>
  )
}

function MyDaySuggestions({
  suggestions,
  today,
  onSelectTask,
  onToggleMyDay,
}: {
  suggestions: Task[]
  today: string
  onSelectTask: TaskAreaProps['onSelectTask']
  onToggleMyDay: (taskId: string) => void
}) {
  const [expanded, setExpanded] = useState(true)
  if (suggestions.length === 0) return null
  return (
    <section className="suggestions-panel" aria-label="建议任务">
      <button
        type="button"
        className="suggestions-head"
        onClick={() => setExpanded((value) => !value)}
        aria-expanded={expanded}
      >
        {expanded ? <ChevronDown size={10} strokeWidth={2.5} /> : <ChevronRight size={10} strokeWidth={2.5} />}
        <span className="suggestions-title">建议任务</span>
        <span className="suggestions-count">{suggestions.length}</span>
      </button>
      {expanded && (
        <div className="suggestions-list">
          {suggestions.map((task) => {
            const dueTone = task.dueDate ? dueDateTone(task.dueDate, today) : 'normal'
            return (
              <div
                key={task.id}
                className="suggestion-row"
                onClick={(event) => onSelectTask(task.id, event)}
                role="button"
                tabIndex={0}
                onKeyDown={(event) => {
                  if (event.key === 'Enter' || event.key === ' ') {
                    event.preventDefault()
                    onSelectTask(task.id)
                  }
                }}
              >
                <button
                  type="button"
                  className="suggestion-add"
                  onClick={(event) => {
                    event.stopPropagation()
                    onToggleMyDay(task.id)
                  }}
                  aria-label="加入我的一天"
                  title="加入我的一天"
                >
                  <Plus size={13} />
                </button>
                <span className="suggestion-title">{task.title}</span>
                {task.dueDate && (
                  <span className={`suggestion-due due-${dueTone}`}>
                    {formatDateKeyLabel(task.dueDate, today)}
                  </span>
                )}
                <span className="spacer" />
                {task.important && (
                  <Star size={11} fill="currentColor" className="suggestion-star" aria-hidden="true" />
                )}
              </div>
            )
          })}
        </div>
      )}
    </section>
  )
}

function BatchToolbar({
  checkedCount,
  lists,
  onComplete,
  onAddToMyDay,
  onMove,
  onDelete,
  onCancel,
}: {
  checkedCount: number
  lists: TodoList[]
  onComplete: () => void
  onAddToMyDay: () => void
  onMove: (listId: string) => void
  onDelete: () => void
  onCancel: () => void
}) {
  const [moveMenu, setMoveMenu] = useState<{ x: number; y: number } | null>(null)
  if (checkedCount <= 1) return null
  return (
    <div className="batch-toolbar" role="toolbar" aria-label="批量操作">
      <span className="batch-count">已选 {checkedCount} 项</span>
      <span className="spacer" />
      <button type="button" className="batch-btn" onClick={onComplete}>
        完成
      </button>
      <button type="button" className="batch-btn" onClick={onAddToMyDay}>
        我的一天
      </button>
      <button
        type="button"
        className="batch-btn"
        onClick={(event) => {
          const rect = event.currentTarget.getBoundingClientRect()
          setMoveMenu({ x: rect.left, y: rect.bottom + 4 })
        }}
      >
        移动
      </button>
      <button type="button" className="batch-btn danger" onClick={onDelete}>
        删除
      </button>
      <button type="button" className="batch-btn" onClick={onCancel}>
        取消选择
      </button>
      {moveMenu && (
        <ContextMenu
          x={moveMenu.x}
          y={moveMenu.y}
          items={lists.map((list) => ({
            label: list.name,
            action: () => onMove(list.id),
          }))}
          onClose={() => setMoveMenu(null)}
        />
      )}
    </div>
  )
}

export default function TaskArea({
  state,
  selection,
  today,
  tagFilter,
  view,
  selectedTaskId,
  checkedIds,
  focusAddTick,
  undo,
  onOpenSidebar,
  onSelectTask,
  onToggleComplete,
  onToggleImportant,
  onToggleMyDay,
  onUpdateTaskTitle,
  onMoveTask,
  onDeleteTask,
  onReorderTasks,
  onReorderMyDay,
  onAddTasks,
  onUpdateList,
  onUpdateMyDayColor,
  onTagFilter,
  onBatchComplete,
  onBatchAddToMyDay,
  onBatchMove,
  onBatchDelete,
  onClearChecked,
  onBlankClick,
}: TaskAreaProps) {
  const [draft, setDraft] = useState('')
  const [headerMenu, setHeaderMenu] = useState<{
    x: number
    y: number
    items: MenuEntry[]
  } | null>(null)
  const [sortMenu, setSortMenu] = useState<{
    x: number
    y: number
    items: MenuEntry[]
  } | null>(null)
  const [taskMenu, setTaskMenu] = useState<{
    x: number
    y: number
    items: MenuEntry[]
  } | null>(null)
  const [hideMyDayCompleted, setHideMyDayCompleted] = useState(false)
  const [renameTask, setRenameTask] = useState<Task | null>(null)
  const addInputRef = useRef<HTMLInputElement>(null)

  const parsed = parseSelection(selection)
  const currentList =
    parsed.kind === 'list' ? state.lists.find((list) => list.id === parsed.listId) : undefined
  const themed =
    !view.searched &&
    (parsed.kind === 'list' || (parsed.kind === 'smart' && parsed.view === 'myDay'))
  const isSearch = view.searched
  const isPlanned = !isSearch && parsed.kind === 'smart' && parsed.view === 'planned'
  const isCompleted = !isSearch && parsed.kind === 'smart' && parsed.view === 'completed'
  const isMyDay = !isSearch && parsed.kind === 'smart' && parsed.view === 'myDay'
  const showsAddField = !isSearch && !isPlanned && !isCompleted
  const canReorder =
    !isSearch &&
    ((parsed.kind === 'list' && currentList?.sortOrder === 'position') ||
      (parsed.kind === 'smart' && parsed.view === 'myDay'))

  const title = isSearch
    ? '搜索'
    : parsed.kind === 'list'
      ? (currentList?.name ?? '列表')
      : (SMART_TITLES[parsed.view] ?? SMART_VIEWS[0].label)

  const tags = useMemo(() => allTags(state), [state])
  const themedColor: ThemeColor | null = !themed
    ? null
    : parsed.kind === 'list'
      ? (currentList?.color ?? 'blue')
      : state.myDayColor
  const headerDate = useMemo(() => {
    const date = parseDateKey(today)
    const weekdays = ['日', '一', '二', '三', '四', '五', '六']
    return `${date.getMonth() + 1}月${date.getDate()}日 周${weekdays[date.getDay()]}`
  }, [today])

  useEffect(() => {
    if (focusAddTick > 0 && showsAddField) addInputRef.current?.focus()
  }, [focusAddTick, showsAddField])

  useEffect(() => {
    if (!showsAddField) setDraft('')
  }, [showsAddField])

  const openListHeaderMenu = (event: ReactMouseEvent) => {
    if (!currentList) return
    event.preventDefault()
    event.stopPropagation()
    const rect = event.currentTarget.getBoundingClientRect()
    const items: MenuEntry[] = [
      {
        label: '排序方式',
        submenu: LIST_SORT_OPTIONS.map((option) => ({
          label: option.label,
          checked: currentList.sortOrder === option.value,
          action: () => onUpdateList(currentList.id, { sortOrder: option.value }),
        })),
      },
      {
        label: '排序方向',
        submenu: [
          {
            label: '升序',
            checked: currentList.sortDirection === 'asc',
            action: () => onUpdateList(currentList.id, { sortDirection: 'asc' }),
          },
          {
            label: '降序',
            checked: currentList.sortDirection === 'desc',
            action: () => onUpdateList(currentList.id, { sortDirection: 'desc' }),
          },
        ],
      },
      { type: 'divider' },
      {
        label: currentList.showCompleted ? '隐藏已完成' : '显示已完成',
        action: () =>
          onUpdateList(currentList.id, { showCompleted: !currentList.showCompleted }),
      },
    ]
    setHeaderMenu({ x: rect.right - 196, y: rect.bottom + 4, items })
  }

  const themeMenuItems = (): MenuEntry[] =>
    THEME_ORDER.map((color) => ({
      label: THEMES[color].label,
      checked: state.myDayColor === color,
      action: () => onUpdateMyDayColor(color),
    }))

  const openMyDayThemeMenu = (event: ReactMouseEvent) => {
    event.preventDefault()
    event.stopPropagation()
    const rect = event.currentTarget.getBoundingClientRect()
    setHeaderMenu({ x: rect.right - 196, y: rect.bottom + 4, items: themeMenuItems() })
  }

  const openMyDayHeaderMenu = (event: ReactMouseEvent) => {
    if (!currentList) {
      event.preventDefault()
      event.stopPropagation()
      const rect = event.currentTarget.getBoundingClientRect()
      setHeaderMenu({
        x: rect.right - 196,
        y: rect.bottom + 4,
        items: [
          { label: '更改主题…', submenu: themeMenuItems() },
          {
            label: hideMyDayCompleted ? '显示已完成任务' : '隐藏已完成任务',
            action: () => setHideMyDayCompleted((value) => !value),
          },
          { label: '打印此列表', action: () => window.print() },
        ],
      })
      return
    }
    openListHeaderMenu(event)
  }

  const openSortMenu = (event: ReactMouseEvent) => {
    if (!currentList) return
    event.preventDefault()
    event.stopPropagation()
    const rect = event.currentTarget.getBoundingClientRect()
    setSortMenu({
      x: rect.left,
      y: rect.bottom + 4,
      items: [
        ...LIST_SORT_OPTIONS.map((option) => ({
          label: option.label,
          checked: currentList.sortOrder === option.value,
          action: () => onUpdateList(currentList.id, { sortOrder: option.value }),
        })),
        { type: 'divider' as const },
        {
          label: '升序',
          action: () => onUpdateList(currentList.id, { sortDirection: 'asc' }),
        },
        {
          label: '降序',
          action: () => onUpdateList(currentList.id, { sortDirection: 'desc' }),
        },
      ],
    })
  }

  const openTaskMenu = (event: ReactMouseEvent, task: Task) => {
    event.preventDefault()
    event.stopPropagation()
    const items: MenuEntry[] = [
      {
        label: task.completedAt ? '取消完成' : '完成',
        action: () => onToggleComplete(task.id),
      },
      {
        label: task.myDayDate === today ? '移出我的一天' : '加入我的一天',
        action: () => onToggleMyDay(task.id),
      },
      {
        label: task.important ? '取消重要' : '标记重要',
        action: () => onToggleImportant(task.id),
      },
      {
        label: '重命名',
        action: () => setRenameTask(task),
      },
      {
        label: '移动到',
        submenu: state.lists.map((list) => ({
          label: list.name,
          checked: list.id === task.listId,
          disabled: list.id === task.listId,
          action: () => onMoveTask(task.id, list.id),
        })),
      },
      { type: 'divider' },
      { label: '删除', danger: true, action: () => onDeleteTask(task.id) },
    ]
    setTaskMenu({ x: event.clientX, y: event.clientY, items })
  }

  const submitDraft = () => {
    const titleText = draft.trim()
    if (!titleText) return
    onAddTasks([titleText])
    setDraft('')
    addInputRef.current?.focus()
  }

  const handleReorder = (ids: string[]) => {
    if (isMyDay) {
      onReorderMyDay(ids)
      return
    }
    if (!currentList) return
    onReorderTasks(ids, currentList.sortDirection)
  }

  const listViewProps = {
    state,
    today,
    selectedTaskId,
    canAddHere: showsAddField,
    onSelectTask,
    onToggleComplete,
    onToggleImportant,
    onUpdateTaskTitle,
    onContextMenu: openTaskMenu,
  }

  const handleColumnClick = (event: ReactMouseEvent<HTMLDivElement>) => {
    const target = event.target
    if (!(target instanceof Element)) return
    if (
      target.closest(
        'button, input, textarea, select, a, [role="button"], .task-list, .grouped-section, .suggestions-panel, .batch-toolbar, .search-tags, .task-header, .popover-panel, .context-menu, .undo-toast',
      )
    ) {
      return
    }
    onBlankClick()
  }

  return (
    <div
      className={`task-column ${themed ? 'themed' : ''} ${isSearch ? 'searching' : ''}`}
      onClick={handleColumnClick}
    >
      {themed && <ListBackground color={themedColor ?? 'blue'} />}
      <div className="task-inner">
        <header className="task-header">
          <div className="task-header-row">
            <button
              type="button"
              className="icon-btn mobile-only"
              onClick={onOpenSidebar}
              aria-label="打开侧边栏"
            >
              <Menu size={20} />
            </button>
            {parsed.kind === 'list' && currentList && (
              <span className="task-header-icon" aria-hidden="true">
                {listDisplayIcon(currentList)}
              </span>
            )}
            <div className="task-title-block">
              <h1>{title}</h1>
              {isMyDay && <div className="task-header-date">{headerDate}</div>}
            </div>
            <span className="spacer" />
            {isMyDay && (
              <button
                type="button"
                className="header-menu-btn"
                onClick={openMyDayThemeMenu}
                aria-label="更改主题"
                title="更改主题"
              >
                <Sun size={15} />
              </button>
            )}
            {(currentList || isMyDay) && (
              <button
                type="button"
                className="header-menu-btn"
                onClick={isMyDay ? openMyDayHeaderMenu : openListHeaderMenu}
                aria-label="列表选项"
                title="列表选项"
              >
                <Ellipsis size={15} />
              </button>
            )}
          </div>
          {currentList && currentList.sortOrder !== 'position' && (
            <div className="sort-chip-row">
              <button type="button" className="sort-chip" onClick={openSortMenu}>
                按{listSortLabel(currentList.sortOrder)}排列
                <ChevronDown size={8} strokeWidth={2.5} />
              </button>
              <button
                type="button"
                className="sort-reset"
                onClick={() =>
                  onUpdateList(currentList.id, { sortOrder: 'position', sortDirection: 'asc' })
                }
                aria-label="恢复自定义顺序"
                title="恢复自定义顺序"
              >
                <X size={8} strokeWidth={2.5} />
              </button>
            </div>
          )}
        </header>

        {isMyDay && view.suggestions.length > 0 && (
          <MyDaySuggestions
            suggestions={view.suggestions}
            today={today}
            onSelectTask={onSelectTask}
            onToggleMyDay={onToggleMyDay}
          />
        )}

        <div className="task-scroll">
          {isSearch ? (
            <div className="search-view">
              {tags.length > 0 && (
                <div className="search-tags" aria-label="标签过滤">
                  {tags.map((tag) => (
                    <button
                      key={tag}
                      type="button"
                      className={`tag-chip ${tagFilter === tag ? 'active' : ''}`}
                      onClick={() => onTagFilter(tagFilter === tag ? null : tag)}
                    >
                      #{tag}
                    </button>
                  ))}
                </div>
              )}
              {view.searchResults.length === 0 ? (
                <EmptyState
                  icon={<Search size={32} strokeWidth={1.4} />}
                  title="没有匹配的任务"
                  subtitle="试试其他关键词或标签"
                />
              ) : (
                groupCompletedByList(state, view.searchResults).map((group) => (
                  <section key={group.list.id} className="grouped-section">
                    <div className="grouped-head">
                      <span className="grouped-icon" aria-hidden="true">
                        {listDisplayIcon(group.list)}
                      </span>
                      <span>{group.list.name}</span>
                      <span className="spacer" />
                      <span className="grouped-count">{group.tasks.length}</span>
                    </div>
                    <div className="task-list">
                      {group.tasks.map((task) => (
                        <TaskRow
                          key={task.id}
                          task={task}
                          list={state.lists.find((item) => item.id === task.listId)}
                          steps={state.steps.filter((step) => step.taskId === task.id)}
                          attachments={state.attachments.filter(
                            (attachment) => attachment.taskId === task.id,
                          )}
                          today={today}
                          showListName={false}
                          selected={selectedTaskId === task.id}
                          canDrag={false}
                          dragging={false}
                          dropTarget={false}
                          onTap={(event) => onSelectTask(task.id, event)}
                          onContextMenu={(event) => openTaskMenu(event, task)}
                          onToggleComplete={() => onToggleComplete(task.id)}
                          onToggleImportant={() => onToggleImportant(task.id)}
                          onUpdateTitle={(titleText) => onUpdateTaskTitle(task.id, titleText)}
                          onDragStart={() => undefined}
                          onDragOver={() => undefined}
                          onDrop={() => undefined}
                          onDragEnd={() => undefined}
                        />
                      ))}
                    </div>
                  </section>
                ))
              )}
            </div>
          ) : isPlanned ? (
            view.plannedGroups.length === 0 ? (
              <EmptyState
                icon={<CalendarDays size={32} strokeWidth={1.4} />}
                title="没有已计划的任务"
                subtitle="为任务设置截止日期或提醒后会显示在这里"
              />
            ) : (
              <div className="planned-view">
                {view.plannedGroups.map((group) => (
                  <section key={group.title} className="grouped-section">
                    <div className="grouped-head planned-head">
                      <span>{group.title}</span>
                      <span className="spacer" />
                      <span className="grouped-count">{group.tasks.length}</span>
                    </div>
                    <div className="task-list">
                      {group.tasks.map((task) => (
                        <TaskRow
                          key={task.id}
                          task={task}
                          list={state.lists.find((item) => item.id === task.listId)}
                          steps={state.steps.filter((step) => step.taskId === task.id)}
                          attachments={state.attachments.filter(
                            (attachment) => attachment.taskId === task.id,
                          )}
                          today={today}
                          showListName
                          selected={selectedTaskId === task.id}
                          canDrag={false}
                          dragging={false}
                          dropTarget={false}
                          onTap={(event) => onSelectTask(task.id, event)}
                          onContextMenu={(event) => openTaskMenu(event, task)}
                          onToggleComplete={() => onToggleComplete(task.id)}
                          onToggleImportant={() => onToggleImportant(task.id)}
                          onUpdateTitle={(titleText) => onUpdateTaskTitle(task.id, titleText)}
                          onDragStart={() => undefined}
                          onDragOver={() => undefined}
                          onDrop={() => undefined}
                          onDragEnd={() => undefined}
                        />
                      ))}
                    </div>
                  </section>
                ))}
              </div>
            )
          ) : isCompleted ? (
            view.completed.length === 0 ? (
              <EmptyState
                icon={<CircleCheck size={32} strokeWidth={1.4} />}
                title="暂无已完成任务"
              />
            ) : (
              <div className="completed-view">
                {groupCompletedByList(state, view.completed).map((group) => (
                  <section key={group.list.id} className="grouped-section">
                    <div className="grouped-head">
                      <span className="grouped-icon" aria-hidden="true">
                        {listDisplayIcon(group.list)}
                      </span>
                      <span>{group.list.name}</span>
                      <span className="spacer" />
                      <span className="grouped-count">{group.tasks.length}</span>
                    </div>
                    <div className="task-list">
                      {group.tasks.map((task) => (
                        <TaskRow
                          key={task.id}
                          task={task}
                          list={group.list}
                          steps={state.steps.filter((step) => step.taskId === task.id)}
                          attachments={state.attachments.filter(
                            (attachment) => attachment.taskId === task.id,
                          )}
                          today={today}
                          showListName={false}
                          selected={selectedTaskId === task.id}
                          canDrag={false}
                          dragging={false}
                          dropTarget={false}
                          onTap={(event) => onSelectTask(task.id, event)}
                          onContextMenu={(event) => openTaskMenu(event, task)}
                          onToggleComplete={() => onToggleComplete(task.id)}
                          onToggleImportant={() => onToggleImportant(task.id)}
                          onUpdateTitle={(titleText) => onUpdateTaskTitle(task.id, titleText)}
                          onDragStart={() => undefined}
                          onDragOver={() => undefined}
                          onDrop={() => undefined}
                          onDragEnd={() => undefined}
                        />
                      ))}
                    </div>
                  </section>
                ))}
              </div>
            )
          ) : (
            <TaskListView
              key={`${selection}-${hideMyDayCompleted}`}
              tasks={view.tasks}
              completedTasks={isMyDay && hideMyDayCompleted ? [] : view.completed}
              showListName={parsed.kind !== 'list'}
              canReorder={canReorder}
              onReorder={handleReorder}
              {...listViewProps}
            />
          )}
        </div>

        <BatchToolbar
          checkedCount={checkedIds.size}
          lists={state.lists}
          onComplete={onBatchComplete}
          onAddToMyDay={onBatchAddToMyDay}
          onMove={onBatchMove}
          onDelete={onBatchDelete}
          onCancel={onClearChecked}
        />

        {showsAddField && (
          <form
            className="add-field"
            onSubmit={(event) => {
              event.preventDefault()
              submitDraft()
            }}
          >
            <Plus size={13} className="add-field-plus" aria-hidden="true" />
            <input
              ref={addInputRef}
              className="add-field-input"
              value={draft}
              onChange={(event) => setDraft(event.target.value)}
              placeholder="添加任务"
              aria-label="添加任务"
              autoComplete="off"
              onPaste={(event) => {
                const text = event.clipboardData.getData('text/plain')
                if (text.includes('\n')) {
                  event.preventDefault()
                  const lines = text
                    .split(/\r?\n/)
                    .map((line) => line.trim())
                    .filter(Boolean)
                  if (lines.length > 0) {
                    onAddTasks(lines)
                    setDraft('')
                    addInputRef.current?.focus()
                  }
                }
              }}
            />
            {draft.trim() && (
              <button type="submit" className="add-field-submit">
                添加
              </button>
            )}
          </form>
        )}
      </div>

      {undo && (
        <div className="undo-bar" role="status" aria-live="polite">
          <Trash2 size={13} className="undo-icon" aria-hidden="true" />
          <span className="undo-label">{undo.label}</span>
          <span className="spacer" />
          <button type="button" className="undo-btn" onClick={undo.onUndo}>
            撤销
          </button>
        </div>
      )}

      {headerMenu && (
        <ContextMenu
          x={headerMenu.x}
          y={headerMenu.y}
          items={headerMenu.items}
          onClose={() => setHeaderMenu(null)}
        />
      )}
      {sortMenu && (
        <ContextMenu
          x={sortMenu.x}
          y={sortMenu.y}
          items={sortMenu.items}
          onClose={() => setSortMenu(null)}
        />
      )}
      {taskMenu && (
        <ContextMenu
          x={taskMenu.x}
          y={taskMenu.y}
          items={taskMenu.items}
          onClose={() => setTaskMenu(null)}
        />
      )}
      {renameTask && (
        <PromptDialog
          title="重命名任务"
          initialValue={renameTask.title}
          placeholder="任务标题"
          confirmLabel="保存"
          validate={(value) => value.trim().length > 0}
          onSubmit={(value) => {
            onUpdateTaskTitle(renameTask.id, value.trim().slice(0, 300))
            setRenameTask(null)
          }}
          onClose={() => setRenameTask(null)}
        />
      )}
    </div>
  )
}
