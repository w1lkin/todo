import { describe, expect, it } from 'vitest'
import {
  dateKey,
  nextDueDate,
  parseSelection,
  splitIcon,
  visibleTasksFor,
} from './logic'
import { createInitialState, normalizeState, todoReducer, type TodoAction } from './store'
import type { AppState, Task } from './types'

function run(state: AppState, action: TodoAction): AppState {
  return todoReducer(state, action)
}

function taskIn(state: AppState): Task {
  return state.tasks[0]
}

describe('splitIcon', () => {
  it('splits leading emoji from list names', () => {
    expect(splitIcon('📁 工作')).toEqual({ icon: '📁', name: '工作' })
    expect(splitIcon('📁工作')).toEqual({ icon: '📁', name: '工作' })
    expect(splitIcon('👨‍👩‍👧 家庭')).toEqual({ icon: '👨‍👩‍👧', name: '家庭' })
    expect(splitIcon('  ✅  完成  ')).toEqual({ icon: '✅', name: '完成' })
  })

  it('keeps plain and emoji-only names unchanged', () => {
    expect(splitIcon('工作')).toEqual({ icon: '', name: '工作' })
    expect(splitIcon('🎉')).toEqual({ icon: '', name: '🎉' })
    expect(splitIcon('   ')).toEqual({ icon: '', name: '' })
  })
})

describe('recurrence', () => {
  it('returns next date strictly after today', () => {
    expect(nextDueDate('2026-12-20', { type: 'daily', interval: 1 }, '2026-12-23')).toBe(
      '2026-12-24',
    )
    expect(nextDueDate('2026-12-20', { type: 'weekly', interval: 1 }, '2026-12-23')).toBe(
      '2026-12-27',
    )
    expect(nextDueDate('2026-01-31', { type: 'monthly', interval: 1 }, '2026-02-01')).toBe(
      '2026-02-28',
    )
    expect(nextDueDate('2024-02-29', { type: 'yearly', interval: 1 }, '2025-03-01')).toBe(
      '2026-02-28',
    )
  })
})

describe('todoReducer', () => {
  it('adds tasks at the top of a list and supports my day', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, {
      type: 'ADD_TASK',
      payload: { title: '第一条', listId, addToMyDay: true, myDayDate: '2026-12-23' },
    })
    state = run(state, { type: 'ADD_TASK', payload: { title: '第二条', listId } })
    expect(state.tasks.map((task) => task.title)).toEqual(['第二条', '第一条'])
    expect(state.tasks[1].myDayDate).toBe('2026-12-23')
    expect(state.tasks[0].myDayDate).toBeNull()
    expect(state.tasks[0].position).toBeLessThan(state.tasks[1].position)
  })

  it('creates the next recurring instance and resets copied steps', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, { type: 'ADD_TASK', payload: { title: '每天喝水', listId } })
    const id = taskIn(state).id
    state = run(state, {
      type: 'UPDATE_TASK',
      payload: {
        id,
        patch: { dueDate: '2026-12-23', recurrence: { type: 'daily', interval: 1 } },
      },
    })
    state = run(state, { type: 'ADD_STEP', payload: { taskId: id, title: '上午一杯' } })
    state = run(state, { type: 'TOGGLE_STEP', payload: { id: state.steps[0].id } })
    state = run(state, {
      type: 'TOGGLE_COMPLETE',
      payload: { id, today: '2026-12-23', now: '2026-12-23T09:00:00.000Z' },
    })
    expect(state.tasks).toHaveLength(2)
    const completed = state.tasks.find((task) => task.id === id)
    const next = state.tasks.find((task) => task.id !== id)!
    expect(completed?.completedAt).toBe('2026-12-23T09:00:00.000Z')
    expect(next.completedAt).toBeNull()
    expect(next.dueDate).toBe('2026-12-24')
    expect(next.myDayDate).toBeNull()
    expect(state.steps).toHaveLength(2)
    const nextSteps = state.steps.filter((step) => step.taskId === next.id)
    expect(nextSteps).toHaveLength(1)
    expect(nextSteps[0].completed).toBe(false)
  })

  it('moves tasks between lists and removes list data on delete', () => {
    let state = createInitialState()
    const firstListId = state.lists[0].id
    state = run(state, {
      type: 'ADD_LIST',
      payload: { id: 'list-2', name: '工作', icon: '💼', color: 'green' },
    })
    state = run(state, { type: 'ADD_TASK', payload: { title: '任务', listId: firstListId } })
    const taskId = taskIn(state).id
    state = run(state, { type: 'ADD_STEP', payload: { taskId, title: '步骤' } })
    state = run(state, { type: 'MOVE_TASK', payload: { id: taskId, listId: 'list-2' } })
    expect(taskIn(state).listId).toBe('list-2')

    state = run(state, { type: 'DELETE_LIST', payload: { id: 'list-2' } })
    expect(state.lists.map((list) => list.id)).toEqual([firstListId])
    expect(state.tasks).toHaveLength(0)
    expect(state.steps).toHaveLength(0)

    state = run(state, { type: 'DELETE_LIST', payload: { id: firstListId } })
    expect(state.lists).toHaveLength(1)
  })

  it('restores a deleted task with its steps', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, { type: 'ADD_TASK', payload: { title: '可撤销', listId } })
    const task = taskIn(state)
    state = run(state, { type: 'ADD_STEP', payload: { taskId: task.id, title: '子步骤' } })
    const steps = [...state.steps]
    state = run(state, { type: 'DELETE_TASK', payload: { id: task.id } })
    expect(state.tasks).toHaveLength(0)
    state = run(state, { type: 'RESTORE_TASK', payload: { task, steps } })
    expect(state.tasks).toHaveLength(1)
    expect(state.steps).toHaveLength(1)
  })
})

