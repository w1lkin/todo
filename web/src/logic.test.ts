import { describe, expect, it } from 'vitest'
import {
  allTags,
  buildTaskView,
  dateKey,
  dateTimeInputValue,
  eveningReminder,
  isWorkdays,
  listIncompleteCounts,
  nextDueDate,
  nextMondayMorning,
  parseCustomIconInput,
  parseSelection,
  plannedGroupsFor,
  recurrenceLabel,
  smartSelection,
  sortTasksForList,
  splitIcon,
  tagsIn,
  tomorrowMorning,
  visibleSmartViews,
  visibleTasksFor,
} from './logic'
import { createInitialState, normalizeState, todoReducer, type TodoAction } from './store'
import { DEFAULT_HIDDEN_SIDEBAR_ITEMS, type AppState, type Task } from './types'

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

  it('respects weekly daysOfWeek and intervals like the Swift RecurrenceService', () => {
    // 2026-12-21 是周一；规则为每周三、周五，今天为周三 → 下一次是周五 12-25
    expect(
      nextDueDate('2026-12-21', { type: 'weekly', interval: 1, daysOfWeek: [3, 5] }, '2026-12-23'),
    ).toBe('2026-12-25')
    // 每 2 周：本周已过，下一次在第 2 周的周三 2027-01-06
    expect(
      nextDueDate('2026-12-21', { type: 'weekly', interval: 2, daysOfWeek: [3] }, '2026-12-23'),
    ).toBe('2027-01-06')
  })

  it('labels workdays and custom intervals', () => {
    const workdays = { type: 'weekly' as const, interval: 1, daysOfWeek: [1, 2, 3, 4, 5] }
    expect(isWorkdays(workdays)).toBe(true)
    expect(recurrenceLabel(workdays)).toBe('工作日')
    expect(recurrenceLabel({ type: 'weekly', interval: 1, daysOfWeek: [] })).toBe('每周')
    expect(recurrenceLabel({ type: 'weekly', interval: 2, daysOfWeek: [1, 2] })).toBe('每 2 周')
  })

  it('computes reminder quick options matching the reference', () => {
    const afternoon = new Date(2026, 11, 23, 14, 55)
    expect(dateTimeInputValue(eveningReminder(afternoon))).toBe('2026-12-23T18:00')
    const night = new Date(2026, 11, 23, 19, 20)
    expect(dateTimeInputValue(eveningReminder(night))).toBe('2026-12-23T20:00')
    expect(dateTimeInputValue(tomorrowMorning(afternoon))).toBe('2026-12-24T09:00')
    expect(dateTimeInputValue(nextMondayMorning(afternoon))).toBe('2026-12-28T09:00')
  })
})

