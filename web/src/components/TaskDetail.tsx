import { useEffect, useRef, useState, type Dispatch } from 'react'
import {
  Bell,
  Calendar,
  ChevronRight,
  Circle,
  CircleCheck,
  FileText,
  Link as LinkIcon,
  PanelRight,
  Paperclip,
  Plus,
  Repeat2,
  Star,
  Sun,
  Trash2,
  X,
} from 'lucide-react'
import {
  addDaysKey,
  dateKey,
  formatCreatedAt,
  formatDateKeyLabel,
  formatReminder,
  parseDateKey,
  recurrenceLabel,
  recurrenceUnitLabel,
} from '../logic'
import type { TodoAction } from '../store'
import {
  RECURRENCE_OPTIONS,
  type Attachment,
  type RecurrenceType,
  type Step,
  type Task,
} from '../types'
import ContextMenu, { type MenuEntry } from './ContextMenu'
import { LinkDialog } from './Dialogs'

interface TaskDetailProps {
  task: Task | undefined
  steps: Step[]
  attachments: Attachment[]
  today: string
  dispatch: Dispatch<TodoAction>
  onDelete: (taskId: string) => void
  onError: (message: string) => void
  onCloseMobile: () => void
}

const MAX_ATTACHMENT_BYTES = 1_500_000

function defaultReminderValue(task: Task): string {
  const now = new Date()
  const base = task.dueDate ? parseDateKey(task.dueDate) : now
  let date = new Date(base.getFullYear(), base.getMonth(), base.getDate(), 9, 0, 0, 0)
  if (date.getTime() <= now.getTime()) {
    date = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1, 9, 0, 0, 0)
  }
  return `${dateKey(date)}T09:00`
}

function readFileAsDataUrl(file: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => resolve(String(reader.result ?? ''))
    reader.onerror = () => reject(new Error('read failed'))
    reader.readAsDataURL(file)
  })
}

function StepRow({
  step,
  dispatch,
}: {
  step: Step
  dispatch: Dispatch<TodoAction>
}) {
  const [editing, setEditing] = useState(false)
  const [draft, setDraft] = useState(step.title)
  const inputRef = useRef<HTMLInputElement>(null)

  useEffect(() => {
    if (editing) {
      inputRef.current?.focus()
      inputRef.current?.select()
    }
  }, [editing])

  useEffect(() => {
    if (!editing) setDraft(step.title)
  }, [step.title, editing])

  const beginEdit = () => {
    setDraft(step.title)
    setEditing(true)
  }

  const commit = () => {
    setEditing(false)
    const trimmed = draft.trim()
    if (trimmed && trimmed !== step.title) {
      dispatch({ type: 'UPDATE_STEP', payload: { id: step.id, title: trimmed } })
    }
  }

  return (
    <div className={`step-row ${step.completed ? 'completed' : ''}`}>
      <button
        type="button"
        className="step-check"
        onClick={() => dispatch({ type: 'TOGGLE_STEP', payload: { id: step.id } })}
        aria-label={step.completed ? '取消完成' : '完成'}
        title={step.completed ? '取消完成' : '完成'}
      >
        {step.completed ? <CircleCheck size={14} /> : <Circle size={14} />}
      </button>
      {editing ? (
        <>
          <input
            ref={inputRef}
            className="step-input"
            value={draft}
            onChange={(event) => setDraft(event.target.value)}
            onBlur={commit}
            onKeyDown={(event) => {
              if (event.key === 'Enter') {
                event.preventDefault()
                commit()
              } else if (event.key === 'Escape') {
                event.preventDefault()
                setDraft(step.title)
                setEditing(false)
              }
            }}
            aria-label="步骤"
          />
          <button type="button" className="step-done-btn" onClick={commit}>
            完成
          </button>
        </>
      ) : (
        <>
          <span className="step-title" onDoubleClick={beginEdit}>
            {step.title}
          </span>
          <span className="spacer" />
          <button
            type="button"
            className="step-delete"
            onClick={() => dispatch({ type: 'DELETE_STEP', payload: { id: step.id } })}
            aria-label="删除步骤"
            title="删除步骤"
          >
            <X size={10} />
          </button>
        </>
      )}
    </div>
  )
}

