import { dateKey, nextRecurringTask, smartSelection, splitIcon } from './logic'
import {
  DEFAULT_HIDDEN_SIDEBAR_ITEMS,
  DEFAULT_ICON,
  THEMES,
  THEME_ORDER,
  uid,
  type Appearance,
  type AppState,
  type Attachment,
  type AttachmentKind,
  type ListGroup,
  type ListSortOrder,
  type Recurrence,
  type RecurrenceType,
  type SortDirection,
  type Step,
  type Task,
  type ThemeColor,
  type TodoList,
} from './types'

export const STORAGE_KEY = 'todo-web-state-v1'
const SORT_ORDERS: ListSortOrder[] = ['position', 'created', 'due', 'importance', 'alpha']
const RECURRENCE_TYPES: RecurrenceType[] = ['none', 'daily', 'weekly', 'monthly', 'yearly']
const APPEARANCES: Appearance[] = ['system', 'light', 'dark']

export function createInitialState(): AppState {
  const now = new Date().toISOString()
  const list: TodoList = {
    id: uid(),
    name: '任务',
    icon: DEFAULT_ICON,
    color: 'blue',
    isDefault: true,
    groupId: null,
    sortOrder: 'position',
    sortDirection: 'asc',
    showCompleted: true,
    createdAt: now,
    updatedAt: now,
  }
  return {
    version: 1,
    lists: [list],
    groups: [],
    tasks: [],
    steps: [],
    attachments: [],
    hiddenSidebarItems: [...DEFAULT_HIDDEN_SIDEBAR_ITEMS],
    appearance: 'system',
    myDayColor: 'blue',
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null
}

function normalizeRecurrence(raw: unknown): Recurrence {
  if (!isRecord(raw)) return { type: 'none', interval: 1 }
  const type =
    typeof raw.type === 'string' && RECURRENCE_TYPES.includes(raw.type as RecurrenceType)
      ? (raw.type as RecurrenceType)
      : 'none'
  const interval =
    typeof raw.interval === 'number' && Number.isFinite(raw.interval)
      ? Math.max(1, Math.floor(raw.interval))
      : 1
  const daysOfWeek = Array.isArray(raw.daysOfWeek)
    ? Array.from(
        new Set(
          raw.daysOfWeek.filter(
            (day): day is number => typeof day === 'number' && day >= 1 && day <= 7,
          ),
        ),
      ).sort((a, b) => a - b)
    : []
  const recurrence: Recurrence = { type, interval }
  if (daysOfWeek.length > 0) recurrence.daysOfWeek = daysOfWeek
  return recurrence
}

function normalizeColor(raw: unknown): ThemeColor {
  return typeof raw === 'string' && THEME_ORDER.includes(raw as ThemeColor)
    ? (raw as ThemeColor)
    : 'blue'
}

function normalizeSortOrder(raw: unknown): ListSortOrder {
  return typeof raw === 'string' && SORT_ORDERS.includes(raw as ListSortOrder)
    ? (raw as ListSortOrder)
    : 'position'
}

function normalizeSortDirection(raw: unknown): SortDirection {
  return raw === 'desc' ? 'desc' : 'asc'
}

function normalizeAppearance(raw: unknown): Appearance {
  return typeof raw === 'string' && APPEARANCES.includes(raw as Appearance)
    ? (raw as Appearance)
    : 'system'
}

function normalizeAttachmentKind(raw: unknown): AttachmentKind {
  return raw === 'image' || raw === 'link' ? raw : 'file'
}

export function normalizeState(raw: unknown): AppState {
  if (!isRecord(raw) || !Array.isArray(raw.lists)) return createInitialState()
  const now = new Date().toISOString()

  const groups: ListGroup[] = []
  const groupIds = new Set<string>()
  const rawGroups = Array.isArray(raw.groups) ? raw.groups : []
  for (const item of rawGroups) {
    if (!isRecord(item) || typeof item.id !== 'string' || typeof item.name !== 'string') continue
    const name = item.name.trim()
    if (!name || groupIds.has(item.id)) continue
    groupIds.add(item.id)
    groups.push({
      id: item.id,
      name,
      collapsed: item.collapsed === true,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
      updatedAt: typeof item.updatedAt === 'string' ? item.updatedAt : now,
    })
  }

  const lists: TodoList[] = []
  const listIds = new Set<string>()
  for (const item of raw.lists) {
    if (!isRecord(item) || typeof item.id !== 'string' || typeof item.name !== 'string') continue
    if (listIds.has(item.id)) continue
    const name = item.name.trim()
    if (!name) continue
    listIds.add(item.id)
    lists.push({
      id: item.id,
      name,
      icon: typeof item.icon === 'string' && item.icon.trim() ? item.icon.trim() : DEFAULT_ICON,
      color: normalizeColor(item.color),
      isDefault: item.isDefault === true,
      groupId:
        typeof item.groupId === 'string' && groupIds.has(item.groupId) ? item.groupId : null,
      sortOrder: normalizeSortOrder(item.sortOrder),
      sortDirection: normalizeSortDirection(item.sortDirection),
      showCompleted: item.showCompleted !== false,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
      updatedAt: typeof item.updatedAt === 'string' ? item.updatedAt : now,
    })
  }
  if (lists.length === 0) return createInitialState()
  const firstDefault = lists.find((list) => list.isDefault)?.id ?? lists[0].id
  for (const list of lists) list.isDefault = list.id === firstDefault

  const tasks: Task[] = []
  const taskIds = new Set<string>()
  const rawTasks = Array.isArray(raw.tasks) ? raw.tasks : []
  for (const item of rawTasks) {
    if (!isRecord(item) || typeof item.id !== 'string' || typeof item.title !== 'string') continue
    if (typeof item.listId !== 'string' || !listIds.has(item.listId) || taskIds.has(item.id)) continue
    taskIds.add(item.id)
    tasks.push({
      id: item.id,
      listId: item.listId,
      title: item.title.trim() || '未命名任务',
      notes: typeof item.notes === 'string' ? item.notes : '',
      completedAt: typeof item.completedAt === 'string' && item.completedAt ? item.completedAt : null,
      dueDate: typeof item.dueDate === 'string' && item.dueDate ? item.dueDate : null,
      reminderAt: typeof item.reminderAt === 'string' && item.reminderAt ? item.reminderAt : null,
      important: item.important === true,
      recurrence: normalizeRecurrence(item.recurrence),
      myDayDate: typeof item.myDayDate === 'string' && item.myDayDate ? item.myDayDate : null,
      myDayPosition:
        typeof item.myDayPosition === 'number' && Number.isFinite(item.myDayPosition)
          ? item.myDayPosition
          : null,
      position:
        typeof item.position === 'number' && Number.isFinite(item.position) ? item.position : 0,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
      updatedAt: typeof item.updatedAt === 'string' ? item.updatedAt : now,
    })
  }

  const steps: Step[] = []
  const stepIds = new Set<string>()
  const rawSteps = Array.isArray(raw.steps) ? raw.steps : []
  for (const item of rawSteps) {
    if (
      !isRecord(item) ||
      typeof item.id !== 'string' ||
      typeof item.taskId !== 'string' ||
      typeof item.title !== 'string'
    ) {
      continue
    }
    const title = item.title.trim()
    if (!title || !taskIds.has(item.taskId) || stepIds.has(item.id)) continue
    stepIds.add(item.id)
    steps.push({
      id: item.id,
      taskId: item.taskId,
      title,
      completed: item.completed === true,
      position:
        typeof item.position === 'number' && Number.isFinite(item.position) ? item.position : 0,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
    })
  }

  const attachments: Attachment[] = []
  const attachmentIds = new Set<string>()
  const rawAttachments = Array.isArray(raw.attachments) ? raw.attachments : []
  for (const item of rawAttachments) {
    if (
      !isRecord(item) ||
      typeof item.id !== 'string' ||
      typeof item.taskId !== 'string' ||
      !taskIds.has(item.taskId) ||
      attachmentIds.has(item.id)
    ) {
      continue
    }
    attachmentIds.add(item.id)
    attachments.push({
      id: item.id,
      taskId: item.taskId,
      kind: normalizeAttachmentKind(item.kind),
      displayName:
        typeof item.displayName === 'string' && item.displayName.trim()
          ? item.displayName.trim()
          : '附件',
      storedPath: typeof item.storedPath === 'string' ? item.storedPath : '',
      webLink: typeof item.webLink === 'string' && item.webLink ? item.webLink : null,
      mime: typeof item.mime === 'string' && item.mime ? item.mime : null,
      size: typeof item.size === 'number' && Number.isFinite(item.size) ? item.size : null,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
    })
  }

  const hiddenRaw = Array.isArray(raw.hiddenSidebarItems)
    ? raw.hiddenSidebarItems.filter((token): token is string => typeof token === 'string')
    : [...DEFAULT_HIDDEN_SIDEBAR_ITEMS]

  const syncedTasks = syncDueTodayIntoMyDay(tasks, dateKey())

  return {
    version: 1,
    lists,
    groups,
    tasks: syncedTasks,
    steps,
    attachments,
    hiddenSidebarItems: Array.from(new Set(hiddenRaw)),
    appearance: normalizeAppearance(raw.appearance),
    myDayColor: normalizeColor(raw.myDayColor),
  }
}

export function loadState(): AppState {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (!raw) return createInitialState()
    return normalizeState(JSON.parse(raw))
  } catch {
    return createInitialState()
  }
}

