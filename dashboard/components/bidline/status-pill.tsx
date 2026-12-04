const TONES: Record<string, string> = {
  LIVE: "border-emerald-500/30 bg-emerald-500/10 text-emerald-300",
  REPLAY: "border-sky-500/30 bg-sky-500/10 text-sky-300",
  FIXTURE: "border-slate-500/30 bg-slate-500/10 text-slate-300",
  PENDING: "border-amber-500/30 bg-amber-500/10 text-amber-300",
  OPEN: "border-amber-500/30 bg-amber-500/10 text-amber-300",
  SETTLED: "border-emerald-500/30 bg-emerald-500/10 text-emerald-300",
  CONFIRMED: "border-emerald-500/30 bg-emerald-500/10 text-emerald-300",
  FALLBACK: "border-orange-500/30 bg-orange-500/10 text-orange-300",
  FAILED: "border-orange-500/30 bg-orange-500/10 text-orange-300",
  LIQUIDATED: "border-orange-500/30 bg-orange-500/10 text-orange-300",
  SLASHED: "border-red-500/30 bg-red-500/10 text-red-300",
  HEALTHY: "border-emerald-500/30 bg-emerald-500/10 text-emerald-300",
}

export function StatusPill({ label, pulse = false }: { label: string; pulse?: boolean }) {
  const key = label.toUpperCase()
  return (
    <span
      className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-[10px] font-semibold uppercase tracking-wider ${
        TONES[key] ?? TONES.FIXTURE
      }`}
    >
      {pulse ? <span className="h-1.5 w-1.5 animate-pulse rounded-full bg-current" aria-hidden="true" /> : null}
      {label}
    </span>
  )
}
