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

export default function ListBackground() {
  return (
    <svg
      className="list-background"
      viewBox="0 0 1000 800"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <defs>
        <linearGradient id="todo-sky" x1="0" y1="0" x2="550" y2="544" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#215273" />
          <stop offset="0.42" stopColor="#307094" />
          <stop offset="0.72" stopColor="#61a1b8" />
          <stop offset="0.88" stopColor="#b8d6d1" />
          <stop offset="1" stopColor="#f7ebc2" />
        </linearGradient>
        <radialGradient id="todo-glow" cx="0.5" cy="0.5" r="0.5">
          <stop offset="0" stopColor="#ffedb8" stopOpacity="0.8" />
          <stop offset="1" stopColor="#ffedb8" stopOpacity="0" />
        </radialGradient>
        <linearGradient id="todo-far" x1="0" y1="424" x2="0" y2="600" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#3d6b8a" />
          <stop offset="1" stopColor="#294d6e" />
        </linearGradient>
        <linearGradient id="todo-mid" x1="0" y1="496" x2="0" y2="680" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#335c7a" />
          <stop offset="1" stopColor="#1f3d5c" />
        </linearGradient>
        <linearGradient id="todo-near" x1="0" y1="608" x2="0" y2="800" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#264769" />
          <stop offset="1" stopColor="#12263f" />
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