export function saveState(state: AppState): void {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(state))
  } catch {
    // 浏览器禁用存储或空间不足时仍保持当前会话可用
  }
}

export type TodoAction =
  | {
      type: 'ADD_TASK'
      payload: { title: string; listId: string; addToMyDay?: boolean; myDayDate?: string }
    }
  | {
      type: 'UPDATE_TASK'
      payload: {
        id: string
        patch: Partial<
          Pick<
            Task,
            | 'title'
            | 'notes'
            | 'dueDate'
            | 'reminderAt'
            | 'recurrence'
            | 'important'
            | 'myDayDate'
          >
        >
        today?: string
      }
    }
  | { type: 'DELETE_TASK'; payload: { id: string } }
  | { type: 'DELETE_TASKS'; payload: { ids: string[] } }
  | {
      type: 'RESTORE_TASK'
      payload: { task: Task; steps: Step[]; attachments?: Attachment[] }
    }
  | {
      type: 'RESTORE_TASKS'
      payload: { tasks: Task[]; steps: Step[]; attachments?: Attachment[] }
    }
  | { type: 'TOGGLE_COMPLETE'; payload: { id: string; today?: string; now?: string } }
  | { type: 'TOGGLE_MY_DAY'; payload: { id: string; date: string } }
  | { type: 'MOVE_TASK'; payload: { id: string; listId: string } }
  | { type: 'MOVE_TASKS'; payload: { ids: string[]; listId: string } }
  | {
      type: 'REORDER_TASKS'
      payload: { ids: string[]; direction?: SortDirection }
    }
  | { type: 'REORDER_MY_DAY'; payload: { ids: string[] } }
  | { type: 'ADD_STEP'; payload: { taskId: string; title: string } }
  | { type: 'REORDER_STEPS'; payload: { taskId: string; ids: string[] } }
  | { type: 'TOGGLE_STEP'; payload: { id: string } }
  | { type: 'UPDATE_STEP'; payload: { id: string; title: string } }
  | { type: 'DELETE_STEP'; payload: { id: string } }
  | {
      type: 'ADD_ATTACHMENT'
      payload: {
        id?: string
        taskId: string
        kind: AttachmentKind
        displayName: string
        storedPath: string
        webLink?: string | null
        mime?: string | null
        size?: number | null
      }
    }
  | { type: 'REMOVE_ATTACHMENT'; payload: { id: string } }
  | {
      type: 'ADD_LIST'
      payload: {
        id?: string
        name: string
        icon?: string
        color?: ThemeColor
        isDefault?: boolean
        groupId?: string | null
      }
    }
  | {
      type: 'UPDATE_LIST'
      payload: {
        id: string
        patch: Partial<
          Pick<
            TodoList,
            | 'name'
            | 'icon'
            | 'color'
            | 'isDefault'
            | 'groupId'
            | 'sortOrder'
            | 'sortDirection'
            | 'showCompleted'
          >
        >
      }
    }
  | { type: 'DELETE_LIST'; payload: { id: string; deleteTasks?: boolean } }
  | { type: 'MOVE_LISTS'; payload: { orderedIds: string[] } }
  | { type: 'ADD_GROUP'; payload: { id?: string; name: string } }
  | {
      type: 'UPDATE_GROUP'
      payload: { id: string; patch: Partial<Pick<ListGroup, 'name' | 'collapsed'>> }
    }
  | { type: 'DELETE_GROUP'; payload: { id: string } }
  | { type: 'SET_APPEARANCE'; payload: { appearance: Appearance } }
  | { type: 'SET_MY_DAY_COLOR'; payload: { color: ThemeColor } }
  | { type: 'SET_SIDEBAR_VISIBLE'; payload: { token: string; visible: boolean } }
  | { type: 'IMPORT_STATE'; payload: AppState }

