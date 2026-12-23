import { useEffect, useRef, useState } from 'react'
import { Trash2, X } from 'lucide-react'
import { splitIcon } from '../logic'
import { parseListDraft } from '../store'
import {
  DEFAULT_ICON,
  ICON_PRESETS,
  THEMES,
  THEME_ORDER,
  type ThemeColor,
  type TodoList,
} from '../types'

interface ListModalProps {
  mode: 'create' | 'edit'
  list?: TodoList
  taskCount?: number
  canDelete: boolean
  onClose: () => void
  onSave: (data: { name: string; icon: string; color: ThemeColor }) => void
  onDelete?: () => void
}

export default function ListModal({
  mode,
  list,
  taskCount = 0,
  canDelete,
  onClose,
  onSave,
  onDelete,
}: ListModalProps) {
  const [rawName, setRawName] = useState(list?.name ?? '')
  const [icon, setIcon] = useState(list?.icon ?? DEFAULT_ICON)
  const [color, setColor] = useState<ThemeColor>(list?.color ?? 'blue')
  const [confirmDelete, setConfirmDelete] = useState(false)
  const inputRef = useRef<HTMLInputElement>(null)

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKeyDown)
    const previousOverflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    inputRef.current?.focus()
    return () => {
      window.removeEventListener('keydown', onKeyDown)
      document.body.style.overflow = previousOverflow
    }
  }, [onClose])

  const parsed = splitIcon(rawName)
  const previewIcon = parsed.icon || icon || DEFAULT_ICON
  const previewName = parsed.icon ? parsed.name : rawName.trim()
  const theme = THEMES[color]
  const canSubmit = mode === 'create' ? rawName.trim().length > 0 : true

  const selectPreset = (preset: string) => {
    if (parsed.icon) {
      setRawName(parsed.name)
    }
    setIcon(preset)
  }

  return (
    <div
      className="modal-backdrop"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose()
      }}
    >
      <div className="modal-card" role="dialog" aria-modal="true" aria-label={mode === 'create' ? '新建列表' : '编辑列表'}>
        <header className="modal-head">
          <h2>{mode === 'create' ? '新建列表' : '编辑列表'}</h2>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="关闭">
            <X size={20} />
          </button>
        </header>

        <form
          className="modal-body"
          onSubmit={(event) => {
            event.preventDefault()
            if (!canSubmit) return
            const result = parseListDraft(rawName, icon)
            if (!result.name) return
            onSave({ name: result.name, icon: result.icon, color })
          }}
        >
          <div className="preview-card" style={{ background: theme.gradient }}>
            <span className="preview-icon">{previewIcon}</span>
            <div className="preview-text">
              <span className="preview-label">预览</span>
              <span className="preview-name">{previewName || '列表名称'}</span>
            </div>
          </div>

          <label className="modal-field">
            <span className="modal-field-label">列表名称</span>
            <input
              ref={inputRef}
              className="text-input"
              value={rawName}
              onChange={(event) => setRawName(event.target.value)}
              placeholder="例如：📁 工作"
              maxLength={40}
              autoComplete="off"
            />
            <span className="modal-hint">可直接输入 emoji 前缀（如 📁 工作），会自动拆分为图标和名称</span>
          </label>

          <div className="modal-field">
            <span className="modal-field-label">选择图标</span>
            <div className="icon-grid">
              {ICON_PRESETS.map((preset) => (
                <button
                  key={preset}
                  type="button"
                  className={`icon-option ${previewIcon === preset ? 'active' : ''}`}
                  onClick={() => selectPreset(preset)}
                  aria-label={`使用图标 ${preset}`}
                  aria-pressed={previewIcon === preset}
                >
                  {preset}
                </button>
              ))}
            </div>
          </div>

          <div className="modal-field">
            <span className="modal-field-label">主题颜色</span>
            <div className="color-grid">
              {THEME_ORDER.map((key) => (
                <button
                  key={key}
                  type="button"
                  className={`color-option ${color === key ? 'active' : ''}`}
                  style={{ background: THEMES[key].gradient }}
                  onClick={() => setColor(key)}
                  aria-label={THEMES[key].label}
                  title={THEMES[key].label}
                  aria-pressed={color === key}
                />
              ))}
            </div>
          </div>

          {confirmDelete && list && (
            <div className="delete-confirm" role="alert">
              <p>
                确认删除列表「{list.name}」及其中的 {taskCount} 项任务？此操作不可撤销。
              </p>
              <div className="delete-confirm-actions">
                <button
                  type="button"
                  className="secondary-btn"
                  onClick={() => setConfirmDelete(false)}
                >
                  取消
                </button>
                <button type="button" className="danger-solid-btn" onClick={onDelete}>
                  确认删除
                </button>
              </div>
            </div>
          )}

          <footer className="modal-footer">
            {mode === 'edit' && canDelete && onDelete && !confirmDelete && (
              <button
                type="button"
                className="danger-btn modal-delete"
                onClick={() => setConfirmDelete(true)}
              >
                <Trash2 size={15} />
                删除列表
              </button>
            )}
            <div className="modal-footer-right">
              <button type="button" className="secondary-btn" onClick={onClose}>
                取消
              </button>
              <button type="submit" className="primary-btn" disabled={!canSubmit}>
                {mode === 'create' ? '创建列表' : '保存修改'}
              </button>
            </div>
          </footer>
        </form>
      </div>
    </div>
  )
}
