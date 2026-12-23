import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { Check, ChevronRight } from 'lucide-react'

export interface MenuEntry {
  type?: 'divider'
  label?: string
  action?: () => void
  danger?: boolean
  disabled?: boolean
  checked?: boolean
  submenu?: MenuEntry[]
}

interface ContextMenuProps {
  x: number
  y: number
  items: MenuEntry[]
  onClose: () => void
}

export default function ContextMenu({ x, y, items, onClose }: ContextMenuProps) {
  const [openSub, setOpenSub] = useState<number | null>(null)
  const menuRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const onDown = (event: MouseEvent) => {
      if (menuRef.current && !menuRef.current.contains(event.target as Node)) onClose()
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        onClose()
      }
    }
    document.addEventListener('mousedown', onDown, true)
    document.addEventListener('keydown', onKey)
    window.addEventListener('resize', onClose)
    window.addEventListener('scroll', onClose, true)
    return () => {
      document.removeEventListener('mousedown', onDown, true)
      document.removeEventListener('keydown', onKey)
      window.removeEventListener('resize', onClose)
      window.removeEventListener('scroll', onClose, true)
    }
  }, [onClose])

  const estimatedHeight = items.length * 28 + 10
  const left = Math.max(8, Math.min(x, window.innerWidth - 208))
  const top = Math.max(8, Math.min(y, window.innerHeight - estimatedHeight - 8))
  const flipSub = left > window.innerWidth - 430

  return createPortal(
    <div
      ref={menuRef}
      className="context-menu"
      role="menu"
      style={{ left, top }}
      onContextMenu={(event) => event.preventDefault()}
    >
      {items.map((entry, index) => {
        if (entry.type === 'divider') {
          return <div key={`divider-${index}`} className="menu-divider" role="separator" />
        }
        const key = `${entry.label ?? ''}-${index}`
        const hasCheck = entry.checked !== undefined
        return (
          <div
            key={key}
            className="menu-item-wrap"
            onMouseEnter={() => setOpenSub(entry.submenu ? index : null)}
          >
            <button
              type="button"
              role="menuitem"
              className={`menu-item ${entry.danger ? 'danger' : ''} ${entry.disabled ? 'disabled' : ''}`}
              disabled={entry.disabled}
              onClick={(event) => {
                event.stopPropagation()
                if (entry.disabled) return
                if (entry.submenu) {
                  setOpenSub(openSub === index ? null : index)
                  return
                }
                entry.action?.()
                onClose()
              }}
            >
              {hasCheck && (
                <span className="menu-check" aria-hidden="true">
                  {entry.checked ? <Check size={12} strokeWidth={2.5} /> : null}
                </span>
              )}
              <span className="menu-label">{entry.label}</span>
              {entry.submenu && <ChevronRight size={12} className="menu-arrow" aria-hidden="true" />}
            </button>
            {entry.submenu && openSub === index && (
              <div className={`context-menu context-submenu ${flipSub ? 'flip' : ''}`} role="menu">
                {entry.submenu.map((sub, subIndex) => {
                  if (sub.type === 'divider') {
                    return <div key={`sub-divider-${subIndex}`} className="menu-divider" />
                  }
                  return (
                    <button
                      key={`${sub.label ?? ''}-${subIndex}`}
                      type="button"
                      role="menuitem"
                      className={`menu-item ${sub.danger ? 'danger' : ''} ${sub.disabled ? 'disabled' : ''}`}
                      disabled={sub.disabled}
                      onClick={(event) => {
                        event.stopPropagation()
                        if (sub.disabled) return
                        sub.action?.()
                        onClose()
                      }}
                    >
                      {sub.checked !== undefined && (
                        <span className="menu-check" aria-hidden="true">
                          {sub.checked ? <Check size={12} strokeWidth={2.5} /> : null}
                        </span>
                      )}
                      <span className="menu-label">{sub.label}</span>
                    </button>
                  )
                })}
              </div>
            )}
          </div>
        )
      })}
    </div>,
    document.body,
  )
}