describe('selectors', () => {
  it('filters by list, search, my day and completion', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, {
      type: 'ADD_TASK',
      payload: { title: 'Alpha 任务', listId, addToMyDay: true, myDayDate: '2026-12-23' },
    })
    const alpha = taskIn(state)
    state = run(state, {
      type: 'UPDATE_TASK',
      payload: { id: alpha.id, patch: { notes: '包含 beta 备注', dueDate: '2026-12-23' } },
    })
    state = run(state, { type: 'ADD_TASK', payload: { title: '普通任务', listId } })

    const myDay = visibleTasksFor(state, 'smart:myDay', '2026-12-23', '')
    expect(myDay.active.map((task) => task.title)).toEqual(['Alpha 任务'])
    const search = visibleTasksFor(state, 'smart:all', '2026-12-23', 'beta')
    expect(search.isSearch).toBe(true)
    expect(search.active.map((task) => task.title)).toEqual(['Alpha 任务'])
    expect(parseSelection(`list:${listId}`)).toEqual({ kind: 'list', listId })
  })

  it('normalizes malformed backup data safely', () => {
    expect(normalizeState(null).lists).toHaveLength(1)
    const normalized = normalizeState({
      lists: [{ id: 'l1', name: '工作', icon: '📁', color: 'green' }],
      tasks: [
        { id: 't1', listId: 'l1', title: '任务', recurrence: { type: 'daily', interval: 2 } },
        { id: 't2', listId: 'missing', title: '孤立任务' },
      ],
      steps: [{ id: 's1', taskId: 't1', title: '步骤' }, { id: 's2', taskId: 't2', title: '孤立步骤' }],
    })
    expect(normalized.lists).toHaveLength(1)
    expect(normalized.tasks).toHaveLength(1)
    expect(normalized.tasks[0].recurrence).toEqual({ type: 'daily', interval: 2 })
    expect(normalized.steps).toHaveLength(1)
  })

  it('computes local date key without UTC drift', () => {
    expect(dateKey(new Date(2026, 11, 23, 23, 30))).toBe('2026-12-23')
  })
})
