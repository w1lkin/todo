import { useEffect, useMemo, useReducer, useRef, useState } from 'react'
import Sidebar from './components/Sidebar'
import TaskArea from './components/TaskArea'
import TaskDetail from './components/TaskDetail'
import SettingsDialog from './components/SettingsDialog'
import { ConfirmDialog, PromptDialog } from './components/Dialogs'
import {
  buildTaskView,
  dateKey,
  defaultListFor,
  listDisplayIcon,
  listSelection,
  parseCustomIconInput,
  parseSelection,
  selectionMatchesToken,
  smartSelection,
  stepsForTask,
} from './logic'
import { loadState, normalizeState, saveState, todoReducer } from './store'
import {
  type Appearance,
  type AppState,
  type Attachment,
  type ListGroup,
  type Step,
  type Task,
  type TodoList,
} from './types'

interface UndoSnapshot {
  id: number
  tasks: Task[]
  steps: Step[]
  attachments: Attachment[]
  label: string
}

type ConfirmState =
  | { kind: 'deleteList'; listId: string; listName: string }
  | { kind: 'deleteGroup'; groupId: string; groupName: string }
  | { kind: 'import'; nextState: AppState }

type PromptState =
  | { kind: 'renameGroup'; groupId: string; initial: string }
  | { kind: 'customIcon'; listId: string; initial: string }

