export type ThemeColor =
  | 'blue'
  | 'purple'
  | 'green'
  | 'red'
  | 'orange'
  | 'yellow'
  | 'teal'
  | 'pink'
  | 'brown'
  | 'gray'

export interface ThemeInfo {
  label: string
  accent: string
  accentStrong: string
  soft: string
  gradient: string
  glow: string
}

export const THEME_ORDER: ThemeColor[] = [
  'blue',
  'purple',
  'green',
  'red',
  'orange',
  'yellow',
  'teal',
  'pink',
  'brown',
  'gray',
]

export const THEMES: Record<ThemeColor, ThemeInfo> = {
  blue: {
    label: '蓝色',
    accent: '#0b6ef3',
    accentStrong: '#0757c7',
    soft: '#e7f0ff',
    gradient: 'linear-gradient(135deg, #123b8f 0%, #1464dc 50%, #58aaff 100%)',
    glow: 'rgba(20, 100, 220, .18)',
  },
  purple: {
    label: '紫色',
    accent: '#7c3aed',
    accentStrong: '#5b21b6',
    soft: '#f1e9ff',
    gradient: 'linear-gradient(135deg, #3c1c7a 0%, #6d28d9 50%, #b993ff 100%)',
    glow: 'rgba(109, 40, 217, .18)',
  },
  green: {
    label: '绿色',
    accent: '#0c8e5a',
    accentStrong: '#086b43',
    soft: '#e3f7ee',
    gradient: 'linear-gradient(135deg, #0d4d36 0%, #0c8e5a 50%, #6bd8a6 100%)',
    glow: 'rgba(12, 142, 90, .18)',
  },
  red: {
    label: '红色',
    accent: '#dc3b3b',
    accentStrong: '#b32626',
    soft: '#ffe9e9',
    gradient: 'linear-gradient(135deg, #7c1d22 0%, #d13c3c 50%, #ff9485 100%)',
    glow: 'rgba(209, 60, 60, .18)',
  },
  orange: {
    label: '橙色',
    accent: '#e57418',
    accentStrong: '#b85808',
    soft: '#fff0e1',
    gradient: 'linear-gradient(135deg, #8b3e06 0%, #ea7317 50%, #ffc27d 100%)',
    glow: 'rgba(234, 115, 23, .18)',
  },
  yellow: {
    label: '黄色',
    accent: '#c99506',
    accentStrong: '#9c7100',
    soft: '#fff7dc',
    gradient: 'linear-gradient(135deg, #7d5a00 0%, #d9a312 50%, #ffe38e 100%)',
    glow: 'rgba(217, 163, 18, .2)',
  },
  teal: {
    label: '青色',
    accent: '#0f8c94',
    accentStrong: '#0b6b72',
    soft: '#e2f6f7',
    gradient: 'linear-gradient(135deg, #08484f 0%, #0f8c94 50%, #76dce2 100%)',
    glow: 'rgba(15, 140, 148, .18)',
  },
  pink: {
    label: '粉色',
    accent: '#d6428c',
    accentStrong: '#a82a6a',
    soft: '#ffe7f2',
    gradient: 'linear-gradient(135deg, #7d1a4d 0%, #d6428c 50%, #ffa5cc 100%)',
    glow: 'rgba(214, 66, 140, .18)',
  },
  brown: {
    label: '棕色',
    accent: '#8a6546',
    accentStrong: '#6b4b30',
    soft: '#f5ede5',
    gradient: 'linear-gradient(135deg, #4f3521 0%, #8a6546 50%, #d3b08c 100%)',
    glow: 'rgba(138, 101, 70, .18)',
  },
  gray: {
    label: '灰色',
    accent: '#6b7280',
    accentStrong: '#4b5563',
    soft: '#eef0f3',
    gradient: 'linear-gradient(135deg, #343a46 0%, #6b7280 50%, #b9c0cb 100%)',
    glow: 'rgba(107, 114, 128, .18)',
  },
}

export type SmartView = 'myDay' | 'important' | 'planned' | 'all' | 'completed'

export interface SmartItem {
  key: SmartView
  label: string
}

export const SMART_VIEWS: SmartItem[] = [
  { key: 'myDay', label: '我的一天' },
  { key: 'important', label: '重要' },
  { key: 'planned', label: '已计划' },
  { key: 'all', label: '全部' },
  { key: 'completed', label: '已完成' },
]

export type RecurrenceType = 'none' | 'daily' | 'weekly' | 'monthly' | 'yearly'

export interface Recurrence {
  type: RecurrenceType
  interval: number
}

export interface TodoList {
  id: string
  name: string
  icon: string
  color: ThemeColor
  createdAt: string
  updatedAt: string
}

export interface Task {
  id: string
  listId: string
  title: string
  notes: string
  completedAt: string | null
  dueDate: string | null
  reminderAt: string | null
  important: boolean
  recurrence: Recurrence
  myDayDate: string | null
  position: number
  createdAt: string
  updatedAt: string
}

export interface Step {
  id: string
  taskId: string
  title: string
  completed: boolean
  position: number
  createdAt: string
}

export interface AppState {
  version: 1
  lists: TodoList[]
  tasks: Task[]
  steps: Step[]
}

export const DEFAULT_ICON = '📋'

export const ICON_PRESETS = [
  '📋',
  '📁',
  '💼',
  '📚',
  '🏠',
  '🛒',
  '📅',
  '🎯',
  '💡',
  '✈️',
  '🏃',
  '❤️',
  '🎉',
  '🌱',
  '🎵',
  '🍳',
]

export function uid(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID()
  }
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`
}