export default function TaskDetail({
  task,
  steps,
  attachments,
  today,
  dispatch,
  onDelete,
  onError,
  onCloseMobile,
}: TaskDetailProps) {
  const [titleDraft, setTitleDraft] = useState(task?.title ?? '')
  const [newStep, setNewStep] = useState('')
  const [activePopover, setActivePopover] = useState<'due' | 'reminder' | 'repeat' | null>(null)
  const [fileMenu, setFileMenu] = useState<{ x: number; y: number } | null>(null)
  const [showLinkDialog, setShowLinkDialog] = useState(false)
  const titleRef = useRef<HTMLTextAreaElement>(null)
  const notesRef = useRef<HTMLTextAreaElement>(null)
  const stepInputRef = useRef<HTMLInputElement>(null)
  const fileInputRef = useRef<HTMLInputElement>(null)

  const taskId = task?.id
  useEffect(() => {
    setTitleDraft(task?.title ?? '')
    setNewStep('')
    setActivePopover(null)
    setFileMenu(null)
    setShowLinkDialog(false)
  }, [taskId])

  useEffect(() => {
    if (task) setTitleDraft(task.title)
  }, [task?.title])

  useEffect(() => {
    const el = titleRef.current
    if (!el) return
    el.style.height = 'auto'
    el.style.height = `${el.scrollHeight}px`
  }, [titleDraft, taskId])

  useEffect(() => {
    const el = notesRef.current
    if (!el) return
    el.style.height = 'auto'
    el.style.height = `${Math.min(el.scrollHeight, 240)}px`
  }, [task?.notes, taskId])

  useEffect(() => {
    if (!activePopover) return
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setActivePopover(null)
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [activePopover])

  if (!task) {
    return (
      <aside className="detail-pane empty" aria-label="任务详情">
        <div className="detail-empty">
          <PanelRight size={32} strokeWidth={1.4} />
          <div className="detail-empty-title">选择任务查看详情</div>
          <div className="detail-empty-sub">点击任务可编辑步骤、备注与附件</div>
        </div>
      </aside>
    )
  }

  const completed = !!task.completedAt
  const inMyDay = task.myDayDate === today
  const recurrence = task.recurrence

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

  const handleFiles = async (files: FileList | File[]) => {
    for (const file of Array.from(files)) {
      if (file.size > MAX_ATTACHMENT_BYTES) {
        onError('文件过大，浏览器版暂不支持保存超过 1.5 MB 的附件')
        continue
      }
      try {
        const dataUrl = await readFileAsDataUrl(file)
        dispatch({
          type: 'ADD_ATTACHMENT',
          payload: {
            taskId: task.id,
            kind: file.type.startsWith('image/') ? 'image' : 'file',
            displayName: file.name,
            storedPath: dataUrl,
            mime: file.type || null,
            size: file.size,
          },
        })
      } catch {
        onError('读取文件失败')
      }
    }
  }

  const pasteImageFromClipboard = async () => {
    try {
      const clipboard = await navigator.clipboard.read()
      for (const item of clipboard) {
        const type = item.types.find((value) => value.startsWith('image/'))
        if (!type) continue
        const blob = await item.getType(type)
        if (blob.size > MAX_ATTACHMENT_BYTES) {
          onError('图片过大，浏览器版暂不支持保存超过 1.5 MB 的附件')
          return
        }
        const dataUrl = await readFileAsDataUrl(blob)
        dispatch({
          type: 'ADD_ATTACHMENT',
          payload: {
            taskId: task.id,
            kind: 'image',
            displayName: `粘贴图片.${type.split('/')[1] || 'png'}`,
            storedPath: dataUrl,
            mime: type,
            size: blob.size,
          },
        })
        return
      }
      onError('剪贴板中没有图片')
    } catch {
      onError('无法读取剪贴板中的图片')
    }
  }

  const openAttachment = (attachment: Attachment) => {
    if (attachment.kind === 'link' && attachment.webLink) {
      window.open(attachment.webLink, '_blank', 'noopener,noreferrer')
      return
    }
    if (!attachment.storedPath) return
    const anchor = document.createElement('a')
    anchor.href = attachment.storedPath
    anchor.target = '_blank'
    anchor.rel = 'noopener'
    anchor.click()
  }

  const toggleReminderPopover = () => {
    if (activePopover === 'reminder') {
      setActivePopover(null)
      return
    }
    if (!task.reminderAt) {
      dispatch({
        type: 'UPDATE_TASK',
        payload: { id: task.id, patch: { reminderAt: defaultReminderValue(task) } },
      })
    }
    setActivePopover('reminder')
  }

  const fileMenuItems: MenuEntry[] = [
    { label: '添加文件…', action: () => fileInputRef.current?.click() },
    { label: '粘贴图片', action: () => void pasteImageFromClipboard() },
    {
      label: '添加链接…',
      action: () => setShowLinkDialog(true),
    },
  ]

  const weekdayLabels = ['一', '二', '三', '四', '五', '六', '日']

  return (
    <aside className="detail-pane" aria-label="任务详情">
      <button
        type="button"
        className="icon-btn detail-mobile-close mobile-only"
        onClick={onCloseMobile}
        aria-label="关闭详情"
      >
        <X size={18} />
      </button>

      <div
        className="detail-scroll"
        onPaste={(event) => {
          const files = event.clipboardData.files
          if (files && files.length > 0) {
            event.preventDefault()
            void handleFiles(files)
          }
        }}
      >
        <div className="detail-content">
          <div className="detail-title-row">
            <button
              type="button"
              className="detail-check"
              onClick={() =>
                dispatch({ type: 'TOGGLE_COMPLETE', payload: { id: task.id, today } })
              }
              aria-label={completed ? '取消完成' : '完成'}
              title={completed ? '取消完成' : '完成'}
            >
              {completed ? <CircleCheck size={17} /> : <Circle size={17} />}
            </button>
            <textarea
              ref={titleRef}
              rows={1}
              className={`detail-title-input ${completed ? 'completed' : ''}`}
              value={titleDraft}
              onChange={(event) => setTitleDraft(event.target.value)}
              onBlur={commitTitle}
              onKeyDown={(event) => {
                if (event.key === 'Enter' && !event.shiftKey) {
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
            <button
              type="button"
              className={`detail-star ${task.important ? 'active' : ''}`}
              onClick={() =>
                dispatch({
                  type: 'UPDATE_TASK',
                  payload: { id: task.id, patch: { important: !task.important } },
                })
              }
              aria-label={task.important ? '取消重要' : '标记重要'}
              title={task.important ? '取消重要' : '标记重要'}
              aria-pressed={task.important}
            >
              <Star size={14} fill={task.important ? 'currentColor' : 'none'} />
            </button>
          </div>

          <div className="steps-section">
            {steps.map((step) => (
              <StepRow key={step.id} step={step} dispatch={dispatch} />
            ))}
            <div
              className="add-step-row"
              onClick={() => stepInputRef.current?.focus()}
            >
              <Plus size={12} strokeWidth={2.5} className="add-step-plus" aria-hidden="true" />
              <input
                ref={stepInputRef}
                className="add-step-input"
                value={newStep}
                onChange={(event) => setNewStep(event.target.value)}
                placeholder="添加步骤"
                aria-label="添加步骤"
                onKeyDown={(event) => {
                  if (event.key === 'Enter') {
                    event.preventDefault()
                    submitStep()
                  }
                }}
                maxLength={200}
              />
            </div>
          </div>

          <div className="detail-divider" />

          <div className="detail-actions">
            <button
              type="button"
              className="action-row"
              onClick={() =>
                dispatch({ type: 'TOGGLE_MY_DAY', payload: { id: task.id, date: today } })
              }
            >
              <Sun size={13} className="action-icon" aria-hidden="true" />
              <span>{inMyDay ? '从“我的一天”移除' : '添加到“我的一天”'}</span>
            </button>

            <button type="button" className="action-row" onClick={toggleReminderPopover}>
              <Bell size={13} className="action-icon" aria-hidden="true" />
              <span>
                {task.reminderAt ? `提醒我 · ${formatReminder(task.reminderAt, today)}` : '提醒我'}
              </span>
            </button>
            {activePopover === 'reminder' && (
              <div className="popover-panel">
                <div className="popover-title">提醒</div>
                {task.reminderAt ? (
                  <>
                    <input
                      type="datetime-local"
                      className="field-input"
                      value={task.reminderAt.slice(0, 16)}
                      onChange={(event) =>
                        dispatch({
                          type: 'UPDATE_TASK',
                          payload: { id: task.id, patch: { reminderAt: event.target.value || null } },
                        })
                      }
                      aria-label="提醒时间"
                    />
                    <div className="popover-buttons">
                      <button
                        type="button"
                        className="popover-btn danger-text"
                        onClick={() => {
                          dispatch({
                            type: 'UPDATE_TASK',
                            payload: { id: task.id, patch: { reminderAt: null } },
                          })
                          setActivePopover(null)
                        }}
                      >
                        清除提醒
                      </button>
                      <span className="spacer" />
                      <button
                        type="button"
                        className="popover-btn"
                        onClick={() => setActivePopover(null)}
                      >
                        完成
                      </button>
                    </div>
                  </>
                ) : (
                  <button
                    type="button"
                    className="popover-btn"
                    onClick={() =>
                      dispatch({
                        type: 'UPDATE_TASK',
                        payload: { id: task.id, patch: { reminderAt: defaultReminderValue(task) } },
                      })
                    }
                  >
                    添加提醒
                  </button>
                )}
              </div>
            )}

            <button
              type="button"
              className="action-row"
              onClick={() => setActivePopover(activePopover === 'due' ? null : 'due')}
            >
              <Calendar size={13} className="action-icon" aria-hidden="true" />
              <span>
                {task.dueDate ? `截止日期 · ${formatDateKeyLabel(task.dueDate, today)}` : '添加截止日期'}
              </span>
            </button>
            {activePopover === 'due' && (
              <div className="popover-panel">
                <div className="popover-title">截止日期</div>
                <input
                  type="date"
                  className="field-input"
                  value={task.dueDate ?? today}
                  onChange={(event) =>
                    dispatch({
                      type: 'UPDATE_TASK',
                      payload: { id: task.id, patch: { dueDate: event.target.value || null } },
                    })
                  }
                  aria-label="截止日期"
                />
                <div className="popover-buttons">
                  <button
                    type="button"
                    className="popover-btn"
                    onClick={() =>
                      dispatch({
                        type: 'UPDATE_TASK',
                        payload: { id: task.id, patch: { dueDate: today } },
                      })
                    }
                  >
                    今天
                  </button>
                  <button
                    type="button"
                    className="popover-btn"
                    onClick={() =>
                      dispatch({
                        type: 'UPDATE_TASK',
                        payload: { id: task.id, patch: { dueDate: addDaysKey(today, 1) } },
                      })
                    }
                  >
                    明天
                  </button>
                  <span className="spacer" />
                  {task.dueDate && (
                    <button
                      type="button"
                      className="popover-btn danger-text"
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
            )}

            <button
              type="button"
              className="action-row"
              onClick={() => setActivePopover(activePopover === 'repeat' ? null : 'repeat')}
            >
              <Repeat2 size={13} className="action-icon" aria-hidden="true" />
              <span>
                {recurrence.type !== 'none' ? `重复 · ${recurrenceLabel(recurrence)}` : '重复'}
              </span>
            </button>
            {activePopover === 'repeat' && (
              <div className="popover-panel">
                <div className="popover-title">重复</div>
                <select
                  className="field-input"
                  value={recurrence.type}
                  onChange={(event) => {
                    const type = event.target.value as RecurrenceType
                    dispatch({
                      type: 'UPDATE_TASK',
                      payload: {
                        id: task.id,
                        patch: {
                          recurrence:
                            type === 'none'
                              ? { type, interval: 1, daysOfWeek: [] }
                              : { ...recurrence, type },
                        },
                      },
                    })
                  }}
                  aria-label="重复"
                >
                  {RECURRENCE_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {option.label}
                    </option>
                  ))}
                </select>
                {recurrence.type !== 'none' && (
                  <>
                    <div className="stepper-row">
                      <span>
                        间隔：每 {recurrence.interval} {recurrenceUnitLabel(recurrence.type)}
                      </span>
                      <span className="spacer" />
                      <button
                        type="button"
                        className="stepper-btn"
                        disabled={recurrence.interval <= 1}
                        onClick={() =>
                          dispatch({
                            type: 'UPDATE_TASK',
                            payload: {
                              id: task.id,
                              patch: {
                                recurrence: {
                                  ...recurrence,
                                  interval: Math.max(1, recurrence.interval - 1),
                                },
                              },
                            },
                          })
                        }
                        aria-label="减小间隔"
                      >
                        −
                      </button>
                      <button
                        type="button"
                        className="stepper-btn"
                        onClick={() =>
                          dispatch({
                            type: 'UPDATE_TASK',
                            payload: {
                              id: task.id,
                              patch: {
                                recurrence: {
                                  ...recurrence,
                                  interval: Math.min(365, recurrence.interval + 1),
                                },
                              },
                            },
                          })
                        }
                        aria-label="增大间隔"
                      >
                        +
                      </button>
                    </div>
                    {recurrence.type === 'weekly' && (
                      <div className="weekday-row">
                        {weekdayLabels.map((label, index) => {
                          const day = index + 1
                          const selected = (recurrence.daysOfWeek ?? []).includes(day)
                          return (
                            <button
                              key={day}
                              type="button"
                              className={`weekday-btn ${selected ? 'active' : ''}`}
                              onClick={() => {
                                const current = recurrence.daysOfWeek ?? []
                                const next = selected
                                  ? current.filter((value) => value !== day)
                                  : [...current, day].sort((a, b) => a - b)
                                dispatch({
                                  type: 'UPDATE_TASK',
                                  payload: {
                                    id: task.id,
                                    patch: { recurrence: { ...recurrence, daysOfWeek: next } },
                                  },
                                })
                              }}
                              aria-pressed={selected}
                            >
                              {label}
                            </button>
                          )
                        })}
                      </div>
                    )}
                    <div>
                      <button
                        type="button"
                        className="popover-btn danger-text"
                        onClick={() =>
                          dispatch({
                            type: 'UPDATE_TASK',
                            payload: {
                              id: task.id,
                              patch: {
                                recurrence: { type: 'none', interval: 1, daysOfWeek: [] },
                              },
                            },
                          })
                        }
                      >
                        不再重复
                      </button>
                    </div>
                  </>
                )}
              </div>
            )}

            <div className="detail-divider" />

            <button
              type="button"
              className="action-row"
              onClick={(event) => {
                const rect = event.currentTarget.getBoundingClientRect()
                setFileMenu({ x: rect.left, y: rect.bottom + 4 })
              }}
            >
              <Paperclip size={13} className="action-icon" aria-hidden="true" />
              <span>添加文件</span>
            </button>
            <input
              ref={fileInputRef}
              type="file"
              multiple
              className="sr-only"
              onChange={(event) => {
                const files = event.target.files
                if (files && files.length > 0) void handleFiles(files)
                event.target.value = ''
              }}
            />

            {attachments.map((attachment) => (
              <div key={attachment.id} className="attachment-row">
                <div className="attachment-thumb" aria-hidden="true">
                  {attachment.kind === 'image' && attachment.storedPath ? (
                    <img src={attachment.storedPath} alt="" />
                  ) : attachment.kind === 'link' ? (
                    <LinkIcon size={12} />
                  ) : (
                    <FileText size={12} />
                  )}
                </div>
                <div className="attachment-copy">
                  <button
                    type="button"
                    className="attachment-name"
                    onClick={() => openAttachment(attachment)}
                    title="打开"
                  >
                    {attachment.displayName}
                  </button>
                  {attachment.kind === 'link' && attachment.webLink && (
                    <span className="attachment-link">{attachment.webLink}</span>
                  )}
                </div>
                <button
                  type="button"
                  className="attachment-remove"
                  onClick={() =>
                    dispatch({ type: 'REMOVE_ATTACHMENT', payload: { id: attachment.id } })
                  }
                  aria-label="删除附件"
                  title="删除附件"
                >
                  <X size={10} strokeWidth={2.5} />
                </button>
              </div>
            ))}

            <textarea
              ref={notesRef}
              rows={1}
              className="notes-input"
              value={task.notes}
              onChange={(event) =>
                dispatch({
                  type: 'UPDATE_TASK',
                  payload: { id: task.id, patch: { notes: event.target.value } },
                })
              }
              placeholder="添加备注"
              aria-label="添加备注"
            />
          </div>
        </div>
      </div>

      <footer className="detail-footer">
        <ChevronRight size={10} strokeWidth={2.5} className="detail-footer-chevron" aria-hidden="true" />
        <span className="detail-footer-text">由 Todo 创建 {formatCreatedAt(task.createdAt)}</span>
        <span className="spacer" />
        <button
          type="button"
          className="detail-delete-btn"
          onClick={() => onDelete(task.id)}
          aria-label="删除任务"
          title="删除任务"
        >
          <Trash2 size={13} />
        </button>
      </footer>

      {fileMenu && (
        <ContextMenu
          x={fileMenu.x}
          y={fileMenu.y}
          items={fileMenuItems}
          onClose={() => setFileMenu(null)}
        />
      )}
      {showLinkDialog && (
        <LinkDialog
          onAdd={(url, name) => {
            dispatch({
              type: 'ADD_ATTACHMENT',
              payload: {
                taskId: task.id,
                kind: 'link',
                displayName: name || url,
                storedPath: '',
                webLink: url,
              },
            })
            setShowLinkDialog(false)
          }}
          onClose={() => setShowLinkDialog(false)}
        />
      )}
    </aside>
  )
}
