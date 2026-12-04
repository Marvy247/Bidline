"use client"

import { useEffect, useRef, useState } from "react"

import { formatUsdc } from "@/lib/format"

export function SurplusCounter({
  value,
  size = "lg",
}: {
  value: string
  size?: "lg" | "md"
}) {
  const target = Number(value) / 1e6
  const [display, setDisplay] = useState(target)
  const previous = useRef(target)

  useEffect(() => {
    const from = previous.current
    previous.current = target

    if (typeof window === "undefined" || window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setDisplay(target)
      return
    }
    if (from === target) return

    const start = performance.now()
    const duration = 1200
    let frame = 0

    const tick = (now: number) => {
      const progress = Math.min((now - start) / duration, 1)
      const eased = 1 - Math.pow(1 - progress, 3)
      setDisplay(from + (target - from) * eased)
      if (progress < 1) frame = requestAnimationFrame(tick)
    }

    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [target])

  return (
    <span
      className={`font-mono tabular-nums tracking-tight text-white ${
        size === "lg" ? "text-5xl sm:text-6xl" : "text-3xl"
      }`}
      aria-live="polite"
      aria-label={`Borrower surplus ${formatUsdc(value)} USDC`}
    >
      ${display.toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
    </span>
  )
}
