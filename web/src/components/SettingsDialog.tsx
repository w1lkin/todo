import { useEffect, useRef, useState } from 'react'
import { Download, Settings, Upload, X } from 'lucide-react'
import {
  SMART_VIEWS,
  type Appearance,
  type AppState,
} from '../types'

interface SettingsDialogProps {
  state: AppState
  onSetAppearance: (appearance: Appearance) => void
  onSetSidebarVisible: (token: string, visible: boolean) => void
  onExport: () => void
  onImportFile: (file: File) => void
  onClose: () => void
}

export default function SettingsDialog({
  state,
  onSetAppearance,
  onSetSidebarVisible,
  onExport,
  onImportFile,
  onClose,
}: SettingsDialogProps) {
  const [tab, setTab] = useState<'general' | 'data'>('general')
  const [notifPermission, setNotifPermission] = useState<
    NotificationPermission | 'unsupported'
  >(() => (typeof Notification === 'undefined' ? 'unsupported' : Notification.permission))
  const fileInputRef = useRef<HTMLInputElement>(null)

  const notifLabel =
    notifPermission === 'unsupported'
      ? '当前浏览器不支持'
      : notifPermission === 'granted'
        ? '已允许'
        : notifPermission === 'denied'
          ? '已拒绝（需在浏览器站点设置中恢复）'
          : '未授权'

  const requestNotificationPermission = async () => {
    if (typeof Notification === 'undefined') return
    const result = await Notification.requestPermission()
    setNotifPermission(result)
  }

  const sendTestNotification = () => {
    if (typeof Notification === 'undefined' || Notification.permission !== 'granted') return
    new Notification('Todo 测试通知', {
      body: '通知已开启，到达提醒时间时会在这里提示你。',
    })
  }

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

  const isVisible = (token: string) => !state.hiddenSidebarItems.includes(token)

  return (
    <div
      className="dialog-backdrop"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose()
      }}
    >
      <div className="settings-card" role="dialog" aria-modal="true" aria-label="设置">
        <header className="settings-head">
          <h2>设置</h2>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="关闭设置">
            <X size={18} />
          </button>
        </header>
        <div className="settings-tabs" role="tablist">
          <button
            type="button"
            role="tab"
            aria-selected={tab === 'general'}
            className={`settings-tab ${tab === 'general' ? 'active' : ''}`}
            onClick={() => setTab('general')}
          >
            <Settings size={14} />
            通用
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={tab === 'data'}
            className={`settings-tab ${tab === 'data' ? 'active' : ''}`}
            onClick={() => setTab('data')}
          >
            <Download size={14} />
            数据
          </button>
        </div>

        <div className="settings-body">
          {tab === 'general' ? (
            <>
              <section className="settings-section">
                <h3>外观</h3>
                <div className="settings-row">
                  <span className="settings-label">外观</span>
                  <select
                    className="field-select"
                    value={state.appearance}
                    aria-label="外观"
                    onChange={(event) => onSetAppearance(event.target.value as Appearance)}
                  >
                    <option value="system">跟随系统</option>
                    <option value="light">浅色</option>
                    <option value="dark">深色</option>
                  </select>
                </div>
              </section>

              <section className="settings-section">
                <h3>显示/隐藏列表</h3>
                <div className="settings-toggle-list">
                  {SMART_VIEWS.map((item) => {
                    const visible = isVisible(item.key)
                    return (
                      <div className="settings-toggle-row" key={item.key}>
                        <span>{item.label}</span>
                        <button
                          type="button"
                          role="switch"
                          aria-checked={visible}
                          aria-label={item.label}
                          className={`switch ${visible ? 'on' : ''}`}
                          onClick={() => onSetSidebarVisible(item.key, !visible)}
                        >
                          <span className="switch-thumb" />
                        </button>
                      </div>
                    )
                  })}
                  {state.lists.map((list) => {
                    const token = `list:${list.id}`
                    const visible = isVisible(token)
                    const label = list.isDefault ? `${list.name}（默认列表）` : list.name
                    return (
                      <div className="settings-toggle-row" key={list.id}>
                        <span>{label}</span>
                        <button
                          type="button"
                          role="switch"
                          aria-checked={visible}
                          aria-label={label}
                          className={`switch ${visible ? 'on' : ''}`}
                          onClick={() => onSetSidebarVisible(token, !visible)}
                        >
                          <span className="switch-thumb" />
                        </button>
                      </div>
                    )
                  })}
                </div>
              </section>

              <section className="settings-section">
                <h3>通知</h3>
                <div className="settings-row">
                  <span className="settings-label">通知权限</span>
                  <span className="settings-value">{notifLabel}</span>
                </div>
                <div className="settings-button-row">
                  <button
                    type="button"
                    className="settings-action-btn"
                    disabled={notifPermission === 'granted' || notifPermission === 'unsupported'}
                    onClick={requestNotificationPermission}
                  >
                    请求通知权限
                  </button>
                  <button
                    type="button"
                    className="settings-action-btn"
                    disabled={notifPermission !== 'granted'}
                    onClick={sendTestNotification}
                  >
                    发送测试通知
                  </button>
                </div>
                <p className="settings-hint">网页版提醒仅在页面打开时触发。</p>
              </section>
            </>
          ) : (
            <>
              <section className="settings-section">
                <h3>备份与还原</h3>
                <p className="settings-hint">
                  导出 JSON 备份文件；导入会覆盖当前浏览器中的所有数据。
                </p>
                <div className="settings-button-row">
                  <button type="button" className="settings-action-btn" onClick={onExport}>
                    <Download size={14} />
                    导出备份
                  </button>
                  <button
                    type="button"
                    className="settings-action-btn"
                    onClick={() => fileInputRef.current?.click()}
                  >
                    <Upload size={14} />
                    导入备份…
                  </button>
                  <input
                    ref={fileInputRef}
                    type="file"
                    accept="application/json,.json"
                    className="sr-only"
                    onChange={(event) => {
                      const file = event.target.files?.[0]
                      if (file) onImportFile(file)
                      event.target.value = ''
                    }}
                  />
                </div>
              </section>
              <section className="settings-section">
                <h3>本地数据</h3>
                <p className="settings-hint">数据仅保存在当前浏览器，不会上传。</p>
              </section>
            </>
          )}
        </div>
      </div>
    </div>
  )
}
