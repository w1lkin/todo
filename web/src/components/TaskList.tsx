import {
  useEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
  type ReactNode,
} from 'react'
import {
  Bell,
  Calendar,
  CalendarDays,
  Check,
  CheckCheck,
  ChevronDown,
  ChevronRight,
  CircleCheck,
  Layers,
  ListTodo,
  Pencil,
  Plus,
  Repeat2,
  Search,
  Sparkles,
  Star,
  StickyNote,
  Sun,
} from 'lucide-react'
import {
  dueDateTone,
  formatCompleted,
  formatDateKeyLabel,
  formatReminder,
  listDisplayIcon,
  parseSelection,
  recurrenceLabel,
  type VisibleTasks,
} from '../logic'
import { THEMES, type AppState, type Step, type Task, type ThemeInfo, type TodoList } from '../types'

interface TaskListProps {
  state: AppState
  selection: string
  today: string
  query: string
  tasks: VisibleTasks
  suggestions: Task[]
  onClearSearch: () => void
  onOpenTask: (task: Task) => void
  onToggleComplete: (taskId: string) => void
  onToggleImportant: (taskId: string) => void
  onToggleMyDay: (taskId: string) => void
  onAddTask: (title: string) => void
  onEditList: (list: TodoList) => void
}

interface RowProps {
  task: Task
  list?: TodoList
  steps: Step[]
  today: string
  showListBadge: boolean
  onOpen: () => void
  onToggleComplete: () => void
  onToggleImportant: () => void
}

function TaskBadges({
  task,
  list,
  today,
  showListBadge,
  steps,
}: {
  task: Task
  list?: TodoList
  today: string
  showListBadge: boolean
  steps: Step[]
}) {
  const doneSteps = steps.filter((step) => step.completed).length
  const hasDue = !!task.dueDate && !task.completedAt
  const hasReminder = !!task.reminderAt && !task.completedAt
  const hasRecurrence = task.recurrence.type !== 'none'
  const hasSteps = steps.length > 0
  const hasNotes = task.notes.trim().length > 0
  const hasList = showListBadge && !!list
  const hasCompleted = !!task.completedAt
  if (!hasDue && !hasReminder && !hasRecurrence && !hasSteps && !hasNotes && !hasList && !hasCompleted) {
    return null
  }
  const tone = hasDue && task.dueDate ? dueDateTone(task.dueDate, today) : 'normal'
  return (
    <div className="task-meta">
      {hasDue && task.dueDate && (
        <span className={`badge ${tone === 'overdue' ? 'overdue' : tone === 'today' ? 'today' : ''}`}>
          <Calendar size={12} />
          {tone === 'overdue' ? '已过期 ' : ''}
          {formatDateKeyLabel(task.dueDate, today)}
        </span>
      )}
      {hasReminder && task.reminderAt && (
        <span className="badge">
          <Bell size={12} />
          {formatReminder(task.reminderAt, today)}
        </span>
      )}
      {hasRecurrence && (
        <span className="badge" title="重复任务">
          <Repeat2 size={12} />
          {recurrenceLabel(task.recurrence)}
        </span>
      )}
      {hasSteps && (
        <span className="badge">
          <ListTodo size={12} />
          {doneSteps}/{steps.length}
        </span>
      )}
      {hasNotes && (
        <span className="badge icon-only" title="有备注" aria-label="有备注">
          <StickyNote size={12} />
        </span>
      )}
      {hasList && list && (
        <span className="badge list-badge">
          <span aria-hidden="true">{listDisplayIcon(list)}</span>
          {list.name}
        </span>
      )}
      {hasCompleted && task.completedAt && (
        <span className="badge done">
          <CheckCheck size={12} />
          {formatCompleted(task.completedAt, today)}
        </span>
      )}
    </div>
  )
}

