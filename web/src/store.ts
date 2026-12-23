import { dateKey, nextRecurringTask, smartSelection, splitIcon } from './logic'
import {
  DEFAULT_ICON,
  THEMES,
  THEME_ORDER,
  uid,
  type AppState,
  type Recurrence,
  type Step,
  type Task,
  type ThemeColor,
  type TodoList,
} from './types'

export const STORAGE_KEY = 'todo-web-state-v1'

export function createInitialState(): AppState {
  const now = new Date().toISOString()
  const list: TodoList = {
    id: uid(),
    name: '任务',
    icon: DEFAULT_ICON,
    color: 'blue',
    createdAt: now,
    updatedAt: now,
  }
  return { version: 1, lists: [list], tasks: [], steps: [] }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null
}

function normalizeRecurrence(raw: unknown): Recurrence {
  if (!isRecord(raw)) return { type: 'none', interval: 1 }
  const allowed = ['none', 'daily', 'weekly', 'monthly', 'yearly']
  const type = typeof raw.type === 'string' && allowed.includes(raw.type) ? raw.type : 'none'
  const interval =
    typeof raw.interval === 'number' && Number.isFinite(raw.interval)
      ? Math.max(1, Math.floor(raw.interval))
      : 1
  return { type: type as Recurrence['type'], interval }
}

function normalizeColor(raw: unknown): ThemeColor {
  return typeof raw === 'string' && THEME_ORDER.includes(raw as ThemeColor)
    ? (raw as ThemeColor)
    : 'blue'
}

export function normalizeState(raw: unknown): AppState {
  if (!isRecord(raw) || !Array.isArray(raw.lists)) return createInitialState()
  const now = new Date().toISOString()
  const lists: TodoList[] = []
  const listIds = new Set<string>()
  const rawLists = raw.lists
  for (const item of rawLists) {
    if (!isRecord(item) || typeof item.id !== 'string' || typeof item.name !== 'string') continue
    if (listIds.has(item.id)) continue
    if (!item.name.trim()) continue
    const list: TodoList = {
      id: item.id,
      name: item.name.trim(),
      icon: typeof item.icon === 'string' && item.icon.trim() ? item.icon.trim() : DEFAULT_ICON,
      color: normalizeColor(item.color),
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
      updatedAt: typeof item.updatedAt === 'string' ? item.updatedAt : now,
    }
    listIds.add(list.id)
    lists.push(list)
  }
  if (lists.length === 0) return createInitialState()

  const tasks: Task[] = []
  const taskIds = new Set<string>()
  const rawTasks = Array.isArray(raw.tasks) ? raw.tasks : []
  for (const item of rawTasks) {
    if (!isRecord(item) || typeof item.id !== 'string' || typeof item.title !== 'string') continue
    if (typeof item.listId !== 'string' || !listIds.has(item.listId) || taskIds.has(item.id)) continue
    const task: Task = {
      id: item.id,
      listId: item.listId,
      title: item.title.trim() || '未命名任务',
      notes: typeof item.notes === 'string' ? item.notes : '',
      completedAt: typeof item.completedAt === 'string' ? item.completedAt : null,
      dueDate: typeof item.dueDate === 'string' && item.dueDate ? item.dueDate : null,
      reminderAt: typeof item.reminderAt === 'string' && item.reminderAt ? item.reminderAt : null,
      important: item.important === true,
      recurrence: normalizeRecurrence(item.recurrence),
      myDayDate: typeof item.myDayDate === 'string' && item.myDayDate ? item.myDayDate : null,
      position:
        typeof item.position === 'number' && Number.isFinite(item.position) ? item.position : 0,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
      updatedAt: typeof item.updatedAt === 'string' ? item.updatedAt : now,
    }
    taskIds.add(task.id)
    tasks.push(task)
  }

  const steps: Step[] = []
  const rawSteps = Array.isArray(raw.steps) ? raw.steps : []
  const stepIds = new Set<string>()
  for (const item of rawSteps) {
    if (
      !isRecord(item) ||
      typeof item.id !== 'string' ||
      typeof item.taskId !== 'string' ||
      typeof item.title !== 'string'
    ) {
      continue
    }
    if (!taskIds.has(item.taskId) || stepIds.has(item.id) || !item.title.trim()) continue
    const step: Step = {
      id: item.id,
      taskId: item.taskId,
      title: item.title.trim(),
      completed: item.completed === true,
      position:
        typeof item.position === 'number' && Number.isFinite(item.position) ? item.position : 0,
      createdAt: typeof item.createdAt === 'string' ? item.createdAt : now,
    }
    stepIds.add(step.id)
    steps.push(step)
  }

  return { version: 1, lists, tasks, steps }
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
      }
    }
  | { type: 'DELETE_TASK'; payload: { id: string } }
  | { type: 'RESTORE_TASK'; payload: { task: Task; steps: Step[] } }
  | { type: 'TOGGLE_COMPLETE'; payload: { id: string; today?: string; now?: string } }
  | { type: 'TOGGLE_MY_DAY'; payload: { id: string; date: string } }
  | { type: 'MOVE_TASK'; payload: { id: string; listId: string } }
  | { type: 'ADD_STEP'; payload: { taskId: string; title: string } }
  | { type: 'TOGGLE_STEP'; payload: { id: string } }
  | { type: 'UPDATE_STEP'; payload: { id: string; title: string } }
  | { type: 'DELETE_STEP'; payload: { id: string } }
  | { type: 'ADD_LIST'; payload: { id?: string; name: string; icon: string; color: ThemeColor } }
  | {
      type: 'UPDATE_LIST'
      payload: { id: string; patch: Partial<Pick<TodoList, 'name' | 'icon' | 'color'>> }
    }
  | { type: 'DELETE_LIST'; payload: { id: string } }
  | { type: 'IMPORT_STATE'; payload: AppState }