function nextTopPosition(tasks: Task[], listId: string): number {
  const positions = tasks
    .filter((task) => task.listId === listId && !task.completedAt)
    .map((task) => task.position)
  return (positions.length ? Math.min(...positions) : 0) - 1
}

function nextBottomPosition(tasks: Task[], listId: string): number {
  const positions = tasks
    .filter((task) => task.listId === listId && !task.completedAt)
    .map((task) => task.position)
  return positions.length ? Math.max(...positions) + 1 : 0
}

function nextMyDayPosition(tasks: Task[], date: string): number {
  let max = -1
  for (const task of tasks) {
    if (task.myDayDate === date && task.myDayPosition != null && task.myDayPosition > max) {
      max = task.myDayPosition
    }
  }
  return max + 1
}

function syncDueTodayIntoMyDay(tasks: Task[], today: string): Task[] {
  const needsSync = tasks.some(
    (task) => !task.completedAt && task.dueDate === today && task.myDayDate !== today,
  )
  if (!needsSync) return tasks
  let nextPosition = nextMyDayPosition(tasks, today)
  const now = new Date().toISOString()
  return tasks.map((task) => {
    if (task.completedAt || task.dueDate !== today || task.myDayDate === today) return task
    return { ...task, myDayDate: today, myDayPosition: nextPosition++, updatedAt: now }
  })
}

