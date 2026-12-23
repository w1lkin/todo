import { useEffect, useRef, useState, type Dispatch } from 'react'
import {
  Bell,
  Calendar,
  Check,
  ListTodo,
  Plus,
  Repeat2,
  Star,
  StickyNote,
  Sun,
  Trash2,
  X,
} from 'lucide-react'
import { recurrenceLabel } from '../logic'
import type { TodoAction } from '../store'
import type { RecurrenceType, Step, Task, TodoList } from '../types'

interface TaskDetailProps {
  task: Task
  steps: Step[]
  lists: TodoList[]
  today: string
  dispatch: Dispatch<TodoAction>
  onClose: () => void
  onDelete: () => void
}

const RECURRENCE_OPTIONS: { value: RecurrenceType; label: string }[] = [
  { value: 'none', label: '不重复' },
  { value: 'daily', label: '每天' },
  { value: 'weekly', label: '每周' },
  { value: 'monthly', label: '每月' },
  { value: 'yearly', label: '每年' },
]

function StepItem({
  step,
  dispatch,
}: {
  step: Step
  dispatch: Dispatch<TodoAction>
}) {
  const [draft, setDraft] = useState(step.title)
  useEffect(() => {
    setDraft(step.title)
  }, [step.title])
  const commit = () => {
    const trimmed = draft.trim()
    if (!trimmed) {
      setDraft(step.title)
      return
    }
    if (trimmed !== step.title) {
      dispatch({ type: 'UPDATE_STEP', payload: { id: step.id, title: trimmed } })
    }
  }
  return (
    <div className={`step-row ${step.completed ? 'completed' : ''}`}>
      <button
        type="button"
        className={`step-check ${step.completed ? 'checked' : ''}`}
        onClick={() => dispatch({ type: 'TOGGLE_STEP', payload: { id: step.id } })}
        aria-label={step.completed ? '标记步骤为未完成' : '完成步骤'}
        aria-pressed={step.completed}
      >
        {step.completed && <Check size={12} strokeWidth={3} />}
      </button>
      <input
        className="step-input"
        value={draft}
        onChange={(event) => setDraft(event.target.value)}
        onBlur={commit}
        onKeyDown={(event) => {
          if (event.key === 'Enter') {
            event.preventDefault()
            event.currentTarget.blur()
          } else if (event.key === 'Escape') {
            setDraft(step.title)
            event.currentTarget.blur()
          }
        }}
        aria-label="步骤标题"
      />
      <button
        type="button"
        className="icon-btn small danger-hover"
        onClick={() => dispatch({ type: 'DELETE_STEP', payload: { id: step.id } })}
        aria-label="删除步骤"
        title="删除步骤"
      >
        <X size={15} />
      </button>
    </div>
  )
}