describe('todoReducer', () => {
  it('adds tasks at the bottom of a list and supports my day', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, {
      type: 'ADD_TASK',
      payload: { title: '第一条', listId, addToMyDay: true, myDayDate: '2026-12-23' },
    })
    state = run(state, { type: 'ADD_TASK', payload: { title: '第二条', listId } })
    const first = state.tasks.find((task) => task.title === '第一条')!
    const second = state.tasks.find((task) => task.title === '第二条')!
    const list = state.lists.find((item) => item.id === listId)!
    expect(sortTasksForList(state.tasks, list).map((task) => task.title)).toEqual([
      '第一条',
      '第二条',
    ])
    expect(first.myDayDate).toBe('2026-12-23')
    expect(second.myDayDate).toBeNull()
    expect(first.position).toBeLessThan(second.position)
  })

  it('shows new tasks at the bottom for descending lists like macOS', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, { type: 'ADD_LIST', payload: { id: 'desc', name: '降序' } })
    state = run(state, {
      type: 'UPDATE_LIST',
      payload: { id: 'desc', patch: { sortDirection: 'desc' } },
    })
    state = run(state, { type: 'ADD_TASK', payload: { title: '一', listId: 'desc' } })
    state = run(state, { type: 'ADD_TASK', payload: { title: '二', listId: 'desc' } })
    const list = state.lists.find((item) => item.id === 'desc')!
    const ordered = sortTasksForList(
      state.tasks.filter((task) => task.listId === list.id),
      list,
    )
    expect(ordered.map((task) => task.title)).toEqual(['一', '二'])
    expect(listId).not.toBe('desc')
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

  it('reorders my day tasks by the given id order', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    const today = '2026-12-23'
    for (const title of ['A', 'B', 'C']) {
      state = run(state, { type: 'ADD_TASK', payload: { title, listId } })
    }
    const [a, b, c] = state.tasks.map((task) => task.id)
    for (const id of [a, b, c]) {
      state = run(state, { type: 'TOGGLE_MY_DAY', payload: { id, date: today } })
    }
    state = run(state, { type: 'REORDER_MY_DAY', payload: { ids: [c, a, b] } })
    const positions = Object.fromEntries(
      state.tasks.map((task) => [task.id, task.myDayPosition]),
    )
    expect(positions[c]).toBe(0)
    expect(positions[a]).toBe(1)
    expect(positions[b]).toBe(2)
  })

  it('reorders steps by the given id order', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, { type: 'ADD_TASK', payload: { title: '任务', listId } })
    const taskId = state.tasks[0].id
    for (const title of ['步骤1', '步骤2', '步骤3']) {
      state = run(state, { type: 'ADD_STEP', payload: { taskId, title } })
    }
    const stepIds = state.steps.filter((step) => step.taskId === taskId).map((step) => step.id)
    state = run(state, {
      type: 'REORDER_STEPS',
      payload: { taskId, ids: [stepIds[2], stepIds[0], stepIds[1]] },
    })
    const positions = Object.fromEntries(
      state.steps
        .filter((step) => step.taskId === taskId)
        .map((step) => [step.id, step.position]),
    )
    expect(positions[stepIds[2]]).toBe(0)
    expect(positions[stepIds[0]]).toBe(1)
    expect(positions[stepIds[1]]).toBe(2)
  })

  it('automatically adds a task to my day when its due date is today', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, { type: 'ADD_TASK', payload: { title: '今天截止', listId } })
    const taskId = state.tasks[0].id
    state = run(state, {
      type: 'UPDATE_TASK',
      payload: { id: taskId, patch: { dueDate: '2026-12-23' }, today: '2026-12-23' },
    })
    expect(taskIn(state).myDayDate).toBe('2026-12-23')
    const myDay = buildTaskView(state, smartSelection('myDay'), '2026-12-23', '')
    expect(myDay.tasks.map((task) => task.id)).toEqual([taskId])
    expect(myDay.suggestions).toHaveLength(0)

    state = run(state, { type: 'ADD_TASK', payload: { title: '明天截止', listId } })
    const tomorrowId = state.tasks[0].id
    state = run(state, {
      type: 'UPDATE_TASK',
      payload: { id: tomorrowId, patch: { dueDate: '2026-12-24' }, today: '2026-12-23' },
    })
    const tomorrow = state.tasks.find((task) => task.id === tomorrowId)
    expect(tomorrow?.myDayDate).toBeNull()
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

  it('parses tags, groups planned tasks and sorts lists like the macOS app', () => {
    expect(tagsIn('写 #测试 报告 #TODO #测试')).toEqual(['测试', 'todo'])
    expect(parseCustomIconInput('')).toBe('📋')
    expect(parseCustomIconInput('🚀')).toBe('🚀')
    expect(parseCustomIconInput('😀😀😀😀😀')).toBe('😀😀😀😀😀')
    expect(parseCustomIconInput('📁 工作')).toBe('📁')
    expect(parseCustomIconInput('工作')).toBe('')

    let state = createInitialState()
    const listId = state.lists[0].id
    for (const [title, dueDate] of [
      ['过期', '2026-12-22'],
      ['今天', '2026-12-23'],
      ['明天', '2026-12-24'],
      ['本周', '2026-12-27'],
      ['以后', '2027-01-02'],
    ] as const) {
      state = run(state, { type: 'ADD_TASK', payload: { title, listId } })
      const id = state.tasks[0].id
      state = run(state, { type: 'UPDATE_TASK', payload: { id, patch: { dueDate } } })
    }
    const planned = visibleTasksFor(state, 'smart:planned', '2026-12-23', '').active
    const groups = plannedGroupsFor(planned, '2026-12-23')
    expect(groups.map((group) => group.title)).toEqual(['已过期', '今天', '明天', '本周', '以后'])
    expect(groups.map((group) => group.tasks[0].title)).toEqual([
      '过期',
      '今天',
      '明天',
      '本周',
      '以后',
    ])

    const list = { ...state.lists[0], sortOrder: 'due' as const, sortDirection: 'asc' as const }
    const sorted = sortTasksForList(planned, list).map((task) => task.title)
    expect(sorted).toEqual(['过期', '今天', '明天', '本周', '以后'])
    const descending = sortTasksForList(planned, {
      ...list,
      sortDirection: 'desc',
    }).map((task) => task.title)
    expect(descending).toEqual(['以后', '本周', '明天', '今天', '过期'])
  })
})