function makeDefaultList(now: string): TodoList {
  return {
    id: uid(),
    name: '任务',
    icon: DEFAULT_ICON,
    color: 'blue',
    isDefault: true,
    groupId: null,
    sortOrder: 'position',
    sortDirection: 'asc',
    showCompleted: true,
    createdAt: now,
    updatedAt: now,
  }
}

export function todoReducer(state: AppState, action: TodoAction): AppState {
  switch (action.type) {
    case 'ADD_TASK': {
      const title = action.payload.title.trim()
      if (!title) return state
      const list = state.lists.find((item) => item.id === action.payload.listId)
      if (!list) return state
      const now = new Date().toISOString()
      const myDayDate = action.payload.addToMyDay
        ? (action.payload.myDayDate ?? dateKey())
        : null
      const position =
        list.sortDirection === 'desc'
          ? nextTopPosition(state.tasks, list.id)
          : nextBottomPosition(state.tasks, list.id)
      const task: Task = {
        id: uid(),
        listId: list.id,
        title,
        notes: '',
        completedAt: null,
        dueDate: null,
        reminderAt: null,
        important: false,
        recurrence: { type: 'none', interval: 1, daysOfWeek: [] },
        myDayDate,
        myDayPosition: myDayDate ? nextMyDayPosition(state.tasks, myDayDate) : null,
        position,
        createdAt: now,
        updatedAt: now,
      }
      return { ...state, tasks: [task, ...state.tasks] }
    }

    case 'UPDATE_TASK': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing) return state
      const now = new Date().toISOString()
      const patch = { ...action.payload.patch }
      if (patch.title !== undefined) patch.title = patch.title.trim() || existing.title
      if (patch.dueDate === '') patch.dueDate = null
      if (patch.reminderAt === '') patch.reminderAt = null
      if (patch.recurrence !== undefined) {
        patch.recurrence = {
          type: patch.recurrence.type,
          interval: Math.max(1, Math.floor(patch.recurrence.interval) || 1),
          daysOfWeek: patch.recurrence.daysOfWeek ?? existing.recurrence.daysOfWeek ?? [],
        }
      }
      const today = action.payload.today ?? dateKey()
      return {
        ...state,
        tasks: state.tasks.map((task) => {
          if (task.id !== existing.id) return task
          let updated = { ...task, ...patch, updatedAt: now }
          if (
            patch.dueDate !== undefined &&
            updated.dueDate === today &&
            !updated.completedAt &&
            updated.myDayDate !== today
          ) {
            updated = {
              ...updated,
              myDayDate: today,
              myDayPosition: nextMyDayPosition(state.tasks, today),
            }
          }
          return updated
        }),
      }
    }

    case 'DELETE_TASK': {
      const exists = state.tasks.some((task) => task.id === action.payload.id)
      if (!exists) return state
      return {
        ...state,
        tasks: state.tasks.filter((task) => task.id !== action.payload.id),
        steps: state.steps.filter((step) => step.taskId !== action.payload.id),
        attachments: state.attachments.filter(
          (attachment) => attachment.taskId !== action.payload.id,
        ),
      }
    }

    case 'DELETE_TASKS': {
      const ids = new Set(action.payload.ids)
      if (ids.size === 0) return state
      return {
        ...state,
        tasks: state.tasks.filter((task) => !ids.has(task.id)),
        steps: state.steps.filter((step) => !ids.has(step.taskId)),
        attachments: state.attachments.filter((attachment) => !ids.has(attachment.taskId)),
      }
    }

    case 'RESTORE_TASK':
      return restoreTasks(
        state,
        [action.payload.task],
        action.payload.steps,
        action.payload.attachments ?? [],
      )

    case 'RESTORE_TASKS':
      return restoreTasks(
        state,
        action.payload.tasks,
        action.payload.steps,
        action.payload.attachments ?? [],
      )

    case 'TOGGLE_COMPLETE': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing) return state
      const now = action.payload.now ?? new Date().toISOString()
      const today = action.payload.today ?? dateKey()
      if (existing.completedAt) {
        return {
          ...state,
          tasks: state.tasks.map((task) =>
            task.id === existing.id ? { ...task, completedAt: null, updatedAt: now } : task,
          ),
        }
      }
      const completedTask: Task = { ...existing, completedAt: now, updatedAt: now }
      const nextTask = nextRecurringTask(existing, today, now, uid())
      if (!nextTask) {
        return {
          ...state,
          tasks: state.tasks.map((task) => (task.id === existing.id ? completedTask : task)),
        }
      }
      const remainingOpen = state.tasks.filter(
        (task) => task.id !== existing.id && !task.completedAt,
      )
      nextTask.position = nextBottomPosition(remainingOpen, existing.listId)
      const clonedSteps = state.steps
        .filter((step) => step.taskId === existing.id)
        .sort((a, b) => a.position - b.position || a.createdAt.localeCompare(b.createdAt))
        .map((step, index) => ({
          id: uid(),
          taskId: nextTask.id,
          title: step.title,
          completed: false,
          position: index,
          createdAt: now,
        }))
      const clonedAttachments = state.attachments
        .filter((attachment) => attachment.taskId === existing.id)
        .map((attachment) => ({
          ...attachment,
          id: uid(),
          taskId: nextTask.id,
          createdAt: now,
        }))
      return {
        ...state,
        tasks: [
          nextTask,
          ...state.tasks.map((task) => (task.id === existing.id ? completedTask : task)),
        ],
        steps: [...state.steps, ...clonedSteps],
        attachments: [...state.attachments, ...clonedAttachments],
      }
    }

    case 'TOGGLE_MY_DAY': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing) return state
      const sameDay = existing.myDayDate === action.payload.date
      return {
        ...state,
        tasks: state.tasks.map((task) => {
          if (task.id !== existing.id) return task
          return sameDay
            ? { ...task, myDayDate: null, myDayPosition: null, updatedAt: new Date().toISOString() }
            : {
                ...task,
                myDayDate: action.payload.date,
                myDayPosition: nextMyDayPosition(state.tasks, action.payload.date),
                updatedAt: new Date().toISOString(),
              }
        }),
      }
    }

    case 'MOVE_TASK': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing || !state.lists.some((list) => list.id === action.payload.listId)) return state
      if (existing.listId === action.payload.listId) return state
      const now = new Date().toISOString()
      const others = state.tasks.filter((task) => task.id !== existing.id)
      return {
        ...state,
        tasks: state.tasks.map((task) =>
          task.id === existing.id
            ? {
                ...task,
                listId: action.payload.listId,
                position: nextBottomPosition(others, action.payload.listId),
                myDayDate: null,
                myDayPosition: null,
                updatedAt: now,
              }
            : task,
        ),
      }
    }

    case 'MOVE_TASKS': {
      const targetExists = state.lists.some((list) => list.id === action.payload.listId)
      if (!targetExists || action.payload.ids.length === 0) return state
      const now = new Date().toISOString()
      const idSet = new Set(action.payload.ids)
      let nextPos = nextBottomPosition(
        state.tasks.filter((task) => !idSet.has(task.id)),
        action.payload.listId,
      )
      const positions = new Map<string, number>()
      for (const id of action.payload.ids) {
        if (state.tasks.some((task) => task.id === id)) {
          positions.set(id, nextPos)
          nextPos += 1
        }
      }
      return {
        ...state,
        tasks: state.tasks.map((task) => {
          const position = positions.get(task.id)
          if (position === undefined) return task
          return {
            ...task,
            listId: action.payload.listId,
            position,
            myDayDate: null,
            myDayPosition: null,
            updatedAt: now,
          }
        }),
      }
    }

    case 'REORDER_TASKS': {
      const now = new Date().toISOString()
      const ordered =
        action.payload.direction === 'desc'
          ? [...action.payload.ids].reverse()
          : [...action.payload.ids]
      const rank = new Map(ordered.map((id, index) => [id, index]))
      return {
        ...state,
        tasks: state.tasks.map((task) => {
          const position = rank.get(task.id)
          if (position === undefined) return task
          return { ...task, position, updatedAt: now }
        }),
      }
    }

    case 'REORDER_STEPS': {
      const rank = new Map(action.payload.ids.map((id, index) => [id, index]))
      return {
        ...state,
        steps: state.steps.map((step) =>
          step.taskId === action.payload.taskId && rank.has(step.id)
            ? { ...step, position: rank.get(step.id)! }
            : step,
        ),
      }
    }

    case 'REORDER_MY_DAY': {
      const now = new Date().toISOString()
      const rank = new Map(action.payload.ids.map((id, index) => [id, index]))
      return {
        ...state,
        tasks: state.tasks.map((task) => {
          const position = rank.get(task.id)
          if (position === undefined || task.myDayDate == null) return task
          return { ...task, myDayPosition: position, updatedAt: now }
        }),
      }
    }

    case 'ADD_STEP': {
      const title = action.payload.title.trim()
      if (!title || !state.tasks.some((task) => task.id === action.payload.taskId)) return state
      const positions = state.steps
        .filter((step) => step.taskId === action.payload.taskId)
        .map((step) => step.position)
      const step: Step = {
        id: uid(),
        taskId: action.payload.taskId,
        title,
        completed: false,
        position: positions.length ? Math.max(...positions) + 1 : 0,
        createdAt: new Date().toISOString(),
      }
      return { ...state, steps: [...state.steps, step] }
    }

    case 'TOGGLE_STEP': {
      return {
        ...state,
        steps: state.steps.map((step) =>
          step.id === action.payload.id ? { ...step, completed: !step.completed } : step,
        ),
      }
    }

    case 'UPDATE_STEP': {
      const title = action.payload.title.trim()
      if (!title) return state
      return {
        ...state,
        steps: state.steps.map((step) =>
          step.id === action.payload.id ? { ...step, title } : step,
        ),
      }
    }

    case 'DELETE_STEP': {
      return {
        ...state,
        steps: state.steps.filter((step) => step.id !== action.payload.id),
      }
    }

    case 'ADD_ATTACHMENT': {
      if (!state.tasks.some((task) => task.id === action.payload.taskId)) return state
      const attachment: Attachment = {
        id: action.payload.id ?? uid(),
        taskId: action.payload.taskId,
        kind: action.payload.kind,
        displayName: action.payload.displayName.trim() || '附件',
        storedPath: action.payload.storedPath,
        webLink: action.payload.webLink ?? null,
        mime: action.payload.mime ?? null,
        size: action.payload.size ?? null,
        createdAt: new Date().toISOString(),
      }
      return { ...state, attachments: [...state.attachments, attachment] }
    }

    case 'REMOVE_ATTACHMENT': {
      return {
        ...state,
        attachments: state.attachments.filter(
          (attachment) => attachment.id !== action.payload.id,
        ),
      }
    }

    case 'ADD_LIST': {
      const rawName = action.payload.name.trim()
      if (!rawName) return state
      const parsed = splitIcon(rawName)
      const name = parsed.name || rawName
      const now = new Date().toISOString()
      const shouldDefault = state.lists.length === 0 || action.payload.isDefault === true
      const list: TodoList = {
        id: action.payload.id ?? uid(),
        name,
        icon: parsed.icon || action.payload.icon?.trim() || DEFAULT_ICON,
        color: normalizeColor(action.payload.color ?? 'blue'),
        isDefault: shouldDefault,
        groupId:
          typeof action.payload.groupId === 'string' &&
          state.groups.some((group) => group.id === action.payload.groupId)
            ? action.payload.groupId
            : null,
        sortOrder: 'position',
        sortDirection: 'asc',
        showCompleted: true,
        createdAt: now,
        updatedAt: now,
      }
      const lists = shouldDefault
        ? [...state.lists.map((item) => ({ ...item, isDefault: false })), list]
        : [...state.lists, list]
      return { ...state, lists }
    }

    case 'UPDATE_LIST': {
      const existing = state.lists.find((list) => list.id === action.payload.id)
      if (!existing) return state
      const now = new Date().toISOString()
      const patch = { ...action.payload.patch }
      if (patch.name !== undefined) {
        const raw = patch.name.trim()
        if (raw) {
          const parsed = splitIcon(raw)
          patch.name = parsed.name || raw
          if (parsed.icon) patch.icon = parsed.icon
        } else {
          delete patch.name
        }
      }
      if (patch.icon !== undefined) {
        const icon = patch.icon.trim()
        if (icon) patch.icon = icon
        else delete patch.icon
      }
      if (patch.color !== undefined && !THEME_ORDER.includes(patch.color)) delete patch.color
      if (patch.sortOrder !== undefined && !SORT_ORDERS.includes(patch.sortOrder)) {
        delete patch.sortOrder
      }
      if (patch.sortDirection !== undefined) {
        patch.sortDirection = patch.sortDirection === 'desc' ? 'desc' : 'asc'
      }
      if (patch.groupId !== undefined) {
        if (
          patch.groupId !== null &&
          !state.groups.some((group) => group.id === patch.groupId)
        ) {
          patch.groupId = null
        }
      }
      let lists = state.lists.map((list) => {
        if (list.id !== existing.id) return list
        return { ...list, ...patch, isDefault: existing.isDefault || patch.isDefault === true, updatedAt: now }
      })
      if (patch.isDefault === true) {
        lists = lists.map((list) => ({ ...list, isDefault: list.id === existing.id }))
      }
      return { ...state, lists }
    }

    case 'DELETE_LIST': {
      const list = state.lists.find((item) => item.id === action.payload.id)
      if (!list) return state
      const deleteTasks = action.payload.deleteTasks !== false
      const now = new Date().toISOString()
      let lists = state.lists.filter((item) => item.id !== action.payload.id)
      const inList = state.tasks.filter((task) => task.listId === list.id)
      const removedTaskIds = new Set<string>()
      const movedTasks: Task[] = []

      if (deleteTasks) {
        for (const task of inList) removedTaskIds.add(task.id)
      } else {
        for (const task of inList) {
          if (task.completedAt) removedTaskIds.add(task.id)
          else movedTasks.push(task)
        }
        if (movedTasks.length > 0) {
          let fallback = lists.find((item) => item.isDefault) ?? lists[0]
          if (!fallback) {
            fallback = makeDefaultList(now)
            lists = [fallback]
          }
          let tasksWithoutDeleted = state.tasks.filter((task) => !removedTaskIds.has(task.id))
          let nextPos = nextBottomPosition(
            tasksWithoutDeleted.filter((task) => task.listId === fallback.id),
            fallback.id,
          )
          const movedById = new Map<string, Task>()
          for (const task of movedTasks) {
            movedById.set(task.id, {
              ...task,
              listId: fallback.id,
              position: nextPos,
              updatedAt: now,
            })
            nextPos += 1
          }
          for (const id of removedTaskIds) movedById.delete(id)
          state = {
            ...state,
            tasks: tasksWithoutDeleted.map((task) => movedById.get(task.id) ?? task),
          }
        }
      }

      let tasks = state.tasks.filter((task) => !removedTaskIds.has(task.id))
      let steps = state.steps.filter((step) => !removedTaskIds.has(step.taskId))
      let attachments = state.attachments.filter(
        (attachment) => !removedTaskIds.has(attachment.taskId),
      )
      for (const moved of movedTasks) {
        const updated = state.tasks.find((task) => task.id === moved.id)
        if (updated) tasks = tasks.map((task) => (task.id === moved.id ? updated : task))
      }

      if (lists.length === 0) {
        const created = makeDefaultList(now)
        lists = [created]
      } else {
        const defaultId = list.isDefault
          ? lists[0].id
          : (lists.find((item) => item.isDefault)?.id ?? lists[0].id)
        lists = lists.map((item) => ({ ...item, isDefault: item.id === defaultId }))
      }
      return { ...state, lists, tasks, steps, attachments }
    }

    case 'MOVE_LISTS': {
      const hidden = state.hiddenSidebarItems
      const isVisibleUserList = (list: TodoList) =>
        !list.isDefault && !hidden.includes(`list:${list.id}`)
      const defaults = state.lists.filter((list) => list.isDefault)
      const visibleUsers = state.lists.filter(isVisibleUserList)
      const hiddenUsers = state.lists.filter(
        (list) => !list.isDefault && hidden.includes(`list:${list.id}`),
      )
      const visibleById = new Map(visibleUsers.map((list) => [list.id, list]))
      const ordered: TodoList[] = []
      for (const id of action.payload.orderedIds) {
        const list = visibleById.get(id)
        if (list && !ordered.includes(list)) ordered.push(list)
      }
      for (const list of visibleUsers) {
        if (!ordered.includes(list)) ordered.push(list)
      }
      return { ...state, lists: [...defaults, ...ordered, ...hiddenUsers] }
    }

    case 'ADD_GROUP': {
      const name = action.payload.name.trim()
      if (!name) return state
      const now = new Date().toISOString()
      const group: ListGroup = {
        id: action.payload.id ?? uid(),
        name,
        collapsed: false,
        createdAt: now,
        updatedAt: now,
      }
      return { ...state, groups: [...state.groups, group] }
    }

    case 'UPDATE_GROUP': {
      const existing = state.groups.find((group) => group.id === action.payload.id)
      if (!existing) return state
      const now = new Date().toISOString()
      const patch = { ...action.payload.patch }
      if (patch.name !== undefined) {
        const name = patch.name.trim()
        if (name) patch.name = name
        else delete patch.name
      }
      return {
        ...state,
        groups: state.groups.map((group) =>
          group.id === existing.id ? { ...group, ...patch, updatedAt: now } : group,
        ),
      }
    }

    case 'DELETE_GROUP': {
      if (!state.groups.some((group) => group.id === action.payload.id)) return state
      const now = new Date().toISOString()
      return {
        ...state,
        groups: state.groups.filter((group) => group.id !== action.payload.id),
        lists: state.lists.map((list) =>
          list.groupId === action.payload.id
            ? { ...list, groupId: null, updatedAt: now }
            : list,
        ),
      }
    }

    case 'SET_APPEARANCE': {
      return { ...state, appearance: normalizeAppearance(action.payload.appearance) }
    }

    case 'SET_MY_DAY_COLOR': {
      return { ...state, myDayColor: normalizeColor(action.payload.color) }
    }

    case 'SET_SIDEBAR_VISIBLE': {
      const hidden = new Set(state.hiddenSidebarItems)
      if (action.payload.visible) hidden.delete(action.payload.token)
      else hidden.add(action.payload.token)
      return { ...state, hiddenSidebarItems: Array.from(hidden).sort() }
    }

    case 'IMPORT_STATE':
      return normalizeState(action.payload)

    default:
      return state
  }
}