function TaskRow({
  task,
  list,
  steps,
  today,
  showListBadge,
  onOpen,
  onToggleComplete,
  onToggleImportant,
}: RowProps) {
  const completed = !!task.completedAt
  const handleKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.target !== event.currentTarget) return
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault()
      onOpen()
    }
  }
  return (
    <div
      className={`task-card ${completed ? 'completed' : ''}`}
      role="button"
      tabIndex={0}
      onClick={onOpen}
      onKeyDown={handleKeyDown}
      aria-label={`${task.title}${completed ? '，已完成' : ''}`}
    >
      <button
        type="button"
        className={`check-btn ${completed ? 'checked' : ''}`}
        onClick={(event) => {
          event.stopPropagation()
          onToggleComplete()
        }}
        aria-label={completed ? '标记为未完成' : '标记为已完成'}
        title={completed ? '标记为未完成' : '标记为已完成'}
      >
        {completed && <Check size={13} strokeWidth={3} />}
      </button>
      <div className="task-content">
        <div className="task-title">{task.title}</div>
        <TaskBadges
          task={task}
          list={list}
          today={today}
          showListBadge={showListBadge}
          steps={steps}
        />
      </div>
      <button
        type="button"
        className={`star-btn ${task.important ? 'active' : ''}`}
        onClick={(event) => {
          event.stopPropagation()
          onToggleImportant()
        }}
        aria-label={task.important ? '取消重要' : '标记为重要'}
        aria-pressed={task.important}
        title={task.important ? '取消重要' : '标记为重要'}
      >
        <Star size={19} fill={task.important ? 'currentColor' : 'none'} />
      </button>
    </div>
  )
}

function resolveHero(
  state: AppState,
  selection: string,
  today: string,
  query: string,
  tasks: VisibleTasks,
  list?: TodoList,
): { title: string; subtitle: string; eyebrow: string; theme: ThemeInfo; icon: ReactNode } {
  if (query.trim()) {
    const total = tasks.active.length + tasks.completed.length
    return {
      title: '搜索结果',
      subtitle: `“${query.trim()}” · 共 ${total} 项`,
      eyebrow: '搜索',
      theme: THEMES.gray,
      icon: <Search size={30} strokeWidth={1.8} />,
    }
  }
  const parsed = parseSelection(selection)
  if (parsed.kind === 'list') {
    const theme = THEMES[list?.color ?? 'blue']
    const parts = [`${tasks.active.length} 项待办`]
    if (tasks.completed.length > 0) parts.push(`${tasks.completed.length} 项已完成`)
    return {
      title: list?.name ?? '列表',
      subtitle: parts.join(' · '),
      eyebrow: '我的列表',
      theme,
      icon: <span className="hero-emoji">{list ? listDisplayIcon(list) : '📋'}</span>,
    }
  }
  const date = new Date(`${today}T00:00:00`)
  const weekday = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'][
    date.getDay()
  ]
  switch (parsed.view) {
    case 'myDay':
      return {
        title: '我的一天',
        subtitle: `${date.getMonth() + 1}月${date.getDate()}日 ${weekday} · ${tasks.active.length} 项待办`,
        eyebrow: '智能视图',
        theme: THEMES.orange,
        icon: <Sun size={30} strokeWidth={1.8} />,
      }
    case 'important':
      return {
        title: '重要',
        subtitle: `${tasks.active.length} 项重要任务`,
        eyebrow: '智能视图',
        theme: THEMES.purple,
        icon: <Star size={30} strokeWidth={1.8} />,
      }
    case 'planned':
      return {
        title: '已计划',
        subtitle: `${tasks.active.length} 项有截止日期`,
        eyebrow: '智能视图',
        theme: THEMES.blue,
        icon: <CalendarDays size={30} strokeWidth={1.8} />,
      }
    case 'all':
      return {
        title: '全部',
        subtitle: `${tasks.active.length} 项待办`,
        eyebrow: '智能视图',
        theme: THEMES.teal,
        icon: <Layers size={30} strokeWidth={1.8} />,
      }
    case 'completed':
      return {
        title: '已完成',
        subtitle: `${tasks.completed.length} 项已完成任务`,
        eyebrow: '智能视图',
        theme: THEMES.green,
        icon: <CircleCheck size={30} strokeWidth={1.8} />,
      }
  }
}