describe('macOS-aligned list and sidebar operations', () => {
  it('starts with default hidden smart views and toggles visibility', () => {
    let state = createInitialState()
    expect(state.hiddenSidebarItems).toEqual(DEFAULT_HIDDEN_SIDEBAR_ITEMS)
    expect(visibleSmartViews(state).map((item) => item.key)).toEqual(['myDay'])
    state = run(state, {
      type: 'SET_SIDEBAR_VISIBLE',
      payload: { token: 'planned', visible: true },
    })
    expect(visibleSmartViews(state).map((item) => item.key)).toEqual(['myDay', 'planned'])
    state = run(state, {
      type: 'SET_SIDEBAR_VISIBLE',
      payload: { token: 'myDay', visible: false },
    })
    expect(visibleSmartViews(state).map((item) => item.key)).toEqual(['planned'])
  })

  it('deletes lists with macOS confirmation semantics', () => {
    let state = createInitialState()
    const defaultId = state.lists[0].id
    state = run(state, {
      type: 'ADD_LIST',
      payload: { id: 'work', name: '📁 工作' },
    })
    expect(state.lists.find((list) => list.id === 'work')).toMatchObject({
      name: '工作',
      icon: '📁',
      isDefault: false,
    })

    state = run(state, { type: 'ADD_TASK', payload: { title: '未完成', listId: 'work' } })
    const openId = state.tasks[0].id
    state = run(state, { type: 'ADD_TASK', payload: { title: '已完成', listId: 'work' } })
    const doneId = state.tasks[0].id
    state = run(state, { type: 'TOGGLE_COMPLETE', payload: { id: doneId, today: '2026-12-23' } })
    expect(listIncompleteCounts(state)).toMatchObject({ [defaultId]: 0, work: 1 })

    // 仅删除列表：未完成任务移入默认列表，已完成任务连同步骤删除
    state = run(state, { type: 'DELETE_LIST', payload: { id: 'work', deleteTasks: false } })
    expect(state.lists.map((list) => list.id)).toEqual([defaultId])
    expect(state.tasks.map((task) => task.id)).toEqual([openId])
    expect(state.tasks[0].listId).toBe(defaultId)

    // 连同任务一起删除
    state = run(state, { type: 'DELETE_LIST', payload: { id: defaultId, deleteTasks: true } })
    expect(state.lists).toHaveLength(1)
    expect(state.lists[0].isDefault).toBe(true)
    expect(state.lists[0].name).toBe('任务')
    expect(state.tasks).toHaveLength(0)
  })

  it('parses emoji names on rename and keeps default list first when reordering', () => {
    let state = createInitialState()
    const defaultId = state.lists[0].id
    state = run(state, { type: 'ADD_LIST', payload: { id: 'a', name: 'A 列表' } })
    state = run(state, { type: 'ADD_LIST', payload: { id: 'b', name: 'B 列表' } })
    state = run(state, { type: 'ADD_LIST', payload: { id: 'c', name: 'C 列表' } })
    state = run(state, {
      type: 'UPDATE_LIST',
      payload: { id: 'a', patch: { name: '📚 学习' } },
    })
    expect(state.lists.find((list) => list.id === 'a')).toMatchObject({
      name: '学习',
      icon: '📚',
    })
    state = run(state, { type: 'MOVE_LISTS', payload: { orderedIds: ['c', 'a', 'b'] } })
    expect(state.lists.map((list) => list.id)).toEqual([defaultId, 'c', 'a', 'b'])

    state = run(state, { type: 'UPDATE_LIST', payload: { id: 'b', patch: { sortOrder: 'alpha', sortDirection: 'desc', showCompleted: false } } })
    expect(state.lists.find((list) => list.id === 'b')).toMatchObject({
      sortOrder: 'alpha',
      sortDirection: 'desc',
      showCompleted: false,
    })
  })

  it('creates and deletes groups while keeping lists', () => {
    let state = createInitialState()
    state = run(state, { type: 'ADD_LIST', payload: { id: 'work', name: '工作' } })
    state = run(state, { type: 'ADD_GROUP', payload: { id: 'g1', name: '分组' } })
    state = run(state, { type: 'UPDATE_LIST', payload: { id: 'work', patch: { groupId: 'g1' } } })
    state = run(state, { type: 'UPDATE_GROUP', payload: { id: 'g1', patch: { collapsed: true, name: '新分组' } } })
    expect(state.groups[0]).toMatchObject({ name: '新分组', collapsed: true })
    state = run(state, { type: 'DELETE_GROUP', payload: { id: 'g1' } })
    expect(state.groups).toHaveLength(0)
    expect(state.lists.find((list) => list.id === 'work')?.groupId).toBeNull()

    state = run(state, {
      type: 'UPDATE_LIST',
      payload: { id: 'work', patch: { groupId: 'missing' } },
    })
    expect(state.lists.find((list) => list.id === 'work')?.groupId).toBeNull()
  })

  it('searches steps and tags and matches macOS view semantics', () => {
    let state = createInitialState()
    const listId = state.lists[0].id
    state = run(state, {
      type: 'ADD_TASK',
      payload: { title: '写 #测试 报告', listId, addToMyDay: true, myDayDate: '2026-12-23' },
    })
    const report = state.tasks[0]
    state = run(state, {
      type: 'UPDATE_TASK',
      payload: { id: report.id, patch: { dueDate: '2026-12-20', important: true } },
    })
    state = run(state, { type: 'ADD_STEP', payload: { taskId: report.id, title: '核对数据' } })
    state = run(state, { type: 'ADD_TASK', payload: { title: '普通任务', listId } })
    const normal = state.tasks[0]

    expect(allTags(state)).toEqual(['测试'])
    const byStep = buildTaskView(state, smartSelection('all'), '2026-12-23', '核对')
    expect(byStep.tasks.map((task) => task.id)).toEqual([report.id])
    const byTag = buildTaskView(state, smartSelection('all'), '2026-12-23', '', '测试')
    expect(byTag.searched).toBe(true)
    expect(byTag.tasks.map((task) => task.id)).toEqual([report.id])

    // 过期且未加入今天的任务出现在「我的一天」建议中
    const myDay = buildTaskView(state, smartSelection('myDay'), '2026-12-23', '')
    expect(myDay.tasks.map((task) => task.title)).toEqual(['写 #测试 报告'])
    expect(myDay.suggestions).toHaveLength(0)
    const tomorrow = buildTaskView(state, smartSelection('myDay'), '2026-12-24', '')
    expect(tomorrow.tasks).toHaveLength(0)
    expect(tomorrow.suggestions.map((task) => task.id)).toContain(report.id)
    expect(tomorrow.suggestions.map((task) => task.id)).not.toContain(normal.id)

    const listView = buildTaskView(state, `list:${listId}`, '2026-12-23', '')
    expect(listView.tasks.map((task) => task.id)).toEqual([report.id, normal.id])
  })

  it('moves batch tasks to the bottom of the target list and clears my day', () => {
    let state = createInitialState()
    const todo = state.lists[0].id
    state = run(state, { type: 'ADD_LIST', payload: { id: 'target', name: '目标' } })
    state = run(state, { type: 'ADD_TASK', payload: { title: '一', listId: todo, addToMyDay: true, myDayDate: '2026-12-23' } })
    const first = state.tasks[0]
    state = run(state, { type: 'ADD_TASK', payload: { title: '二', listId: todo, addToMyDay: true, myDayDate: '2026-12-23' } })
    const second = state.tasks[0]
    state = run(state, { type: 'MOVE_TASKS', payload: { ids: [second.id, first.id], listId: 'target' } })
    const moved = state.tasks.filter((task) => task.listId === 'target')
    expect(moved.map((task) => task.title)).toEqual(['二', '一'])
    expect(moved.every((task) => task.myDayDate === null && task.myDayPosition === null)).toBe(true)
    expect(moved[0].position).toBeLessThan(moved[1].position)
  })
})
