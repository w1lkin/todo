import {
  DEFAULT_ICON,
  LIST_SORT_OPTIONS,
  SMART_VIEWS,
  THEME_ICONS,
  type AppState,
  type Attachment,
  type ListGroup,
  type ListSortOrder,
  type Recurrence,
  type RecurrenceType,
  type SmartItem,
  type SmartView,
  type Step,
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

export function isEmojiGrapheme(grapheme: string): boolean {
  return /^(?:\p{Extended_Pictographic}|\p{Regional_Indicator}|[0-9#*]\uFE0F?\u20E3)(?:\uFE0F|\u200D\p{Extended_Pictographic}|\p{Emoji_Modifier})*$/u.test(
    grapheme,
  )
}

function segmentGraphemes(text: string): string[] {
  if (typeof Intl !== 'undefined' && 'Segmenter' in Intl) {
    const segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' })
    return Array.from(segmenter.segment(text), (item) => item.segment)
  }
  return Array.from(text)
}

/**
 * 拆分列表名称开头连续的 emoji 作为图标，与 Swift 端 ListIcon.split 行为保持一致。
 */
export function splitIcon(raw: string): { icon: string; name: string } {
  const trimmed = raw.trim()
  if (!trimmed) return { icon: '', name: '' }
  const graphemes = segmentGraphemes(trimmed)
  let index = 0
  while (index < graphemes.length && isEmojiGrapheme(graphemes[index])) index += 1
  if (index === 0) return { icon: '', name: trimmed }
  if (index >= graphemes.length) return { icon: '', name: trimmed }
  const icon = graphemes.slice(0, index).join('')
  const name = graphemes.slice(index).join('').trim()
  if (!name) return { icon: '', name: trimmed }
  return { icon, name }
}

/**
 * 更改图标弹窗的输入解析：留空恢复默认图标；支持「📁 工作」拆分与整段 emoji 直接作为图标。
 */
export function parseCustomIconInput(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) return DEFAULT_ICON
  const split = splitIcon(trimmed)
  if (split.icon) return split.icon
  const graphemes = segmentGraphemes(trimmed)
  if (graphemes.length > 0 && graphemes.every((grapheme) => isEmojiGrapheme(grapheme))) {
    return trimmed
  }
  return ''
}

export function listDisplayIcon(list: Pick<TodoList, 'icon' | 'color'>): string {
  const icon = list.icon.trim()
  if (icon) return icon
  return THEME_ICONS[list.color] ?? DEFAULT_ICON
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

/** 与 macOS TaskRowView.reminderText 一致：今天只显示 HH:mm，其余显示 M月d日 HH:mm。 */
export function formatReminder(value: string, todayKey: string): string {
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return value
  const key = dateKey(date)
  const time = `${pad2(date.getHours())}:${pad2(date.getMinutes())}`
  if (key === todayKey) return time
  return `${date.getMonth() + 1}月${date.getDate()}日 ${time}`
}

export function formatCompleted(iso: string, todayKey: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return ''
  const key = dateKey(date)
  const time = `${pad2(date.getHours())}:${pad2(date.getMinutes())}`
  if (key === todayKey) return `今天 ${time}`
  return `${formatDateKeyLabel(key, todayKey)} ${time}`
}

export function formatCreatedAt(iso: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return ''
  const weekdays = ['周日', '周一', '周二', '周三', '周四', '周五', '周六']
  return `${date.getMonth() + 1}月${date.getDate()}日 ${weekdays[date.getDay()]}`
}

export function toDateInputValue(iso: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return ''
  return `${dateKey(date)}T${pad2(date.getHours())}:${pad2(date.getMinutes())}`
}

export function recurrenceUnitLabel(type: RecurrenceType): string {
  switch (type) {
    case 'daily':
      return '天'
    case 'weekly':
      return '周'
    case 'monthly':
      return '月'
    case 'yearly':
      return '年'
    default:
      return ''
  }
}

/** 与 Swift 端一致的重复预设判断：每周、间隔 1 且仅选中周一至周五视为「工作日」。 */
export function isWorkdays(rule: Recurrence): boolean {
  if (rule.type !== 'weekly' || Math.max(1, rule.interval) !== 1) return false
  const days = [...(rule.daysOfWeek ?? [])].sort((a, b) => a - b)
  return days.length === 5 && days.every((day, index) => day === index + 1)
}

export function recurrenceLabel(rule: Recurrence): string {
  if (rule.type === 'none') return '不重复'
  if (isWorkdays(rule)) return '工作日'
  const interval = Math.max(1, rule.interval)
  const unit = recurrenceUnitLabel(rule.type)
  if (rule.type === 'weekly' && interval === 1 && (rule.daysOfWeek ?? []).length > 0) return '每周'
  return interval > 1 ? `每 ${interval} ${unit}` : `每${unit}`
}

export function dateTimeInputValue(date: Date): string {
  return `${dateKey(date)}T${pad2(date.getHours())}:${pad2(date.getMinutes())}`
}

/** 提醒快捷项：今晚些时候（今天 18:00，已过则顺延到下一个整点）。 */
export function eveningReminder(now: Date = new Date()): Date {
  const evening = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 18, 0, 0, 0)
  if (evening.getTime() > now.getTime()) return evening
  const next = new Date(now.getTime() + 3_600_000)
  next.setMinutes(0, 0, 0)
  return next
}

export function tomorrowMorning(now: Date = new Date()): Date {
  return new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 9, 0, 0, 0)
}