function nextTopPosition(tasks: Task[], listId: string): number {
  const positions = tasks.filter((task) => task.listId === listId).map((task) => task.position)
  return (positions.length ? Math.min(...positions) : 0) - 1
}

export function todoReducer(state: AppState, action: TodoAction): AppState {
  switch (action.type) {
    case 'ADD_TASK': {
      const title = action.payload.title.trim()
      if (!title) return state
      const list = state.lists.find((item) => item.id === action.payload.listId)
      if (!list) return state
      const now = new Date().toISOString()
      const task: Task = {
        id: uid(),
        listId: list.id,
        title,
        notes: '',
        completedAt: null,
        dueDate: null,
        reminderAt: null,
        important: false,
        recurrence: { type: 'none', interval: 1 },
        myDayDate: action.payload.addToMyDay
          ? (action.payload.myDayDate ?? dateKey())
          : null,
        position: nextTopPosition(state.tasks, list.id),
        createdAt: now,
        updatedAt: now,
      }
      return { ...state, tasks: [task, ...state.tasks] }
    }

    case 'UPDATE_TASK': {
      const exists = state.tasks.some((task) => task.id === action.payload.id)
      if (!exists) return state
      const now = new Date().toISOString()
      return {
        ...state,
        tasks: state.tasks.map((task) => {
          if (task.id !== action.payload.id) return task
          const patch = { ...action.payload.patch }
          if (patch.title !== undefined) {
            patch.title = patch.title.trim() || task.title
          }
          return { ...task, ...patch, updatedAt: now }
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
      }
    }

    case 'RESTORE_TASK': {
      const { task, steps } = action.payload
      if (state.tasks.some((item) => item.id === task.id)) return state
      if (!state.lists.some((list) => list.id === task.listId)) return state
      return {
        ...state,
        tasks: [task, ...state.tasks],
        steps: [
          ...state.steps.filter((step) => step.taskId !== task.id),
          ...steps.filter((step) => step.taskId === task.id),
        ],
      }
    }

    case 'TOGGLE_COMPLETE': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing) return state
      const now = action.payload.now ?? new Date().toISOString()
      const today = action.payload.today ?? dateKey()
      if (existing.completedAt) {
        return {
          ...state,
          tasks: state.tasks.map((task) =>
            task.id === existing.id
              ? { ...task, completedAt: null, updatedAt: now }
              : task,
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
      nextTask.position = nextTopPosition(state.tasks, existing.listId)
      return {
        ...state,
        tasks: [
          nextTask,
          ...state.tasks.map((task) => (task.id === existing.id ? completedTask : task)),
        ],
        steps: [...state.steps, ...clonedSteps],
      }
    }

    case 'TOGGLE_MY_DAY': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing) return state
      const nextDate = existing.myDayDate === action.payload.date ? null : action.payload.date
      return {
        ...state,
        tasks: state.tasks.map((task) =>
          task.id === existing.id
            ? { ...task, myDayDate: nextDate, updatedAt: new Date().toISOString() }
            : task,
        ),
      }
    }

    case 'MOVE_TASK': {
      const existing = state.tasks.find((task) => task.id === action.payload.id)
      if (!existing || !state.lists.some((list) => list.id === action.payload.listId)) return state
      if (existing.listId === action.payload.listId) return state
      const now = new Date().toISOString()
      return {
        ...state,
        tasks: state.tasks.map((task) =>
          task.id === existing.id
            ? {
                ...task,
                listId: action.payload.listId,
                position: nextTopPosition(state.tasks, action.payload.listId),
                updatedAt: now,
              }
            : task,
        ),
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

    case 'ADD_LIST': {
      const trimmed = action.payload.name.trim()
      if (!trimmed) return state
      const now = new Date().toISOString()
      const list: TodoList = {
        id: action.payload.id ?? uid(),
        name: trimmed,
        icon: action.payload.icon.trim() || DEFAULT_ICON,
        color: action.payload.color,
        createdAt: now,
        updatedAt: now,
      }
      return { ...state, lists: [...state.lists, list] }
    }

    case 'UPDATE_LIST': {
      const exists = state.lists.some((list) => list.id === action.payload.id)
      if (!exists) return state
      const now = new Date().toISOString()
      return {
        ...state,
        lists: state.lists.map((list) => {
          if (list.id !== action.payload.id) return list
          const patch = { ...action.payload.patch }
          if (patch.name !== undefined) {
            patch.name = patch.name.trim() || list.name
          }
          if (patch.icon !== undefined) {
            patch.icon = patch.icon.trim() || list.icon
          }
          return { ...list, ...patch, updatedAt: now }
        }),
      }
    }

    case 'DELETE_LIST': {
      if (state.lists.length <= 1) return state
      if (!state.lists.some((list) => list.id === action.payload.id)) return state
      const removedTaskIds = new Set(
        state.tasks.filter((task) => task.listId === action.payload.id).map((task) => task.id),
      )
      return {
        ...state,
        lists: state.lists.filter((list) => list.id !== action.payload.id),
        tasks: state.tasks.filter((task) => task.listId !== action.payload.id),
        steps: state.steps.filter((step) => !removedTaskIds.has(step.taskId)),
      }
    }

    case 'IMPORT_STATE':
      return normalizeState(action.payload)

    default:
      return state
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

// 保留给默认列表的智能计数调用方，避免遗漏新的选择键
export const DEFAULT_SMART_SELECTION = smartSelection('myDay')
