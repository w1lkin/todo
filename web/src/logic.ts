import {
  DEFAULT_ICON,
  type AppState,
  type Recurrence,
  type RecurrenceType,
  type SmartView,
  type Task,
  type TodoList,
} from './types'

export function pad2(value: number): string {
  return String(value).padStart(2, '0')
}

export function dateKey(date: Date = new Date()): string {
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`
}

export function parseDateKey(key: string): Date {
  const [year, month, day] = key.split('-').map(Number)
  return new Date(year, (month || 1) - 1, day || 1)
}

export function addDaysKey(key: string, days: number): string {
  const date = parseDateKey(key)
  date.setDate(date.getDate() + days)
  return dateKey(date)
}

export function addMonthsKey(key: string, months: number): string {
  const [year, month, day] = key.split('-').map(Number)
  const target = new Date(year, month - 1 + months, 1)
  const lastDay = new Date(target.getFullYear(), target.getMonth() + 1, 0).getDate()
  target.setDate(Math.min(day, lastDay))
  return dateKey(target)
}

export function diffDays(fromKey: string, toKey: string): number {
  const from = parseDateKey(fromKey)
  const to = parseDateKey(toKey)
  return Math.round((to.getTime() - from.getTime()) / 86_400_000)
}

export function startOfDayIso(date = new Date()): string {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate()).toISOString()
}

export function toDateTimeInput(date: Date): string {
  return `${dateKey(date)}T${pad2(date.getHours())}:${pad2(date.getMinutes())}`
}

export function isEmojiGrapheme(grapheme: string): boolean {
  return /^(?:\p{Extended_Pictographic}|\p{Regional_Indicator}|[0-9#*]\uFE0F?\u20E3)(?:\uFE0F|\u200D\p{Extended_Pictographic}|\p{Emoji_Modifier})*$/u.test(
    grapheme,
  )
}

/**
 * 拆分列表名称开头连续的 emoji 作为图标，与 Swift 端 ListIcon.split 行为保持一致。
 */
export function splitIcon(raw: string): { icon: string; name: string } {
  const trimmed = raw.trim()
  if (!trimmed) return { icon: '', name: '' }
  let graphemes: string[]
  if (typeof Intl !== 'undefined' && 'Segmenter' in Intl) {
    const segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' })
    graphemes = Array.from(segmenter.segment(trimmed), (item) => item.segment)
  } else {
    graphemes = Array.from(trimmed)
  }
  let index = 0
  while (index < graphemes.length && isEmojiGrapheme(graphemes[index])) index += 1
  if (index === 0) return { icon: '', name: trimmed }
  if (index >= graphemes.length) return { icon: '', name: trimmed }
  const icon = graphemes.slice(0, index).join('')
  const name = graphemes.slice(index).join('').trim()
  if (!name) return { icon: '', name: trimmed }
  return { icon, name }
}

export function listDisplayIcon(list: Pick<TodoList, 'icon'>): string {
  return list.icon.trim() || DEFAULT_ICON
}

export function formatDateKeyLabel(key: string, today: string): string {
  const diff = diffDays(today, key)
  if (diff === 0) return '今天'
  if (diff === 1) return '明天'
  if (diff === -1) return '昨天'
  const date = parseDateKey(key)
  const todayDate = parseDateKey(today)
  const sameYear = date.getFullYear() === todayDate.getFullYear()
  return sameYear
    ? `${date.getMonth() + 1}月${date.getDate()}日`
    : `${date.getFullYear()}年${date.getMonth() + 1}月${date.getDate()}日`
}

export function dueDateTone(dueDate: string, today: string): 'overdue' | 'today' | 'normal' {
  if (dueDate < today) return 'overdue'
  if (dueDate === today) return 'today'
  return 'normal'
}

export function formatReminder(value: string, todayKey: string): string {
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return value
  const key = dateKey(date)
  const time = `${pad2(date.getHours())}:${pad2(date.getMinutes())}`
  if (key === todayKey) return `今天 ${time}`
  const label = formatDateKeyLabel(key, todayKey)
  return label.includes('年') ? `${label} ${time}` : `${label} ${time}`
}

export function formatCompleted(iso: string, todayKey: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return ''
  const key = dateKey(date)
  const time = `${pad2(date.getHours())}:${pad2(date.getMinutes())}`
  if (key === todayKey) return `今天 ${time}`
  return `${formatDateKeyLabel(key, todayKey)} ${time}`
}

export function recurrenceLabel(rule: Recurrence): string {
  if (rule.type === 'none') return '不重复'
  const interval = Math.max(1, rule.interval)
  const units: Record<Exclude<RecurrenceType, 'none'>, string> = {
    daily: '天',
    weekly: '周',
    monthly: '个月',
    yearly: '年',
  }
  return interval === 1 ? `每${units[rule.type]}` : `每 ${interval} ${units[rule.type]}`
}

export function nextDueDate(anchorKey: string, rule: Recurrence, todayKey: string): string {
  const interval = Math.max(1, Math.floor(rule.interval) || 1)
  const threshold = anchorKey > todayKey ? anchorKey : todayKey
  switch (rule.type) {
    case 'daily': {
      const steps = Math.floor(diffDays(anchorKey, threshold) / interval) + 1
      return addDaysKey(anchorKey, steps * interval)
    }
    case 'weekly': {
      const weeks = Math.floor(diffDays(anchorKey, threshold) / (7 * interval))
      let candidate = addDaysKey(anchorKey, Math.max(1, weeks) * 7 * interval)
      while (candidate <= threshold) candidate = addDaysKey(candidate, 7 * interval)
      return candidate
    }
    case 'monthly': {
      const [ay, am] = anchorKey.split('-').map(Number)
      const [ty, tm] = threshold.split('-').map(Number)
      const months = (ty - ay) * 12 + (tm - am)
      let k = Math.max(1, Math.floor(months / interval))
      let candidate = addMonthsKey(anchorKey, k * interval)
      while (candidate <= threshold) {
        k += 1
        candidate = addMonthsKey(anchorKey, k * interval)
      }
      return candidate
    }
    case 'yearly': {
      const [ay] = anchorKey.split('-').map(Number)
      const [ty] = threshold.split('-').map(Number)
      let k = Math.max(1, Math.floor((ty - ay) / interval))
      let candidate = addMonthsKey(anchorKey, k * interval * 12)
      while (candidate <= threshold) {
        k += 1
        candidate = addMonthsKey(anchorKey, k * interval * 12)
      }
      return candidate
    }
    default:
      return anchorKey
  }
}

export function nextRecurringTask(task: Task, today: string, nowIso: string, id: string): Task | null {
  if (task.recurrence.type === 'none') return null
  const baseDue = task.dueDate ?? today
  const nextDue = nextDueDate(baseDue, task.recurrence, today)
  let nextReminder: string | null = null
  if (task.reminderAt) {
    const dueDate = parseDateKey(baseDue)
    const reminder = new Date(task.reminderAt)
    if (!Number.isNaN(reminder.getTime())) {
      const offset = reminder.getTime() - dueDate.getTime()
      nextReminder = toDateTimeInput(new Date(parseDateKey(nextDue).getTime() + offset))
    }
  }
  return {
    ...task,
    id,
    completedAt: null,
    dueDate: nextDue,
    reminderAt: nextReminder,
    myDayDate: null,
    position: task.position - 0.5,
    createdAt: nowIso,
    updatedAt: nowIso,
  }
}

export function smartSelection(view: SmartView): string {
  return `smart:${view}`
}

export function listSelection(id: string): string {
  return `list:${id}`
}

export function parseSelection(selection: string): { kind: 'smart'; view: SmartView } | { kind: 'list'; listId: string } {
  if (selection.startsWith('smart:')) {
    const view = selection.slice(6) as SmartView
    const allowed: SmartView[] = ['myDay', 'important', 'planned', 'all', 'completed']
    return { kind: 'smart', view: allowed.includes(view) ? view : 'myDay' }
  }
  return { kind: 'list', listId: selection.startsWith('list:') ? selection.slice(5) : '' }
}

function byPosition(a: Task, b: Task): number {
  return a.position - b.position || a.createdAt.localeCompare(b.createdAt)
}

function byCompletedDesc(a: Task, b: Task): number {
  return (b.completedAt ?? '').localeCompare(a.completedAt ?? '')
}

function byDueDate(a: Task, b: Task): number {
  const da = a.dueDate ?? '9999-12-31'
  const db = b.dueDate ?? '9999-12-31'
  return da.localeCompare(db) || byPosition(a, b)
}

export interface VisibleTasks {
  active: Task[]
  completed: Task[]
  isSearch: boolean
}

export function visibleTasksFor(
  state: AppState,
  selection: string,
  today: string,
  query: string,
): VisibleTasks {
  const trimmed = query.trim().toLowerCase()
  if (trimmed) {
    const matches = state.tasks.filter(
      (task) =>
        task.title.toLowerCase().includes(trimmed) || task.notes.toLowerCase().includes(trimmed),
    )
    return {
      active: matches
        .filter((task) => !task.completedAt)
        .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)),
      completed: matches.filter((task) => !!task.completedAt).sort(byCompletedDesc),
      isSearch: true,
    }
  }

  const parsed = parseSelection(selection)
  if (parsed.kind === 'smart') {
    switch (parsed.view) {
      case 'myDay':
        return {
          active: state.tasks
            .filter((task) => !task.completedAt && task.myDayDate === today)
            .sort((a, b) => a.createdAt.localeCompare(b.createdAt)),
          completed: state.tasks
            .filter((task) => !!task.completedAt && task.myDayDate === today)
            .sort(byCompletedDesc),
          isSearch: false,
        }
      case 'important':
        return {
          active: state.tasks
            .filter((task) => !task.completedAt && task.important)
            .sort(byDueDate),
          completed: [],
          isSearch: false,
        }
      case 'planned':
        return {
          active: state.tasks
            .filter((task) => !task.completedAt && !!task.dueDate)
            .sort(byDueDate),
          completed: [],
          isSearch: false,
        }
      case 'all':
        return {
          active: state.tasks.filter((task) => !task.completedAt).sort(byDueDate),
          completed: [],
          isSearch: false,
        }
      case 'completed':
        return {
          active: [],
          completed: state.tasks.filter((task) => !!task.completedAt).sort(byCompletedDesc),
          isSearch: false,
        }
    }
  }

  const listId = parsed.listId
  const list = state.lists.find((item) => item.id === listId)
  if (!list) return { active: [], completed: [], isSearch: false }
  const inList = state.tasks.filter((task) => task.listId === listId)
  return {
    active: inList.filter((task) => !task.completedAt).sort(byPosition),
    completed: inList.filter((task) => !!task.completedAt).sort(byCompletedDesc),
    isSearch: false,
  }
}

export function myDaySuggestions(state: AppState, today: string): Task[] {
  return state.tasks
    .filter(
      (task) =>
        !task.completedAt &&
        task.myDayDate !== today &&
        (task.important || (!!task.dueDate && task.dueDate <= today)),
    )
    .sort(byDueDate)
    .slice(0, 6)
}

export function listTaskCounts(state: AppState, today: string): Record<string, number> {
  const counts: Record<string, number> = {
    [smartSelection('myDay')]: 0,
    [smartSelection('important')]: 0,
    [smartSelection('planned')]: 0,
    [smartSelection('all')]: 0,
    [smartSelection('completed')]: 0,
  }
  for (const list of state.lists) counts[listSelection(list.id)] = 0
  for (const task of state.tasks) {
    if (task.completedAt) {
      counts[smartSelection('completed')] += 1
      continue
    }
    counts[smartSelection('all')] += 1
    if (task.listId in counts) counts[listSelection(task.listId)] += 1
    if (task.myDayDate === today) counts[smartSelection('myDay')] += 1
    if (task.important) counts[smartSelection('important')] += 1
    if (task.dueDate) counts[smartSelection('planned')] += 1
  }
  return counts
}

export function listForTask(state: AppState, task: Task): TodoList | undefined {
  return state.lists.find((list) => list.id === task.listId)
}

export function stepsForTask(state: AppState, taskId: string) {
  return state.steps
    .filter((step) => step.taskId === taskId)
    .sort((a, b) => a.position - b.position || a.createdAt.localeCompare(b.createdAt))
}

export function formatMemoTitle(title: string): string {
  const trimmed = title.trim()
  return trimmed || '未命名任务'
}