function emptyCopy(
  selection: string,
  isSearch: boolean,
  state: AppState,
): { title: string; description: string; icon: ReactNode } {
  if (isSearch) {
    return {
      title: '没有找到相关任务',
      description: '试试其他关键词，或清空搜索条件',
      icon: <Search size={28} />,
    }
  }
  const parsed = parseSelection(selection)
  if (parsed.kind === 'list') {
    return {
      title: '这个列表还没有任务',
      description: '在上方输入内容，开始添加第一条任务',
      icon: <span className="empty-emoji">{listDisplayIcon(state.lists.find((l) => l.id === parsed.listId) ?? { icon: '📋' })}</span>,
    }
  }
  switch (parsed.view) {
    case 'myDay':
      return {
        title: '今天还没有安排任务',
        description: '在上方添加任务，或从建议任务中加入我的一天',
        icon: <Sun size={28} />,
      }
    case 'important':
      return {
        title: '还没有重要任务',
        description: '点击任务右侧的星标，将重要事项集中在这里',
        icon: <Star size={28} />,
      }
    case 'planned':
      return {
        title: '还没有计划中的任务',
        description: '给任务设置截止日期后，会自动显示在这里',
        icon: <CalendarDays size={28} />,
      }
    case 'all':
      return {
        title: '全部任务都完成了',
        description: '点击右上角「添加任务」开始新的待办',
        icon: <Layers size={28} />,
      }
    case 'completed':
      return {
        title: '还没有已完成的任务',
        description: '完成任务后，它们会归档在这里',
        icon: <CircleCheck size={28} />,
      }
  }
}