export default function TaskDetail({
  task,
  steps,
  lists,
  today,
  dispatch,
  onClose,
  onDelete,
}: TaskDetailProps) {
  const [titleDraft, setTitleDraft] = useState(task.title)
  const [newStep, setNewStep] = useState('')
  const stepInputRef = useRef<HTMLInputElement>(null)

  useEffect(() => {
    setTitleDraft(task.title)
  }, [task.id, task.title])

  useEffect(() => {
    const onKeyDown = (event: globalThis.KeyboardEvent) => {
      if (event.key === 'Escape') {
        const target = event.target as HTMLElement | null
        if (target && ['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName)) return
        onClose()
      }
    }
    window.addEventListener('keydown', onKeyDown)
    const previousOverflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => {
      window.removeEventListener('keydown', onKeyDown)
      document.body.style.overflow = previousOverflow
    }
  }, [onClose])

  const completed = !!task.completedAt
  const inMyDay = task.myDayDate === today
  const doneSteps = steps.filter((step) => step.completed).length
  const progress = steps.length ? Math.round((doneSteps / steps.length) * 100) : 0

  const commitTitle = () => {
    const trimmed = titleDraft.trim()
    if (!trimmed) {
      setTitleDraft(task.title)
      return
    }
    if (trimmed !== task.title) {
      dispatch({ type: 'UPDATE_TASK', payload: { id: task.id, patch: { title: trimmed } } })
    }
  }

  const submitStep = () => {
    const trimmed = newStep.trim()
    if (!trimmed) return
    dispatch({ type: 'ADD_STEP', payload: { taskId: task.id, title: trimmed } })
    setNewStep('')
    stepInputRef.current?.focus()
  }

  return (
    <div
      className="sheet-backdrop"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose()
      }}
    >
      <aside className="detail-panel" role="dialog" aria-modal="true" aria-label="任务详情">
        <header className="detail-head">
          <div>
            <span className="detail-eyebrow">{completed ? '已完成任务' : '任务详情'}</span>
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="关闭详情">
            <X size={20} />
          </button>
        </header>

        <div className="detail-body">
          <div className="detail-title-row">
            <button
              type="button"
              className={`detail-check ${completed ? 'checked' : ''}`}
              onClick={() =>
                dispatch({ type: 'TOGGLE_COMPLETE', payload: { id: task.id, today } })
              }
              aria-label={completed ? '标记为未完成' : '标记为已完成'}
              title={completed ? '标记为未完成' : '标记为已完成'}
            >
              {completed && <Check size={16} strokeWidth={3} />}
            </button>
            <input
              className={`detail-title-input ${completed ? 'completed' : ''}`}
              value={titleDraft}
              onChange={(event) => setTitleDraft(event.target.value)}
              onBlur={commitTitle}
              onKeyDown={(event) => {
                if (event.key === 'Enter') {
                  event.preventDefault()
                  event.currentTarget.blur()
                } else if (event.key === 'Escape') {
                  setTitleDraft(task.title)
                  event.currentTarget.blur()
                }
              }}
              placeholder="任务标题"
              aria-label="任务标题"
              maxLength={300}
            />
          </div>

          <div className="detail-quick-actions">
            <button
              type="button"
              className={`chip-btn important ${task.important ? 'active' : ''}`}
              onClick={() =>
                dispatch({
                  type: 'UPDATE_TASK',
                  payload: { id: task.id, patch: { important: !task.important } },
                })
              }
              aria-pressed={task.important}
            >
              <Star size={15} fill={task.important ? 'currentColor' : 'none'} />
              {task.important ? '已标记重要' : '标记重要'}
            </button>
            <button
              type="button"
              className={`chip-btn myday ${inMyDay ? 'active' : ''}`}
              onClick={() =>
                dispatch({ type: 'TOGGLE_MY_DAY', payload: { id: task.id, date: today } })
              }
              aria-pressed={inMyDay}
            >
              <Sun size={15} />
              {inMyDay ? '已在我的一天' : '加入我的一天'}
            </button>
          </div>

          <div className="detail-field">
            <label htmlFor="task-notes" className="field-label">
              <StickyNote size={15} />
              备注
            </label>
            <textarea
              id="task-notes"
              className="notes-input"
              value={task.notes}
              onChange={(event) =>
                dispatch({
                  type: 'UPDATE_TASK',
                  payload: { id: task.id, patch: { notes: event.target.value } },
                })
              }
              placeholder="添加备注、链接或补充说明…"
              rows={4}
            />
          </div>

          <div className="detail-grid">
            <div className="detail-field">
              <label htmlFor="task-list" className="field-label">
                <ListTodo size={15} />
                所属列表
              </label>
              <select
                id="task-list"
                className="field-input"
                value={task.listId}
                onChange={(event) =>
                  dispatch({
                    type: 'MOVE_TASK',
                    payload: { id: task.id, listId: event.target.value },
                  })
                }
              >
                {lists.map((list) => (
                  <option key={list.id} value={list.id}>
                    {list.icon} {list.name}
                  </option>
                ))}
              </select>
            </div>

            <div className="detail-field">
              <label htmlFor="task-due" className="field-label">
                <Calendar size={15} />
                截止日期
              </label>
              <div className="field-with-clear">
                <input
                  id="task-due"
                  type="date"
                  className="field-input"
                  value={task.dueDate ?? ''}
                  onChange={(event) =>
                    dispatch({
                      type: 'UPDATE_TASK',
                      payload: {
                        id: task.id,
                        patch: { dueDate: event.target.value || null },
                      },
                    })
                  }
                />
                {task.dueDate && (
                  <button
                    type="button"
                    className="field-clear"
                    onClick={() =>
                      dispatch({
                        type: 'UPDATE_TASK',
                        payload: { id: task.id, patch: { dueDate: null } },
                      })
                    }
                  >
                    清除
                  </button>
                )}
              </div>
            </div>

            <div className="detail-field">
              <label htmlFor="task-reminder" className="field-label">
                <Bell size={15} />
                提醒时间
              </label>
              <div className="field-with-clear">
                <input
                  id="task-reminder"
                  type="datetime-local"
                  className="field-input"
                  value={task.reminderAt ?? ''}
                  onChange={(event) =>
                    dispatch({
                      type: 'UPDATE_TASK',
                      payload: {
                        id: task.id,
                        patch: { reminderAt: event.target.value || null },
                      },
                    })
                  }
                />
                {task.reminderAt && (
                  <button
                    type="button"
                    className="field-clear"
                    onClick={() =>
                      dispatch({
                        type: 'UPDATE_TASK',
                        payload: { id: task.id, patch: { reminderAt: null } },
                      })
                    }
                  >
                    清除
                  </button>
                )}
              </div>
            </div>

            <div className="detail-field">
              <label htmlFor="task-recurrence" className="field-label">
                <Repeat2 size={15} />
                重复
              </label>
              <div className="recurrence-row">
                <select
                  id="task-recurrence"
                  className="field-input"
                  value={task.recurrence.type}
                  onChange={(event) =>
                    dispatch({
                      type: 'UPDATE_TASK',
                      payload: {
                        id: task.id,
                        patch: {
                          recurrence: {
                            ...task.recurrence,
                            type: event.target.value as RecurrenceType,
                          },
                        },
                      },
                    })
                  }
                >
                  {RECURRENCE_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {option.label}
                    </option>
                  ))}
                </select>
                {task.recurrence.type !== 'none' && (
                  <label className="interval-input">
                    每
                    <input
                      type="number"
                      min={1}
                      max={365}
                      value={task.recurrence.interval}
                      onChange={(event) =>
                        dispatch({
                          type: 'UPDATE_TASK',
                          payload: {
                            id: task.id,
                            patch: {
                              recurrence: {
                                ...task.recurrence,
                                interval: Math.max(1, Math.floor(Number(event.target.value) || 1)),
                              },
                            },
                          },
                        })
                      }
                      aria-label="重复间隔"
                    />
                    {task.recurrence.type === 'daily'
                      ? '天'
                      : task.recurrence.type === 'weekly'
                        ? '周'
                        : task.recurrence.type === 'monthly'
                          ? '个月'
                          : '年'}
                  </label>
                )}
              </div>
              {task.recurrence.type !== 'none' && (
                <p className="field-hint">
                  当前规则：{recurrenceLabel(task.recurrence)} · 完成后自动创建下一次任务
                </p>
              )}
            </div>
          </div>

          <section className="detail-steps">
            <div className="steps-head">
              <h3>步骤</h3>
              {steps.length > 0 && (
                <span className="steps-count">
                  {doneSteps}/{steps.length}
                </span>
              )}
            </div>
            {steps.length > 0 && (
              <div className="steps-progress" aria-hidden="true">
                <span style={{ width: `${progress}%` }} />
              </div>
            )}
            <div className="steps-list">
              {steps.map((step) => (
                <StepItem key={step.id} step={step} dispatch={dispatch} />
              ))}
            </div>
            <form
              className="add-step"
              onSubmit={(event) => {
                event.preventDefault()
                submitStep()
              }}
            >
              <Plus size={16} className="add-step-plus" aria-hidden="true" />
              <input
                ref={stepInputRef}
                value={newStep}
                onChange={(event) => setNewStep(event.target.value)}
                placeholder="添加步骤"
                aria-label="添加步骤"
                maxLength={200}
              />
              <button type="submit" className="ghost-btn" disabled={!newStep.trim()}>
                添加
              </button>
            </form>
          </section>

          <div className="detail-danger">
            <button type="button" className="danger-btn" onClick={onDelete}>
              <Trash2 size={15} />
              删除任务
            </button>
            <span>删除后 5 秒内可撤销</span>
          </div>
        </div>
      </aside>
    </div>
  )
}
