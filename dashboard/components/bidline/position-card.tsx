import { formatHealth, formatPrice, formatUsdc, formatWeth, shortAddress, shortHash } from "@/lib/format"
import type { Run } from "@/lib/run"

import { StatusPill } from "./status-pill"

export function PositionCard({
  run,
  state,
}: {
  run: Run
  state: "PENDING" | "OPEN" | "SETTLED" | "FALLBACK" | "LIQUIDATED" | "SLASHED"
}) {
  const { position, contracts } = run
  const health = Number(position.healthFactor) / 1e18

  return (
    <section className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5" aria-labelledby="position-title">
      <div className="mb-4 flex items-center justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Position</p>
          <h2 id="position-title" className="mt-1 text-lg font-semibold text-white">
            #{position.id} · 1 WETH
          </h2>
        </div>
        <StatusPill label={state} pulse={state === "PENDING" || state === "OPEN"} />
      </div>

      <dl className="space-y-3 text-sm">
        <div className="flex items-baseline justify-between gap-3">
          <dt className="text-slate-400">Collateral</dt>
          <dd className="font-mono tabular-nums text-slate-100">{formatWeth(position.collateralAmount)} WETH</dd>
        </div>
        <div className="flex items-baseline justify-between gap-3">
          <dt className="text-slate-400">Debt</dt>
          <dd className="font-mono tabular-nums text-slate-100">{formatUsdc(position.debtAmount)} USDC</dd>
        </div>
        <div className="flex items-baseline justify-between gap-3">
          <dt className="text-slate-400">Oracle price</dt>
          <dd className="font-mono tabular-nums text-slate-100">{formatPrice(position.priceAtOpen)}</dd>
        </div>
        <div className="flex items-center justify-between gap-3">
          <dt className="text-slate-400">Health factor</dt>
          <dd
            className={`font-mono tabular-nums ${
              health < 1 ? "text-amber-300" : health > 1.05 ? "text-emerald-300" : "text-slate-100"
            }`}
          >
            {formatHealth(position.healthFactor)}
            <span className="ml-1.5 text-[10px] uppercase tracking-wider text-slate-500">
              {health < 1 ? "unhealthy" : "healthy"}
            </span>
          </dd>
        </div>
        <div className="flex items-baseline justify-between gap-3">
          <dt className="text-slate-400">Collateral value</dt>
          <dd className="font-mono tabular-nums text-slate-100">{formatUsdc(position.collateralValue)} USDC</dd>
        </div>
        <div className="flex items-baseline justify-between gap-3 border-t border-white/[0.06] pt-3">
          <dt className="text-slate-400">Reserve price</dt>
          <dd className="font-mono tabular-nums text-slate-100">{formatUsdc(position.reserve)} USDC</dd>
        </div>
      </dl>

      <div className="mt-4 rounded-xl border border-amber-500/20 bg-amber-500/[0.06] p-3">
        <p className="text-[11px] leading-relaxed text-amber-200/80">
          <span className="font-semibold text-amber-200">Why pending?</span> Local liquidation is blocked for 300s
          while the auction opens, bids, and settles. If it fails, the market falls back to local liquidation.
        </p>
      </div>

      <div className="mt-4 space-y-2 border-t border-white/[0.06] pt-3 text-xs">
        <div className="flex items-center justify-between gap-3">
          <span className="text-slate-500">Borrower</span>
          <span className="font-mono text-slate-300" title={position.borrower}>
            {shortAddress(position.borrower)}
          </span>
        </div>
        <div className="flex items-center justify-between gap-3">
          <span className="text-slate-500">Surplus recipient</span>
          <span className="font-mono text-slate-300" title={position.borrowerRecipient}>
            {shortAddress(position.borrowerRecipient)}
          </span>
        </div>
        <div className="flex items-center justify-between gap-3">
          <span className="text-slate-500">Market</span>
          <span className="font-mono text-slate-400" title={contracts.market}>
            {shortHash(contracts.market)}
          </span>
        </div>
      </div>
    </section>
  )
}