export default function TaskList({
  state,
  selection,
  today,
  query,
  tasks,
  suggestions,
  onClearSearch,
  onOpenTask,
  onToggleComplete,
  onToggleImportant,
  onToggleMyDay,
  onAddTask,
  onEditList,
}: TaskListProps) {
  const [draft, setDraft] = useState('')
  const [completedOpen, setCompletedOpen] = useState(true)
  const inputRef = useRef<HTMLInputElement>(null)
  const parsed = parseSelection(selection)
  const currentList =
    parsed.kind === 'list' ? state.lists.find((list) => list.id === parsed.listId) : undefined
  const defaultList = state.lists[0]
  const hero = resolveHero(state, selection, today, query, tasks, currentList)
  const showListBadge = parsed.kind === 'smart' || tasks.isSearch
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

  useEffect(() => {
    setDraft('')
  }, [selection])

  const isMyDay = parsed.kind === 'smart' && parsed.view === 'myDay' && !tasks.isSearch
  const isCompletedView = parsed.kind === 'smart' && parsed.view === 'completed' && !tasks.isSearch
  const isSearch = tasks.isSearch
  const composerTargetName = currentList?.name ?? defaultList?.name ?? '任务'
  const composerPlaceholder = isSearch
    ? ''
    : isMyDay
      ? '添加任务到我的一天…'
      : currentList
        ? `添加到「${currentList.name}」…`
        : `添加到「${composerTargetName}」…`

  const submitTask = () => {
    const title = draft.trim()
    if (!title) return
    onAddTask(title)
    setDraft('')
    inputRef.current?.focus()
  }

  const empty = emptyCopy(selection, isSearch, state)
  const totalItems = tasks.active.length + tasks.completed.length

  return (
    <div
      className="view"
      style={
        {
          '--view-base': hero.theme.accent,
          '--view-strong': hero.theme.accentStrong,
          '--view-soft': hero.theme.soft,
        } as CSSProperties
      }
    >
      <section className="hero" style={{ background: hero.theme.gradient }}>
        <div className="hero-orb hero-orb-one" aria-hidden="true" />
        <div className="hero-orb hero-orb-two" aria-hidden="true" />
        <div className="hero-icon">{hero.icon}</div>
        <div className="hero-copy">
          <div className="hero-eyebrow">{hero.eyebrow}</div>
          <h1>{hero.title}</h1>
          <p>{hero.subtitle}</p>
        </div>
        {currentList && (
          <button
            type="button"
            className="hero-action"
            onClick={() => onEditList(currentList)}
            title="编辑列表名称、图标与颜色"
          >
            <Pencil size={15} />
            编辑列表
          </button>
        )}
      </section>

      {!isSearch && (
        <form
          className="composer"
          onSubmit={(event) => {
            event.preventDefault()
            submitTask()
          }}
        >
          <Plus size={20} className="composer-plus" aria-hidden="true" />
          <input
            ref={inputRef}
            className="composer-input"
            data-composer-input
            value={draft}
            onChange={(event) => setDraft(event.target.value)}
            placeholder={composerPlaceholder}
            aria-label="添加任务"
            autoComplete="off"
            maxLength={300}
          />
          <button type="submit" className="primary-btn composer-submit" disabled={!draft.trim()}>
            添加
          </button>
        </form>
      )}

      {isMyDay && suggestions.length > 0 && (
        <section className="suggestion-panel" aria-label="建议任务">
          <div className="section-head">
            <div className="section-title">
              <Sparkles size={17} />
              <h2>建议任务</h2>
            </div>
            <span className="section-caption">根据截止日期和重要标记推荐</span>
          </div>
          <div className="suggestion-list">
            {suggestions.map((task) => {
              const list = state.lists.find((item) => item.id === task.listId)
              return (
                <div key={task.id} className="suggestion-row">
                  <button
                    type="button"
                    className="suggestion-open"
                    onClick={() => onOpenTask(task)}
                  >
                    <span className="suggestion-title">{task.title}</span>
                    <TaskBadges
                      task={task}
                      list={list}
                      today={today}
                      showListBadge={true}
                      steps={stepsByTask.get(task.id) ?? []}
                    />
                  </button>
                  <button
                    type="button"
                    className="ghost-btn suggestion-add"
                    onClick={() => onToggleMyDay(task.id)}
                  >
                    <Plus size={14} />
                    加入
                  </button>
                </div>
              )
            })}
          </div>
        </section>
      )}

      {tasks.active.length > 0 && (
        <section className="task-section">
          <div className="section-head">
            <div className="section-title">
              <h2>待办</h2>
              <span className="section-count">{tasks.active.length}</span>
            </div>
          </div>
          <div className="task-list">
            {tasks.active.map((task) => (
              <TaskRow
                key={task.id}
                task={task}
                list={state.lists.find((list) => list.id === task.listId)}
                steps={stepsByTask.get(task.id) ?? []}
                today={today}
                showListBadge={showListBadge}
                onOpen={() => onOpenTask(task)}
                onToggleComplete={() => onToggleComplete(task.id)}
                onToggleImportant={() => onToggleImportant(task.id)}
              />
            ))}
          </div>
        </section>
      )}

      {tasks.active.length === 0 && tasks.completed.length > 0 && !isCompletedView && !isSearch && (
        <div className="caught-up">
          <CircleCheck size={18} />
          <span>当前没有未完成任务，做得不错</span>
        </div>
      )}

      {tasks.completed.length > 0 && (
        <section className="task-section completed-section">
          <button
            type="button"
            className="section-head section-toggle"
            onClick={() => setCompletedOpen((value) => !value)}
            aria-expanded={completedOpen}
          >
            <div className="section-title">
              {completedOpen ? <ChevronDown size={17} /> : <ChevronRight size={17} />}
              <h2>已完成</h2>
              <span className="section-count">{tasks.completed.length}</span>
            </div>
            <span className="section-caption">{completedOpen ? '收起' : '展开'}</span>
          </button>
          {completedOpen && (
            <div className="task-list">
              {tasks.completed.map((task) => (
                <TaskRow
                  key={task.id}
                  task={task}
                  list={state.lists.find((list) => list.id === task.listId)}
                  steps={stepsByTask.get(task.id) ?? []}
                  today={today}
                  showListBadge={showListBadge}
                  onOpen={() => onOpenTask(task)}
                  onToggleComplete={() => onToggleComplete(task.id)}
                  onToggleImportant={() => onToggleImportant(task.id)}
                />
              ))}
            </div>
          )}
        </section>
      )}

      {totalItems === 0 && (
        <div className="empty-state">
          <div className="empty-icon">{empty.icon}</div>
          <h2>{empty.title}</h2>
          <p>{empty.description}</p>
          {isSearch && (
            <button type="button" className="secondary-btn" onClick={onClearSearch}>
              清空搜索
            </button>
          )}
        </div>
      )}
    </div>
  )
}
