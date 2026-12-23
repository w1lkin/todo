import { useCallback, useEffect, useMemo, useReducer, useRef, useState } from 'react'
import { Menu, Search, Undo2, X } from 'lucide-react'
import Sidebar from './components/Sidebar'
import TaskList from './components/TaskList'
import TaskDetail from './components/TaskDetail'
import ListModal from './components/ListModal'
import {
  dateKey,
  listSelection,
  myDaySuggestions,
  parseSelection,
  smartSelection,
  stepsForTask,
  visibleTasksFor,
} from './logic'
import { loadState, normalizeState, saveState, todoReducer } from './store'
import { uid, type Task, type TodoList } from './types'

const SELECTION_KEY = 'todo-web-selection'

type ListModalState = { mode: 'create' } | { mode: 'edit'; listId: string } | null

interface ToastState {
  id: number
  message: string
  undo?: () => void
}

function initialSelection(): string {
  try {
    const saved = localStorage.getItem(SELECTION_KEY)
    if (saved) return saved
  } catch {
    // 忽略本地存储不可用
  }
  return smartSelection('myDay')
}

export default function App() {
  const [state, dispatch] = useReducer(todoReducer, undefined, loadState)
  const [selection, setSelection] = useState(initialSelection)
  const [query, setQuery] = useState('')
  const [selectedTaskId, setSelectedTaskId] = useState<string | null>(null)
  const [listModal, setListModal] = useState<ListModalState>(null)
  const [sidebarOpen, setSidebarOpen] = useState(false)
  const [toast, setToast] = useState<ToastState | null>(null)
  const searchRef = useRef<HTMLInputElement>(null)
  const toastTimerRef = useRef<number | null>(null)
  const today = dateKey()

  useEffect(() => {
    saveState(state)
  }, [state])

  useEffect(() => {
    try {
      localStorage.setItem(SELECTION_KEY, selection)
    } catch {
      // 忽略本地存储不可用
    }
    const parsed = parseSelection(selection)
    if (parsed.kind === 'list' && !state.lists.some((list) => list.id === parsed.listId)) {
      setSelection(smartSelection('myDay'))
    }
  }, [selection, state.lists])

  useEffect(() => {
    if (selectedTaskId && !state.tasks.some((task) => task.id === selectedTaskId)) {
      setSelectedTaskId(null)
    }
  }, [selectedTaskId, state.tasks])

  useEffect(() => {
    return () => {
      if (toastTimerRef.current !== null) window.clearTimeout(toastTimerRef.current)
    }
  }, [])

  const showToast = useCallback((message: string, undo?: () => void) => {
    if (toastTimerRef.current !== null) window.clearTimeout(toastTimerRef.current)
    setToast({ id: Date.now(), message, undo })
    toastTimerRef.current = window.setTimeout(() => {
      setToast(null)
      toastTimerRef.current = null
    }, 5000)
  }, [])

  const dismissToast = () => {
    if (toastTimerRef.current !== null) {
      window.clearTimeout(toastTimerRef.current)
      toastTimerRef.current = null
    }
    setToast(null)
  }

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.metaKey || event.ctrlKey || event.altKey) return
      const target = event.target as HTMLElement | null
      if (
        target &&
        (['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName) || target.isContentEditable)
      ) {
        return
      }
      if (event.key === '/') {
        event.preventDefault()
        searchRef.current?.focus()
      } else if (event.key === 'n' || event.key === 'N') {
        const composer = document.querySelector<HTMLInputElement>('[data-composer-input]')
        if (composer) {
          event.preventDefault()
          composer.focus()
        }
      }
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  }, [])

  const visibleTasks = useMemo(
    () => visibleTasksFor(state, selection, today, query),
    [state, selection, today, query],
  )
  const suggestions = useMemo(
    () => (selection === smartSelection('myDay') && !query.trim() ? myDaySuggestions(state, today) : []),
    [state, selection, today, query],
  )
  const selectedTask = selectedTaskId
    ? state.tasks.find((task) => task.id === selectedTaskId)
    : undefined
  const selectedSteps = useMemo(
    () => (selectedTask ? stepsForTask(state, selectedTask.id) : []),
    [selectedTask, state],
  )
  const editingList: TodoList | undefined =
    listModal?.mode === 'edit'
      ? state.lists.find((list) => list.id === listModal.listId)
      : undefined

  const handleSelect = (next: string) => {
    setSelection(next)
    setQuery('')
    setSelectedTaskId(null)
    setSidebarOpen(false)
  }

  const handleAddTask = (title: string) => {
    const parsed = parseSelection(selection)
    const targetList =
      (parsed.kind === 'list'
        ? state.lists.find((list) => list.id === parsed.listId)
        : undefined) ?? state.lists[0]
    if (!targetList) return
    const addToMyDay =
      !query.trim() && parsed.kind === 'smart' && parsed.view === 'myDay'
    dispatch({
      type: 'ADD_TASK',
      payload: { title, listId: targetList.id, addToMyDay, myDayDate: today },
    })
  }

  const handleToggleComplete = (taskId: string) => {
    dispatch({ type: 'TOGGLE_COMPLETE', payload: { id: taskId, today } })
  }

  const handleToggleImportant = (taskId: string) => {
    const task = state.tasks.find((item) => item.id === taskId)
    if (!task) return
    dispatch({
      type: 'UPDATE_TASK',
      payload: { id: taskId, patch: { important: !task.important } },
    })
  }

  const handleToggleMyDay = (taskId: string) => {
    dispatch({ type: 'TOGGLE_MY_DAY', payload: { id: taskId, date: today } })
  }

  const handleDeleteTask = (taskId: string) => {
    const task = state.tasks.find((item) => item.id === taskId)
    if (!task) return
    const steps = state.steps.filter((step) => step.taskId === taskId)
    dispatch({ type: 'DELETE_TASK', payload: { id: taskId } })
    if (selectedTaskId === taskId) setSelectedTaskId(null)
    showToast('已删除任务', () => {
      dispatch({ type: 'RESTORE_TASK', payload: { task, steps } })
      dismissToast()
    })
  }

  const handleSaveList = (data: { name: string; icon: string; color: TodoList['color'] }) => {
    if (!listModal) return
    if (listModal.mode === 'create') {
      const id = uid()
      dispatch({ type: 'ADD_LIST', payload: { id, ...data } })
      setSelection(listSelection(id))
      setQuery('')
      setSidebarOpen(false)
      showToast(`已创建列表「${data.name}」`)
    } else {
      dispatch({ type: 'UPDATE_LIST', payload: { id: listModal.listId, patch: data } })
      showToast('已更新列表')
    }
    setListModal(null)
  }

  const handleDeleteList = () => {
    if (!listModal || listModal.mode !== 'edit') return
    const id = listModal.listId
    const name = state.lists.find((list) => list.id === id)?.name ?? '列表'
    dispatch({ type: 'DELETE_LIST', payload: { id } })
    if (selection === listSelection(id)) setSelection(smartSelection('myDay'))
    if (selectedTaskId && !state.tasks.some((t) => t.id === selectedTaskId && t.listId !== id)) {
      setSelectedTaskId(null)
    }
    setListModal(null)
    showToast(`已删除列表「${name}」`)
  }

  const handleExport = () => {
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
    showToast('已导出备份')
  }

  const handleImport = async (file: File) => {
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
      if (!window.confirm('导入备份会覆盖当前浏览器中的所有数据，确定继续吗？')) return
      const next = normalizeState(raw)
      dispatch({ type: 'IMPORT_STATE', payload: next })
      setSelection(smartSelection('myDay'))
      setQuery('')
      setSelectedTaskId(null)
      setListModal(null)
      showToast('已导入备份')
    } catch {
      showToast('导入失败：文件不是有效的 Todo 备份')
    }
  }

  const totalOpen = state.tasks.filter((task) => !task.completedAt).length

  return (
    <div className="app-shell">
      <Sidebar
        state={state}
        selection={selection}
        today={today}
        open={sidebarOpen}
        onSelect={handleSelect}
        onNewList={() => setListModal({ mode: 'create' })}
        onEditList={(list) => setListModal({ mode: 'edit', listId: list.id })}
        onExport={handleExport}
        onImport={handleImport}
        onClose={() => setSidebarOpen(false)}
      />
      {sidebarOpen && (
        <div
          className="sidebar-backdrop"
          onClick={() => setSidebarOpen(false)}
          aria-hidden="true"
        />
      )}

      <main className="main">
        <header className="topbar">
          <button
            type="button"
            className="icon-btn mobile-only topbar-menu"
            onClick={() => setSidebarOpen(true)}
            aria-label="打开侧边栏"
          >
            <Menu size={21} />
          </button>
          <label className="search-field">
            <Search size={17} className="search-icon" aria-hidden="true" />
            <input
              ref={searchRef}
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              placeholder="搜索任务标题或备注…"
              aria-label="搜索任务"
              autoComplete="off"
            />
            {query && (
              <button
                type="button"
                className="search-clear"
                onClick={() => setQuery('')}
                aria-label="清空搜索"
                title="清空搜索"
              >
                <X size={15} />
              </button>
            )}
            {!query && <kbd className="search-kbd">/</kbd>}
          </label>
          <div className="topbar-summary">{totalOpen} 项待办</div>
        </header>

        <div className="content">
          <TaskList
            state={state}
            selection={selection}
            today={today}
            query={query}
            tasks={visibleTasks}
            suggestions={suggestions}
            onClearSearch={() => setQuery('')}
            onOpenTask={(task) => setSelectedTaskId(task.id)}
            onToggleComplete={handleToggleComplete}
            onToggleImportant={handleToggleImportant}
            onToggleMyDay={handleToggleMyDay}
            onAddTask={handleAddTask}
            onEditList={(list) => setListModal({ mode: 'edit', listId: list.id })}
          />
        </div>
      </main>

      {selectedTask && (
        <TaskDetail
          task={selectedTask}
          steps={selectedSteps}
          lists={state.lists}
          today={today}
          dispatch={dispatch}
          onClose={() => setSelectedTaskId(null)}
          onDelete={() => handleDeleteTask(selectedTask.id)}
        />
      )}

      {listModal && (listModal.mode === 'create' || editingList) && (
        <ListModal
          mode={listModal.mode}
          list={editingList}
          taskCount={editingList ? state.tasks.filter((t) => t.listId === editingList.id).length : 0}
          canDelete={state.lists.length > 1}
          onClose={() => setListModal(null)}
          onSave={handleSaveList}
          onDelete={listModal.mode === 'edit' ? handleDeleteList : undefined}
        />
      )}

      {toast && (
        <div className="toast" role="status" aria-live="polite">
          <span>{toast.message}</span>
          {toast.undo && (
            <button type="button" className="toast-undo" onClick={toast.undo}>
              <Undo2 size={14} />
              撤销
            </button>
          )}
          <button type="button" className="toast-close" onClick={dismissToast} aria-label="关闭提示">
            <X size={14} />
          </button>
        </div>
      )}
    </div>
  )
}
