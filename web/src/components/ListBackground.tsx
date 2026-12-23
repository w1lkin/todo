import { THEMES, type ThemeColor } from '../types'

const STARS = (() => {
  let seed = 20261222
  const next = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0
    return seed / 4294967296
  }
  return Array.from({ length: 80 }, () => ({
    x: next() * 1000,
    y: next() * 336,
    r: 0.5 + next() * 1.1,
    alpha: 0.18 + next() * 0.47,
  }))
})()

function parseHex(hex: string): [number, number, number] {
  const clean = hex.replace('#', '')
  const full = clean.length === 3
    ? clean.split('').map((c) => c + c).join('')
    : clean
  const value = Number.parseInt(full || '000000', 16)
  return [(value >> 16) & 255, (value >> 8) & 255, value & 255]
}

function mix(from: string, to: string, ratio: number): string {
  const [r1, g1, b1] = parseHex(from)
  const [r2, g2, b2] = parseHex(to)
  const t = Math.min(1, Math.max(0, ratio))
  const toHex = (v: number) => Math.round(v).toString(16).padStart(2, '0')
  return `#${toHex(r1 + (r2 - r1) * t)}${toHex(g1 + (g2 - g1) * t)}${toHex(b1 + (b2 - b1) * t)}`
}

function palette(color: ThemeColor) {
  const theme = THEMES[color] ?? THEMES.blue
  const accent = theme.accent
  const strong = theme.accentStrong
  return {
    sky: [
      strong,
      mix(strong, accent, 0.55),
      accent,
      mix(accent, '#ffffff', 0.55),
      mix(theme.soft, '#f7ebc2', 0.42),
    ],
    far: [mix(strong, '#1d3a55', 0.4), mix(strong, '#0f2033', 0.62)],
    mid: [mix(strong, '#14293f', 0.52), mix(strong, '#091522', 0.74)],
    near: [mix(strong, '#0b1626', 0.64), mix(strong, '#050b14', 0.84)],
  }
}

export default function ListBackground({ color = 'blue' }: { color?: ThemeColor }) {
  const { sky, far, mid, near } = palette(color)
  return (
    <svg
      className="list-background"
      viewBox="0 0 1000 800"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <defs>
        <linearGradient id="todo-sky" x1="0" y1="0" x2="550" y2="544" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor={sky[0]} />
          <stop offset="0.42" stopColor={sky[1]} />
          <stop offset="0.72" stopColor={sky[2]} />
          <stop offset="0.88" stopColor={sky[3]} />
          <stop offset="1" stopColor={sky[4]} />
        </linearGradient>
        <radialGradient id="todo-glow" cx="0.5" cy="0.5" r="0.5">
          <stop offset="0" stopColor="#ffedb8" stopOpacity="0.8" />
          <stop offset="1" stopColor="#ffedb8" stopOpacity="0" />
        </radialGradient>
        <linearGradient id="todo-far" x1="0" y1="424" x2="0" y2="600" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor={far[0]} />
          <stop offset="1" stopColor={far[1]} />
        </linearGradient>
        <linearGradient id="todo-mid" x1="0" y1="496" x2="0" y2="680" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor={mid[0]} />
          <stop offset="1" stopColor={mid[1]} />
        </linearGradient>
        <linearGradient id="todo-near" x1="0" y1="608" x2="0" y2="800" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor={near[0]} />
          <stop offset="1" stopColor={near[1]} />
        </linearGradient>
      </defs>
      <rect width="1000" height="800" fill="url(#todo-sky)" />
      {STARS.map((star, index) => (
        <circle
          key={index}
          cx={star.x}
          cy={star.y}
          r={star.r}
          fill="#ffffff"
          opacity={star.alpha}
        />
      ))}
      <ellipse cx="500" cy="472" rx="450" ry="112" fill="url(#todo-glow)" />
      <path
        d="M0,480 C50,456 100,432 160,440 C220,424 280,480 340,464 C420,448 480,432 550,448 C640,456 700,488 780,480 C860,456 930,432 1000,456 L1000,800 L0,800 Z"
        fill="url(#todo-far)"
      />
      <path
        d="M0,544 C100,520 200,488 300,512 C440,536 520,600 620,576 C750,552 880,520 1000,544 L1000,800 L0,800 Z"
        fill="url(#todo-mid)"
      />
      <path
        d="M0,640 C120,624 240,592 360,624 C520,664 600,720 720,696 C860,672 930,640 1000,656 L1000,800 L0,800 Z"
        fill="url(#todo-near)"
      />
      <path
        d="M80,688 C200,712 300,744 420,728 M520,752 C640,736 780,760 900,736"
        fill="none"
        stroke="#ffffff"
        strokeOpacity="0.16"
        strokeWidth="1.2"
      />
    </svg>
  )
}