function restoreTasks(
  state: AppState,
  tasks: Task[],
  steps: Step[],
  attachments: Attachment[],
): AppState {
  const restored = tasks.filter(
    (task) =>
      !state.tasks.some((item) => item.id === task.id) &&
      state.lists.some((list) => list.id === task.listId),
  )
  if (restored.length === 0) return state
  const restoredIds = new Set(restored.map((task) => task.id))
  return {
    ...state,
    tasks: [...restored, ...state.tasks],
    steps: [
      ...state.steps.filter((step) => !restoredIds.has(step.taskId)),
      ...steps.filter((step) => restoredIds.has(step.taskId)),
    ],
    attachments: [
      ...state.attachments.filter((attachment) => !restoredIds.has(attachment.taskId)),
      ...attachments.filter((attachment) => restoredIds.has(attachment.taskId)),
    ],
  }
}

export function parseListDraft(rawName: string, chosenIcon: string): { name: string; icon: string } {
  const parsed = splitIcon(rawName)
  return {
    name: parsed.name.trim(),
    icon: parsed.icon || chosenIcon.trim() || DEFAULT_ICON,
  }
}

export function listColorFallback(index: number): ThemeColor {
  return THEME_ORDER[index % THEME_ORDER.length]
}

export function themeForColor(color: ThemeColor) {
  return THEMES[color] ?? THEMES.blue
}

export const DEFAULT_SMART_SELECTION = smartSelection('myDay')
