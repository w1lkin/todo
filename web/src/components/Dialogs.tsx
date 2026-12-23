import { useEffect, useRef, useState } from 'react'

export interface DialogAction {
  label: string
  onClick: () => void
  kind?: 'default' | 'cancel' | 'danger' | 'primary'
}

export function ConfirmDialog({
  title,
  message,
  actions,
  onClose,
}: {
  title: string
  message?: string
  actions: DialogAction[]
  onClose: () => void
}) {
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        onClose()
      }
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [onClose])

  return (
    <div className="dialog-backdrop">
      <div className="dialog-card" role="alertdialog" aria-modal="true" aria-label={title}>
        <h2 className="dialog-title">{title}</h2>
        {message && <p className="dialog-message">{message}</p>}
        <div className="dialog-actions">
          {actions.map((action) => (
            <button
              key={action.label}
              type="button"
              className={`dialog-btn ${action.kind ?? 'default'}`}
              onClick={action.onClick}
            >
              {action.label}
            </button>
          ))}
        </div>
      </div>
    </div>
  )
}

export function PromptDialog({
  title,
  message,
  initialValue = '',
  placeholder,
  confirmLabel = '确定',
  validate = (value: string) => value.trim().length > 0,
  onSubmit,
  onClose,
}: {
  title: string
  message?: string
  initialValue?: string
  placeholder?: string
  confirmLabel?: string
  validate?: (value: string) => boolean
  onSubmit: (value: string) => void
  onClose: () => void
}) {
  const [value, setValue] = useState(initialValue)
  const inputRef = useRef<HTMLInputElement>(null)
  const canSubmit = validate(value)

  useEffect(() => {
    inputRef.current?.focus()
    inputRef.current?.select()
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        onClose()
      }
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [onClose])

  return (
    <div className="dialog-backdrop">
      <form
        className="dialog-card"
        role="dialog"
        aria-modal="true"
        aria-label={title}
        onSubmit={(event) => {
          event.preventDefault()
          if (!canSubmit) return
          onSubmit(value)
        }}
      >
        <h2 className="dialog-title">{title}</h2>
        {message && <p className="dialog-message">{message}</p>}
        <input
          ref={inputRef}
          className="dialog-input"
          value={value}
          placeholder={placeholder}
          onChange={(event) => setValue(event.target.value)}
          autoComplete="off"
        />
        <div className="dialog-actions dialog-actions-row">
          <button type="button" className="dialog-btn cancel" onClick={onClose}>
            取消
          </button>
          <button type="submit" className="dialog-btn primary" disabled={!canSubmit}>
            {confirmLabel}
          </button>
        </div>
      </form>
    </div>
  )
}

export function LinkDialog({
  onAdd,
  onClose,
}: {
  onAdd: (url: string, name: string) => void
  onClose: () => void
}) {
  const [url, setUrl] = useState('')
  const [name, setName] = useState('')
  const urlRef = useRef<HTMLInputElement>(null)
  const canSubmit = (() => {
    const trimmed = url.trim()
    if (!trimmed) return false
    try {
      const parsed = new URL(trimmed)
      return !!parsed.protocol
    } catch {
      return false
    }
  })()

  useEffect(() => {
    urlRef.current?.focus()
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        onClose()
      }
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [onClose])

  return (
    <div className="dialog-backdrop">
      <form
        className="dialog-card"
        role="dialog"
        aria-modal="true"
        aria-label="添加链接"
        onSubmit={(event) => {
          event.preventDefault()
          if (!canSubmit) return
          onAdd(url.trim(), name.trim())
        }}
      >
        <h2 className="dialog-title">添加链接</h2>
        <p className="dialog-message">输入网页链接，可同时填写显示名称。</p>
        <input
          ref={urlRef}
          className="dialog-input"
          value={url}
          placeholder="https://…"
          onChange={(event) => setUrl(event.target.value)}
          autoComplete="off"
        />
        <input
          className="dialog-input"
          value={name}
          placeholder="名称（可选）"
          onChange={(event) => setName(event.target.value)}
          autoComplete="off"
        />
        <div className="dialog-actions dialog-actions-row">
          <button type="button" className="dialog-btn cancel" onClick={onClose}>
            取消
          </button>
          <button type="submit" className="dialog-btn primary" disabled={!canSubmit}>
            添加
          </button>
        </div>
      </form>
    </div>
  )
}
