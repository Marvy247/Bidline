import { CheckCircle2, CircleDashed, Gavel, Radio, XCircle, Zap } from "lucide-react"

import { formatUsdc, formatUtc, shortAddress, shortHash } from "@/lib/format"
import { CHAIN_META, type Run, type RunEvent } from "@/lib/run"

function eventTitle(event: RunEvent): string {
  switch (event.name) {
    case "PositionUnhealthy":
      return "PositionUnhealthy"
    case "CallbackRequested":
      return "react() → openAuction"
    case "AuctionOpened":
      return "AuctionOpened"
    case "BidPlaced":
      return "BidPlaced"
    case "AuctionSettled":
      return "AuctionSettled"
    case "AuctionFailed":
      return `AuctionFailed · ${String(event.args.reasonLabel ?? "reason " + event.args.reason)}`
    case "PositionSettled":
      return "PositionSettled"
    case "SettlementConfirmed":
      return "SettlementConfirmed"
    case "FallbackEnabled":
      return "FallbackEnabled"
    case "Liquidated":
      return "Liquidated"
    default:
      return event.name
  }
}

function eventDetail(event: RunEvent): string | null {
  switch (event.name) {
    case "PositionUnhealthy":
      return `HF < 1 · ${formatUsdc(String(event.args.debtAmount))} debt · ${formatUsdc(
        String(event.args.collateralValue),
      )} collateral`
    case "CallbackRequested":
      return `open on Unichain · auction ${shortHash(String(event.args.auctionId))}`
    case "AuctionOpened":
      return `reserve ${formatUsdc(String(event.args.reservePrice))} USDC · ${formatUtc(
        Number(event.args.deadline),
      )}`
    case "BidPlaced":
      return `${shortAddress(String(event.args.bidder))} bid ${formatUsdc(String(event.args.amount))} USDC`
    case "AuctionSettled":
      return `winner ${shortAddress(String(event.args.winner))} · ${formatUsdc(
        String(event.args.amount),
      )} USDC · surplus ${formatUsdc(String(event.args.borrowerSurplus))}`
    case "AuctionFailed":
      return "no valid bid · reserve not cleared"
    case "PositionSettled":
      return `debt repaid · collateral delivered to ${shortAddress(String(event.args.winner))}`
    case "SettlementConfirmed":
      return `solver paid ${formatUsdc(String(event.args.solverPayment))} · borrower keeps ${formatUsdc(
        String(event.args.borrowerSurplus),
      )}`
    case "FallbackEnabled":
      return "permissionless local liquidation unlocked"
    case "Liquidated":
      return `liquidator ${shortAddress(String(event.args.liquidator))} seized collateral`
    default:
      return null
  }
}

export function ChainTimeline({ run, revealed }: { run: Run; revealed: number }) {
  return (
    <section
      className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5"
      aria-labelledby="timeline-title"
    >
      <div className="mb-4 flex items-center justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Coordination</p>
          <h2 id="timeline-title" className="mt-1 text-lg font-semibold text-white">
            Three-chain timeline
          </h2>
        </div>
        <span className="font-mono text-[11px] text-slate-500">
          {Math.min(revealed, run.events.length)}/{run.events.length} hops
        </span>
      </div>

      <ol className="space-y-0" aria-label="Cross-chain event timeline">
        {run.events.map((event, index) => {
          const chain = CHAIN_META[event.chain]
          const done = index < revealed
          const active = index === revealed
          const failed = done && (event.name === "AuctionFailed" || event.name === "Liquidated")
          const prevTimestamp = index > 0 ? run.events[index - 1].blockTimestamp : null
          const delta = prevTimestamp ? event.blockTimestamp - prevTimestamp : null

          return (
            <li key={event.id} className="relative flex gap-3 pb-5 last:pb-0" aria-current={active ? "step" : undefined}>
              {index < run.events.length - 1 ? (
                <span
                  className={`absolute left-[13px] top-7 h-[calc(100%-1.5rem)] w-px ${
                    done ? "bg-white/20" : "bg-white/[0.06]"
                  }`}
                  aria-hidden="true"
                />
              ) : null}

              <span
                className={`relative z-10 mt-0.5 flex h-7 w-7 shrink-0 items-center justify-center rounded-full border ${
                  failed
                    ? "border-orange-500/40 bg-orange-500/15 text-orange-300"
                    : done
                      ? "border-emerald-500/40 bg-emerald-500/15 text-emerald-300"
                      : active
                        ? "border-sky-500/50 bg-sky-500/15 text-sky-300"
                        : "border-white/10 bg-white/[0.03] text-slate-600"
                }`}
              >
                {failed ? (
                  <XCircle className="h-3.5 w-3.5" aria-hidden="true" />
                ) : done ? (
                  <CheckCircle2 className="h-3.5 w-3.5" aria-hidden="true" />
                ) : active ? (
                  <Radio className="h-3.5 w-3.5 animate-pulse" aria-hidden="true" />
                ) : (
                  <CircleDashed className="h-3.5 w-3.5" aria-hidden="true" />
                )}
              </span>

              <div className={`min-w-0 flex-1 ${done || active ? "" : "opacity-45"}`}>
                <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                  <span className={`inline-flex items-center gap-1.5 text-[10px] font-semibold uppercase tracking-wider ${chain.color}`}>
                    <span className={`h-1.5 w-1.5 rounded-full ${chain.dot}`} aria-hidden="true" />
                    {chain.short}
                  </span>
                  <span className="text-sm font-medium text-slate-100">{eventTitle(event)}</span>
                  {delta !== null && done ? (
                    <span className="font-mono text-[10px] text-slate-500">+{delta}s</span>
                  ) : null}
                </div>
                {eventDetail(event) ? (
                  <p className="mt-0.5 truncate text-xs text-slate-400" title={eventDetail(event) ?? undefined}>
                    {eventDetail(event)}
                  </p>
                ) : null}
                <div className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 font-mono text-[10px] text-slate-600">
                  <span>{formatUtc(event.blockTimestamp)}</span>
                  <span title={event.txHash}>{shortHash(event.txHash)}</span>
                  {event.name === "BidPlaced" ? (
                    <Gavel className="h-3 w-3 text-slate-600" aria-label="bid" />
                  ) : event.name === "CallbackRequested" ? (
                    <Zap className="h-3 w-3 text-slate-600" aria-label="reactive callback" />
                  ) : null}
                </div>
              </div>
            </li>
          )
        })}
      </ol>
    </section>
  )
}