function isoWeekdayOf(date: Date): number {
  return ((date.getDay() + 6) % 7) + 1
}

/** 下周一 09:00（若今天就是周一则取下一周）。 */
export function nextMondayMorning(now: Date = new Date()): Date {
  let ahead = (8 - isoWeekdayOf(now)) % 7
  if (ahead === 0) ahead = 7
  return new Date(now.getFullYear(), now.getMonth(), now.getDate() + ahead, 9, 0, 0, 0)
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
      // 与 Swift RecurrenceService 对齐：以周一为一周起点，按 interval 周递进，
      // daysOfWeek 为空时沿用基准日的星期几，否则取规则指定的星期集合。
      const isoWeekday = (key: string) => {
        const date = parseDateKey(key)
        return ((date.getDay() + 6) % 7) + 1
      }
      const startOfWeek = (key: string) => addDaysKey(key, -(isoWeekday(key) - 1))
      const days = rule.daysOfWeek && rule.daysOfWeek.length > 0
        ? rule.daysOfWeek
        : [isoWeekday(anchorKey)]
      const anchorWeekStart = startOfWeek(anchorKey)
      let candidate = anchorKey
      while (true) {
        candidate = addDaysKey(candidate, 1)
        const weeks = Math.floor(diffDays(anchorWeekStart, startOfWeek(candidate)) / 7)
        if (
          candidate > threshold &&
          weeks % interval === 0 &&
          days.includes(isoWeekday(candidate))
        ) {
          return candidate
        }
      }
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
      const nextDate = new Date(parseDateKey(nextDue).getTime() + offset)
      nextReminder = `${dateKey(nextDate)}T${pad2(nextDate.getHours())}:${pad2(nextDate.getMinutes())}`
    }
  }
  return {
    ...task,
    id,
    completedAt: null,
    dueDate: nextDue,
    reminderAt: nextReminder,
    myDayDate: null,
    myDayPosition: null,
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

// ---------- 侧边栏可见性 ----------

export function isSidebarItemVisible(state: AppState, token: string): boolean {
  return !state.hiddenSidebarItems.includes(token)
}

export function visibleSmartViews(state: AppState): SmartItem[] {
  return SMART_VIEWS.filter((item) => isSidebarItemVisible(state, item.key))
}

export function selectionMatchesToken(selection: string, token: string): boolean {
  const parsed = parseSelection(selection)
  if (parsed.kind === 'smart') return token === parsed.view
  return token === `list:${parsed.listId}`
}

export function defaultListFor(state: AppState): TodoList | undefined {
  return state.lists.find((list) => list.isDefault) ?? state.lists[0]
}

export function visibleUserLists(state: AppState): TodoList[] {
  return state.lists.filter(
    (list) => !list.isDefault && isSidebarItemVisible(state, `list:${list.id}`),
  )
}

export function ungroupedLists(state: AppState): TodoList[] {
  return visibleUserLists(state).filter((list) => list.groupId == null)
}

export function listsInGroup(state: AppState, groupId: string): TodoList[] {
  return visibleUserLists(state).filter((list) => list.groupId === groupId)
}

export function listSortLabel(order: ListSortOrder): string {
  return LIST_SORT_OPTIONS.find((option) => option.value === order)?.label ?? '自定义顺序'
}

// ---------- 标签 ----------

function isTagChar(ch: string): boolean {
  return /^[\p{L}\p{N}_]$/u.test(ch)
}

/** 与 Swift 端 TagParser 一致：解析 # 后连续的字母、数字、下划线，统一小写去重。 */
export function tagsIn(text: string): string[] {
  const result: string[] = []
  const seen = new Set<string>()
  const chars = Array.from(text)
  let token = ''
  let inTag = false
  let previous = ' '
  const flush = () => {
    if (inTag && token) {
      const name = token.toLowerCase()
      if (!seen.has(name)) {
        seen.add(name)
        result.push(name)
      }
    }
    token = ''
    inTag = false
  }
  for (const ch of chars) {
    if (ch === '#') {
      flush()
      if (!isTagChar(previous)) inTag = true
    } else if (inTag && isTagChar(ch)) {
      token += ch
    } else {
      flush()
    }
    previous = ch
  }
  flush()
  return result
}

export function taskTags(task: Task): string[] {
  return tagsIn(`${task.title}\n${task.notes}`)
}

export function allTags(state: AppState): string[] {
  const tags = new Set<string>()
  for (const task of state.tasks) {
    for (const tag of taskTags(task)) tags.add(tag)
  }
  return Array.from(tags).sort((a, b) => a.localeCompare(b))
}

// ---------- 排序 ----------

function byPosition(a: Task, b: Task): number {
  return a.position - b.position || a.createdAt.localeCompare(b.createdAt)
}

function byCompletedDesc(a: Task, b: Task): number {
  return (b.completedAt ?? '').localeCompare(a.completedAt ?? '')
}

export function sortTasksForList(tasks: Task[], list: TodoList): Task[] {
  const dir = list.sortDirection === 'desc' ? -1 : 1
  const copy = [...tasks]
  switch (list.sortOrder) {
    case 'position':
      return copy.sort((a, b) => (a.position - b.position) * dir || a.createdAt.localeCompare(b.createdAt))
    case 'created':
      return copy.sort(
        (a, b) => a.createdAt.localeCompare(b.createdAt) * dir || a.position - b.position,
      )
    case 'due':
      return copy.sort((a, b) => {
        if (!a.dueDate && b.dueDate) return 1
        if (a.dueDate && !b.dueDate) return -1
        const due = (a.dueDate ?? '').localeCompare(b.dueDate ?? '') * dir
        return due || a.position - b.position
      })
    case 'importance':
      return copy.sort(
        (a, b) =>
          (Number(a.important) - Number(b.important)) * dir || a.position - b.position,
      )
    case 'alpha':
      return copy.sort(
        (a, b) =>
          a.title.localeCompare(b.title, undefined, { sensitivity: 'base' }) * dir ||
          a.position - b.position,
      )
    default:
      return copy
  }
}

// ---------- 视图数据 ----------

export interface PlannedGroup {
  title: string
  tasks: Task[]
}

export const PLANNED_GROUP_TITLES = ['已过期', '今天', '明天', '本周', '以后']

export function plannedGroupsFor(tasks: Task[], today: string): PlannedGroup[] {
  const todayDate = parseDateKey(today)
  const isoWeekday = ((todayDate.getDay() + 6) % 7) + 1
  const nextWeekStart = addDaysKey(today, 8 - isoWeekday)
  const buckets = new Map<string, { date: string; index: number; task: Task }[]>()
  tasks.forEach((task, index) => {
    const raw = task.dueDate ?? (task.reminderAt ? task.reminderAt.slice(0, 10) : null)
    if (!raw) return
    let bucket: string
    if (raw < today) bucket = '已过期'
    else if (raw === today) bucket = '今天'
    else if (raw === addDaysKey(today, 1)) bucket = '明天'
    else if (raw < nextWeekStart) bucket = '本周'
    else bucket = '以后'
    const list = buckets.get(bucket) ?? []
    list.push({ date: raw, index, task })
    buckets.set(bucket, list)
  })
  return PLANNED_GROUP_TITLES.flatMap((title) => {
    const items = buckets.get(title)
    if (!items || items.length === 0) return []
    const sorted = [...items]
      .sort((a, b) => a.date.localeCompare(b.date) || a.index - b.index)
      .map((item) => item.task)
    return [{ title, tasks: sorted }]
  })
}

export function myDaySuggestions(state: AppState, today: string): Task[] {
  return state.tasks
    .filter(
      (task) =>
        !task.completedAt &&
        task.myDayDate !== today &&
        (!!task.dueDate && task.dueDate <= today) ||
        (!task.completedAt &&
          task.myDayDate !== today &&
          !!task.reminderAt &&
          task.reminderAt.slice(0, 10) === today),
    )
    .sort((a, b) => {
      const da = a.dueDate ?? a.reminderAt?.slice(0, 10) ?? '9999-12-31'
      const db = b.dueDate ?? b.reminderAt?.slice(0, 10) ?? '9999-12-31'
      return da.localeCompare(db) || byPosition(a, b)
    })
}

export function searchTasks(state: AppState, query: string, tagFilter: string | null): Task[] {
  const trimmed = query.trim().toLowerCase()
  const normalizedTag = tagFilter ? tagFilter.toLowerCase() : null
  if (!trimmed && !normalizedTag) return []
  const stepTaskIds = new Set<string>()
  if (trimmed) {
    for (const step of state.steps) {
      if (step.title.toLowerCase().includes(trimmed)) stepTaskIds.add(step.taskId)
    }
  }
  return state.tasks
    .filter((task) => {
      if (trimmed) {
        const hit =
          task.title.toLowerCase().includes(trimmed) ||
          task.notes.toLowerCase().includes(trimmed) ||
          stepTaskIds.has(task.id)
        if (!hit) return false
      }
      if (normalizedTag && !taskTags(task).includes(normalizedTag)) return false
      return true
    })
    .sort(
      (a, b) =>
        Number(!!a.completedAt) - Number(!!b.completedAt) ||
        b.updatedAt.localeCompare(a.updatedAt),
    )
}

export interface TaskView {
  searched: boolean
  tasks: Task[]
  completed: Task[]
  searchResults: Task[]
  suggestions: Task[]
  plannedGroups: PlannedGroup[]
}

export function buildTaskView(
  state: AppState,
  selection: string,
  today: string,
  query: string,
  tagFilter: string | null = null,
): TaskView {
  const searched = query.trim().length > 0 || tagFilter !== null
  if (searched) {
    const results = searchTasks(state, query, tagFilter)
    return {
      searched: true,
      tasks: results.filter((task) => !task.completedAt),
      completed: results.filter((task) => !!task.completedAt),
      searchResults: results,
      suggestions: [],
      plannedGroups: [],
    }
  }

  const parsed = parseSelection(selection)
  if (parsed.kind === 'smart') {
    switch (parsed.view) {
      case 'myDay': {
        const tasks = state.tasks
          .filter((task) => !task.completedAt && task.myDayDate === today)
          .sort(
            (a, b) =>
              (a.myDayPosition ?? a.position) - (b.myDayPosition ?? b.position) ||
              a.createdAt.localeCompare(b.createdAt),
          )
        const completed = state.tasks
          .filter((task) => !!task.completedAt && task.myDayDate === today)
          .sort(byCompletedDesc)
        return {
          searched: false,
          tasks,
          completed,
          searchResults: [],
          suggestions: myDaySuggestions(state, today),
          plannedGroups: [],
        }
      }
      case 'important': {
        const tasks = state.tasks
          .filter((task) => !task.completedAt && task.important)
          .sort(byPosition)
        const completed = state.tasks
          .filter((task) => !!task.completedAt && task.important)
          .sort(byCompletedDesc)
        return {
          searched: false,
          tasks,
          completed,
          searchResults: [],
          suggestions: [],
          plannedGroups: [],
        }
      }
      case 'planned': {
        const tasks = state.tasks
          .filter((task) => !task.completedAt && (!!task.dueDate || !!task.reminderAt))
          .sort((a, b) => {
            const da = a.dueDate ?? a.reminderAt?.slice(0, 10) ?? ''
            const db = b.dueDate ?? b.reminderAt?.slice(0, 10) ?? ''
            return da.localeCompare(db) || byPosition(a, b)
          })
        return {
          searched: false,
          tasks,
          completed: [],
          searchResults: [],
          suggestions: [],
          plannedGroups: plannedGroupsFor(tasks, today),
        }
      }
      case 'all': {
        const order = new Map(state.lists.map((list, index) => [list.id, index]))
        const tasks = state.tasks
          .filter((task) => !task.completedAt)
          .sort(
            (a, b) =>
              (order.get(a.listId) ?? 9999) - (order.get(b.listId) ?? 9999) ||
              byPosition(a, b),
          )
        return {
          searched: false,
          tasks,
          completed: [],
          searchResults: [],
          suggestions: [],
          plannedGroups: [],
        }
      }
      case 'completed': {
        const completed = state.tasks
          .filter((task) => !!task.completedAt)
          .sort(byCompletedDesc)
        return {
          searched: false,
          tasks: [],
          completed,
          searchResults: [],
          suggestions: [],
          plannedGroups: [],
        }
      }
    }
  }

  const list = state.lists.find((item) => item.id === parsed.listId)
  if (!list) {
    return {
      searched: false,
      tasks: [],
      completed: [],
      searchResults: [],
      suggestions: [],
      plannedGroups: [],
    }
  }
  const inList = state.tasks.filter((task) => task.listId === list.id)
  return {
    searched: false,
    tasks: sortTasksForList(inList.filter((task) => !task.completedAt), list),
    completed: list.showCompleted
      ? inList.filter((task) => !!task.completedAt).sort(byCompletedDesc)
      : [],
    searchResults: [],
    suggestions: [],
    plannedGroups: [],
  }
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
  tagFilter: string | null = null,
): VisibleTasks {
  const view = buildTaskView(state, selection, today, query, tagFilter)
  return { active: view.tasks, completed: view.completed, isSearch: view.searched }
}

export function listIncompleteCounts(state: AppState): Record<string, number> {
  const counts: Record<string, number> = {}
  for (const list of state.lists) counts[list.id] = 0
  for (const task of state.tasks) {
    if (!task.completedAt && task.listId in counts) counts[task.listId] += 1
  }
  return counts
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
    if (task.dueDate || task.reminderAt) counts[smartSelection('planned')] += 1
  }
  return counts
}

export function listForTask(state: AppState, task: Task): TodoList | undefined {
  return state.lists.find((list) => list.id === task.listId)
}

export function stepsForTask(state: AppState, taskId: string): Step[] {
  return state.steps
    .filter((step) => step.taskId === taskId)
    .sort((a, b) => a.position - b.position || a.createdAt.localeCompare(b.createdAt))
}

export function attachmentsForTask(state: AppState, taskId: string): Attachment[] {
  return state.attachments.filter((attachment) => attachment.taskId === taskId)
}

export function groupCompletedByList(
  state: AppState,
  tasks: Task[],
): { list: TodoList; tasks: Task[] }[] {
  const grouped = new Map<string, Task[]>()
  for (const task of tasks) {
    const items = grouped.get(task.listId) ?? []
    items.push(task)
    grouped.set(task.listId, items)
  }
  return state.lists.flatMap((list) => {
    const items = grouped.get(list.id)
    return items && items.length > 0 ? [{ list, tasks: items }] : []
  })
}

export function formatMemoTitle(title: string): string {
  const trimmed = title.trim()
  return trimmed || '未命名任务'
}

export type GroupMap = Record<string, ListGroup[]>