export default function App() {
  const [state, dispatch] = useReducer(todoReducer, undefined, loadState)
  const [selection, setSelection] = useState(smartSelection('myDay'))
  const [query, setQuery] = useState('')
  const [tagFilter, setTagFilter] = useState<string | null>(null)
  const [selectedTaskId, setSelectedTaskId] = useState<string | null>(null)
  const [checkedIds, setCheckedIds] = useState<Set<string>>(new Set())
  const [showDetail, setShowDetail] = useState(true)
  const [sidebarOpen, setSidebarOpen] = useState(false)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [confirm, setConfirm] = useState<ConfirmState | null>(null)
  const [prompt, setPrompt] = useState<PromptState | null>(null)
  const [undo, setUndo] = useState<UndoSnapshot | null>(null)
  const [errorMessage, setErrorMessage] = useState<string | null>(null)
  const [focusSearchTick, setFocusSearchTick] = useState(0)
  const [focusAddTick, setFocusAddTick] = useState(0)
  const [newListTick, setNewListTick] = useState(0)
  const undoTimerRef = useRef<number | null>(null)
  const today = dateKey()

  useEffect(() => {
    const checkReminders = () => {
      if (typeof Notification === 'undefined' || Notification.permission !== 'granted') return
      const now = Date.now()
      for (const task of state.tasks) {
        if (task.completedAt || !task.reminderAt) continue
        const at = new Date(task.reminderAt).getTime()
        if (Number.isNaN(at) || at > now || now - at > 5 * 60 * 1000) continue
        const sentKey = `todo-reminder-sent:${task.id}:${task.reminderAt}`
        try {
          if (localStorage.getItem(sentKey)) continue
          localStorage.setItem(sentKey, '1')
        } catch {
          // localStorage 不可用时仍允许提醒
        }
        const notification = new Notification('Todo 提醒', {
          body: task.title || '未命名任务',
          tag: task.id,
        })
        notification.onclick = () => {
          window.focus()
          notification.close()
        }
      }
    }
    checkReminders()
    const timer = window.setInterval(checkReminders, 30_000)
    return () => window.clearInterval(timer)
  }, [state.tasks])

  const searched = query.trim().length > 0 || tagFilter !== null

  const view = useMemo(
    () => buildTaskView(state, selection, today, query, tagFilter),
    [state, selection, today, query, tagFilter],
  )

  useEffect(() => {
    saveState(state)
  }, [state])

  useEffect(() => {
    const root = document.documentElement
    if (state.appearance === 'system') root.removeAttribute('data-theme')
    else root.dataset.theme = state.appearance
  }, [state.appearance])

  useEffect(() => {
    return () => {
      if (undoTimerRef.current !== null) window.clearTimeout(undoTimerRef.current)
    }
  }, [])

  useEffect(() => {
    const parsed = parseSelection(selection)
    if (parsed.kind === 'list' && !state.lists.some((list) => list.id === parsed.listId)) {
      setSelection(smartSelection('myDay'))
      setSelectedTaskId(null)
    }
  }, [selection, state.lists])

  useEffect(() => {
    let changed = false
    const next = new Set<string>()
    for (const id of checkedIds) {
      if (state.tasks.some((task) => task.id === id)) next.add(id)
      else changed = true
    }
    if (changed) setCheckedIds(next)
  }, [state.tasks, checkedIds])

  const visibleIdSet = useMemo(() => {
    const ids = new Set<string>()
    for (const task of view.tasks) ids.add(task.id)
    for (const task of view.completed) ids.add(task.id)
    for (const task of view.searchResults) ids.add(task.id)
    for (const task of view.suggestions) ids.add(task.id)
    for (const group of view.plannedGroups) {
      for (const task of group.tasks) ids.add(task.id)
    }
    return ids
  }, [view])

  useEffect(() => {
    if (selectedTaskId && !visibleIdSet.has(selectedTaskId)) setSelectedTaskId(null)
  }, [selectedTaskId, visibleIdSet])

  const selectedTask = selectedTaskId
    ? state.tasks.find((task) => task.id === selectedTaskId)
    : undefined
  const selectedSteps = useMemo(
    () => (selectedTask ? stepsForTask(state, selectedTask.id) : []),
    [selectedTask, state],
  )
  const selectedAttachments = useMemo(
    () =>
      selectedTask ? state.attachments.filter((item) => item.taskId === selectedTask.id) : [],
    [selectedTask, state.attachments],
  )

  function handleSelect(next: string) {
    setSelection(next)
    setSelectedTaskId(null)
    setCheckedIds(new Set())
    setSidebarOpen(false)
  }

  function handleSelectTask(
    taskId: string,
    event?: { metaKey?: boolean; ctrlKey?: boolean; shiftKey?: boolean },
  ) {
    const multi = !!event && (!!event.metaKey || !!event.ctrlKey || !!event.shiftKey)
    if (multi) {
      const next = new Set(checkedIds)
      if (next.has(taskId)) next.delete(taskId)
      else next.add(taskId)
      setCheckedIds(next)
      if (next.size === 1) setSelectedTaskId([...next][0])
      else if (next.size === 0) setSelectedTaskId(null)
    } else {
      setCheckedIds(new Set([taskId]))
      setSelectedTaskId(taskId)
    }
    setShowDetail(true)
  }

  function handleAddTasks(titles: string[]) {
    const lines = titles
      .flatMap((title) => title.split(/\r?\n/))
      .map((line) => line.trim())
      .filter(Boolean)
    if (lines.length === 0) return
    const parsed = parseSelection(selection)
    const targetListId =
      parsed.kind === 'list' && state.lists.some((list) => list.id === parsed.listId)
        ? parsed.listId
        : defaultListFor(state)?.id
    if (!targetListId) return
    const addToMyDay = parsed.kind === 'smart' && parsed.view === 'myDay'
    for (const line of [...lines].reverse()) {
      dispatch({
        type: 'ADD_TASK',
        payload: {
          title: line,
          listId: targetListId,
          addToMyDay,
          myDayDate: today,
        },
      })
    }
  }

  function handleToggleComplete(taskId: string) {
    dispatch({ type: 'TOGGLE_COMPLETE', payload: { id: taskId, today } })
  }

  function handleToggleImportant(taskId: string) {
    const task = state.tasks.find((item) => item.id === taskId)
    if (!task) return
    dispatch({
      type: 'UPDATE_TASK',
      payload: { id: taskId, patch: { important: !task.important } },
    })
  }

  function handleToggleMyDay(taskId: string) {
    dispatch({ type: 'TOGGLE_MY_DAY', payload: { id: taskId, date: today } })
  }

  function handleUpdateTaskTitle(taskId: string, title: string) {
    dispatch({ type: 'UPDATE_TASK', payload: { id: taskId, patch: { title } } })
  }

  function handleMoveTask(taskId: string, listId: string) {
    dispatch({ type: 'MOVE_TASK', payload: { id: taskId, listId } })
  }

  function showUndo(snapshot: Omit<UndoSnapshot, 'id'>) {
    if (undoTimerRef.current !== null) window.clearTimeout(undoTimerRef.current)
    const id = Date.now()
    setUndo({ id, ...snapshot })
    undoTimerRef.current = window.setTimeout(() => {
      setUndo((current) => (current && current.id === id ? null : current))
      undoTimerRef.current = null
    }, 5000)
  }

  function handleDeleteTask(taskId: string) {
    const task = state.tasks.find((item) => item.id === taskId)
    if (!task) return
    const steps = state.steps.filter((step) => step.taskId === taskId)
    const attachments = state.attachments.filter((item) => item.taskId === taskId)
    dispatch({ type: 'DELETE_TASK', payload: { id: taskId } })
    setCheckedIds((current) => {
      if (!current.has(taskId)) return current
      const next = new Set(current)
      next.delete(taskId)
      return next
    })
    if (selectedTaskId === taskId) setSelectedTaskId(null)
    showUndo({ tasks: [task], steps, attachments, label: '任务已删除' })
  }

  function handleUndoDelete() {
    if (!undo) return
    if (undoTimerRef.current !== null) {
      window.clearTimeout(undoTimerRef.current)
      undoTimerRef.current = null
    }
    dispatch({
      type: 'RESTORE_TASKS',
      payload: { tasks: undo.tasks, steps: undo.steps, attachments: undo.attachments },
    })
    setUndo(null)
  }

  function handleBatchComplete() {
    const ids = [...checkedIds]
    if (ids.length === 0) return
    setCheckedIds(new Set())
    const now = new Date().toISOString()
    for (const id of ids) {
      const task = state.tasks.find((item) => item.id === id)
      if (task && !task.completedAt) {
        dispatch({ type: 'TOGGLE_COMPLETE', payload: { id, today, now } })
      }
    }
  }

  function handleBatchAddToMyDay() {
    const ids = [...checkedIds]
    setCheckedIds(new Set())
    for (const id of ids) dispatch({ type: 'TOGGLE_MY_DAY', payload: { id, date: today } })
  }

  function handleBatchMove(listId: string) {
    const ids = [...checkedIds]
    if (ids.length === 0) return
    dispatch({ type: 'MOVE_TASKS', payload: { ids, listId } })
    setCheckedIds(new Set())
  }

  function handleBatchDelete() {
    const ids = [...checkedIds]
    if (ids.length === 0) return
    const tasks = state.tasks.filter((task) => checkedIds.has(task.id))
    const steps = state.steps.filter((step) => checkedIds.has(step.taskId))
    const attachments = state.attachments.filter((item) => checkedIds.has(item.taskId))
    dispatch({ type: 'DELETE_TASKS', payload: { ids } })
    setCheckedIds(new Set())
    if (selectedTaskId && ids.includes(selectedTaskId)) setSelectedTaskId(null)
    showUndo({ tasks, steps, attachments, label: '已删除所选任务' })
  }

  function handleClearChecked() {
    setCheckedIds(new Set())
    setSelectedTaskId(null)
  }

  function handleFocusQuickAdd() {
    const parsed = parseSelection(selection)
    const canAddHere =
      !searched &&
      !(parsed.kind === 'smart' && (parsed.view === 'planned' || parsed.view === 'completed'))
    if (!canAddHere) {
      const target = defaultListFor(state)
      if (target) {
        setSelection(listSelection(target.id))
        setSelectedTaskId(null)
        setCheckedIds(new Set())
      }
    }
    if (searched) {
      setQuery('')
      setTagFilter(null)
    }
    setFocusAddTick((value) => value + 1)
  }

  function handleCreateList(rawName: string) {
    const name = rawName.trim()
    if (!name) return
    const id = `list-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`
    dispatch({ type: 'ADD_LIST', payload: { id, name, color: 'blue' } })
    setSelection(listSelection(id))
    setSelectedTaskId(null)
    setCheckedIds(new Set())
    setSidebarOpen(false)
  }

  function handleCreateGroup(name: string) {
    dispatch({ type: 'ADD_GROUP', payload: { name } })
  }

  function handleUpdateList(id: string, patch: Partial<TodoList>) {
    dispatch({ type: 'UPDATE_LIST', payload: { id, patch } })
  }

  function handleUpdateGroup(
    id: string,
    patch: Partial<Pick<ListGroup, 'name' | 'collapsed'>>,
  ) {
    dispatch({ type: 'UPDATE_GROUP', payload: { id, patch } })
  }

  function handleDeleteList(listId: string, deleteTasks: boolean) {
    dispatch({ type: 'DELETE_LIST', payload: { id: listId, deleteTasks } })
    if (selection === listSelection(listId)) setSelection(smartSelection('myDay'))
    setSelectedTaskId(null)
    setCheckedIds(new Set())
    setConfirm(null)
  }

  function handleSetSidebarVisible(token: string, visible: boolean) {
    dispatch({ type: 'SET_SIDEBAR_VISIBLE', payload: { token, visible } })
    if (!visible && selectionMatchesToken(selection, token)) {
      setSelection(smartSelection('myDay'))
      setSelectedTaskId(null)
      setCheckedIds(new Set())
    }
  }

  function handleSetAppearance(appearance: Appearance) {
    dispatch({ type: 'SET_APPEARANCE', payload: { appearance } })
  }

  function handleExport() {
    const payload = {
      app: 'todo-web',
      exportedAt: new Date().toISOString(),
      ...state,
    }
    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' })
    const url = URL.createObjectURL(blob)
    const anchor = document.createElement('a')
    anchor.href = url
    anchor.download = `todo-backup-${today}.json`
    document.body.appendChild(anchor)
    anchor.click()
    anchor.remove()
    URL.revokeObjectURL(url)
  }

  async function handleImportFile(file: File) {
    try {
      const raw: unknown = JSON.parse(await file.text())
      if (
        !raw ||
        typeof raw !== 'object' ||
        !Array.isArray((raw as { lists?: unknown }).lists) ||
        (raw as { lists: unknown[] }).lists.length === 0
      ) {
        throw new Error('invalid backup')
      }
      const next = normalizeState(raw)
      try {
        localStorage.setItem('todo-web-pre-import-backup', JSON.stringify(state))
      } catch {
        // 浏览器存储不可用时仍允许继续导入
      }
      setConfirm({ kind: 'import', nextState: next })
    } catch {
      setErrorMessage('文件不是有效的 Todo 备份')
    }
  }

  function handleConfirmImport() {
    if (!confirm || confirm.kind !== 'import') return
    if (undoTimerRef.current !== null) {
      window.clearTimeout(undoTimerRef.current)
      undoTimerRef.current = null
    }
    dispatch({ type: 'IMPORT_STATE', payload: confirm.nextState })
    setSelection(smartSelection('myDay'))
    setQuery('')
    setTagFilter(null)
    setSelectedTaskId(null)
    setCheckedIds(new Set())
    setUndo(null)
    setConfirm(null)
    setSettingsOpen(false)
  }

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (confirm || prompt || errorMessage || settingsOpen) return
      const target = event.target as HTMLElement | null
      const editable =
        !!target &&
        (['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName) || target.isContentEditable)
      const mod = event.metaKey || event.ctrlKey
      const key = event.key.toLowerCase()
      if (mod && !event.altKey && !event.shiftKey && key === 'z' && !editable) {
        event.preventDefault()
        handleUndoDelete()
        return
      }
      if (mod && !event.altKey && key === 'n') {
        event.preventDefault()
        if (event.shiftKey) setNewListTick((value) => value + 1)
        else handleFocusQuickAdd()
        return
      }
      if (mod && !event.altKey && key === 'f') {
        event.preventDefault()
        setFocusSearchTick((value) => value + 1)
        return
      }
      if (mod && event.altKey && key === 'i') {
        event.preventDefault()
        setShowDetail((value) => !value)
        return
      }
      if (mod && !event.altKey && event.key === ',') {
        event.preventDefault()
        setSettingsOpen(true)
        return
      }
      if (mod && !event.altKey && event.key === 'Enter' && selectedTaskId) {
        event.preventDefault()
        handleToggleComplete(selectedTaskId)
        return
      }
      if (
        !mod &&
        !event.altKey &&
        !event.shiftKey &&
        (event.key === 'Backspace' || event.key === 'Delete') &&
        selectedTaskId &&
        !editable
      ) {
        event.preventDefault()
        handleDeleteTask(selectedTaskId)
      }
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  })

  const promptKey = prompt
    ? `${prompt.kind}-${'groupId' in prompt ? prompt.groupId : prompt.listId}-${prompt.initial}`
    : ''

  return (
    <div className="app-shell">
      <Sidebar
        state={state}
        selection={selection}
        query={query}
        searched={searched}
        open={sidebarOpen}
        focusSearchTick={focusSearchTick}
        newListTick={newListTick}
        onSelect={handleSelect}
        onQueryChange={setQuery}
        onClearSearch={() => {
          setQuery('')
          setTagFilter(null)
        }}
        onCreateList={handleCreateList}
        onUpdateList={handleUpdateList}
        onDeleteListRequest={(list) =>
          setConfirm({ kind: 'deleteList', listId: list.id, listName: list.name })
        }
        onCustomIconRequest={(list) =>
          setPrompt({ kind: 'customIcon', listId: list.id, initial: listDisplayIcon(list) })
        }
        onCreateGroup={handleCreateGroup}
        onRenameGroupRequest={(group) =>
          setPrompt({ kind: 'renameGroup', groupId: group.id, initial: group.name })
        }
        onUpdateGroup={handleUpdateGroup}
        onDeleteGroupRequest={(group) =>
          setConfirm({ kind: 'deleteGroup', groupId: group.id, groupName: group.name })
        }
        onReorderLists={(orderedIds) => dispatch({ type: 'MOVE_LISTS', payload: { orderedIds } })}
        onOpenSettings={() => setSettingsOpen(true)}
        onClose={() => setSidebarOpen(false)}
      />

      {sidebarOpen && (
        <div
          className="sidebar-backdrop"
          onClick={() => setSidebarOpen(false)}
          aria-hidden="true"
        />
      )}

      <TaskArea
        state={state}
        selection={selection}
        today={today}
        tagFilter={tagFilter}
        view={view}
        selectedTaskId={selectedTaskId}
        checkedIds={checkedIds}
        focusAddTick={focusAddTick}
        undo={undo ? { label: undo.label, onUndo: handleUndoDelete } : null}
        onOpenSidebar={() => setSidebarOpen(true)}
        onSelectTask={handleSelectTask}
        onToggleComplete={handleToggleComplete}
        onToggleImportant={handleToggleImportant}
        onToggleMyDay={handleToggleMyDay}
        onUpdateTaskTitle={handleUpdateTaskTitle}
        onMoveTask={handleMoveTask}
        onDeleteTask={handleDeleteTask}
        onReorderTasks={(ids, direction) =>
          dispatch({ type: 'REORDER_TASKS', payload: { ids, direction } })
        }
        onReorderMyDay={(ids) => dispatch({ type: 'REORDER_MY_DAY', payload: { ids } })}
        onAddTasks={handleAddTasks}
        onUpdateList={handleUpdateList}
        onUpdateMyDayColor={(color) =>
          dispatch({ type: 'SET_MY_DAY_COLOR', payload: { color } })
        }
        onTagFilter={setTagFilter}
        onBatchComplete={handleBatchComplete}
        onBatchAddToMyDay={handleBatchAddToMyDay}
        onBatchMove={handleBatchMove}
        onBatchDelete={handleBatchDelete}
        onClearChecked={handleClearChecked}
        onBlankClick={() => setShowDetail(false)}
      />

      {showDetail && (
        <TaskDetail
          key={selectedTaskId ?? 'empty'}
          task={selectedTask}
          steps={selectedSteps}
          attachments={selectedAttachments}
          today={today}
          dispatch={dispatch}
          onDelete={handleDeleteTask}
          onError={setErrorMessage}
          onCloseMobile={() => setSelectedTaskId(null)}
        />
      )}

      {settingsOpen && (
        <SettingsDialog
          state={state}
          onSetAppearance={handleSetAppearance}
          onSetSidebarVisible={handleSetSidebarVisible}
          onExport={handleExport}
          onImportFile={handleImportFile}
          onClose={() => setSettingsOpen(false)}
        />
      )}

      {prompt && (
        <PromptDialog
          key={promptKey}
          title={prompt.kind === 'renameGroup' ? '重命名分组' : '更改列表图标'}
          message={
            prompt.kind === 'customIcon'
              ? '输入一个 emoji 作为列表图标，留空则恢复默认图标。'
              : undefined
          }
          initialValue={prompt.initial}
          validate={prompt.kind === 'customIcon' ? () => true : (value) => value.trim().length > 0}
          onSubmit={(value) => {
            if (prompt.kind === 'renameGroup') {
              const name = value.trim()
              if (name) dispatch({ type: 'UPDATE_GROUP', payload: { id: prompt.groupId, patch: { name } } })
              setPrompt(null)
              return
            }
            const raw = value.trim()
            const icon = parseCustomIconInput(raw)
            if (icon) dispatch({ type: 'UPDATE_LIST', payload: { id: prompt.listId, patch: { icon } } })
            setPrompt(null)
          }}
          onClose={() => setPrompt(null)}
        />
      )}

      {confirm && confirm.kind === 'deleteList' && (
        <ConfirmDialog
          title={`删除列表「${confirm.listName}」？`}
          actions={[
            {
              label: '仅删除列表（未完成任务移入默认列表）',
              kind: 'default',
              onClick: () => handleDeleteList(confirm.listId, false),
            },
            {
              label: '连同任务一起删除',
              kind: 'danger',
              onClick: () => handleDeleteList(confirm.listId, true),
            },
            { label: '取消', kind: 'cancel', onClick: () => setConfirm(null) },
          ]}
          onClose={() => setConfirm(null)}
        />
      )}

      {confirm && confirm.kind === 'deleteGroup' && (
        <ConfirmDialog
          title={`删除分组「${confirm.groupName}」？`}
          message="分组内的列表会移出分组，不会被删除。"
          actions={[
            {
              label: '删除分组（列表保留）',
              kind: 'danger',
              onClick: () => {
                dispatch({ type: 'DELETE_GROUP', payload: { id: confirm.groupId } })
                setConfirm(null)
              },
            },
            { label: '取消', kind: 'cancel', onClick: () => setConfirm(null) },
          ]}
          onClose={() => setConfirm(null)}
        />
      )}

      {confirm && confirm.kind === 'import' && (
        <ConfirmDialog
          title="导入备份"
          message="导入会覆盖当前浏览器中的所有数据，确定继续吗？（导入前已自动留存当前数据快照）"
          actions={[
            { label: '导入并覆盖当前数据', kind: 'danger', onClick: handleConfirmImport },
            { label: '取消', kind: 'cancel', onClick: () => setConfirm(null) },
          ]}
          onClose={() => setConfirm(null)}
        />
      )}

      {errorMessage && (
        <ConfirmDialog
          title="出错了"
          message={errorMessage}
          actions={[{ label: '好', kind: 'default', onClick: () => setErrorMessage(null) }]}
          onClose={() => setErrorMessage(null)}
        />
      )}
    </div>
  )
}
