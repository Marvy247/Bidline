import { Gavel, Lock, Timer } from "lucide-react"

import { formatUsdc, formatUtc, minNextBid, shortAddress } from "@/lib/format"
import type { Run } from "@/lib/run"

import { StatusPill } from "./status-pill"

function stateLabel(state: string): string {
  if (state === "CONFIRMED" || state === "SETTLED") return "Settled"
  if (state === "FALLBACK" || state === "LIQUIDATED") return "Failed"
  if (state === "SLASHED") return "Slashed"
  if (state === "OPEN") return "Open"
  return "Pending"
}

export function AuctionPanel({
  run,
  state,
}: {
  run: Run
  state: "PENDING" | "OPEN" | "SETTLED" | "FALLBACK" | "LIQUIDATED" | "SLASHED"
}) {
  const { auction, position } = run
  const highest = auction.bids.reduce((max, bid) => Math.max(max, Number(bid.amount)), 0)
  const highestBid = highest === 0 ? null : String(highest)
  const nextBid = minNextBid(highestBid, position.reserve)
  const uniqueBidders = new Set(auction.bids.map((bid) => bid.bidder)).size
  const closed = state !== "OPEN" && state !== "PENDING"

  return (
    <section
      className="flex h-full flex-col rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5"
      aria-labelledby="auction-title"
    >
      <div className="mb-4 flex items-center justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">On Unichain</p>
          <h2 id="auction-title" className="mt-1 text-lg font-semibold text-white">
            English auction
          </h2>
        </div>
        <StatusPill label={closed ? stateLabel(state) : "OPEN"} pulse={!closed} />
      </div>

      <dl className="space-y-2 text-sm">
        <div className="flex items-baseline justify-between">
          <dt className="text-slate-400">Reserve</dt>
          <dd className="font-mono tabular-nums text-slate-100">${formatUsdc(position.reserve)}</dd>
        </div>
        <div className="flex items-baseline justify-between">
          <dt className="text-slate-400">Highest bid</dt>
          <dd className="font-mono tabular-nums text-slate-100">
            {highestBid ? `$${formatUsdc(highestBid)}` : "No bids yet"}
          </dd>
        </div>
        <div className="flex items-baseline justify-between">
          <dt className="text-slate-400">Next minimum</dt>
          <dd className="font-mono tabular-nums text-slate-400">${formatUsdc(nextBid)}</dd>
        </div>
        <div className="flex items-baseline justify-between">
          <dt className="text-slate-400">Bidders</dt>
          <dd className="font-mono tabular-nums text-slate-100">{uniqueBidders}</dd>
        </div>
        <div className="flex items-baseline justify-between">
          <dt className="text-slate-400">Window</dt>
          <dd className="font-mono tabular-nums text-slate-100">{auction.durationSeconds}s</dd>
        </div>
      </dl>

      <div className="mt-4 rounded-xl border border-white/[0.06] bg-white/[0.02] p-3">
        <div className="flex items-center justify-between text-[11px] text-slate-500">
          <span className="inline-flex items-center gap-1.5">
            <Timer className="h-3 w-3" aria-hidden="true" />
            {closed ? "Auction window closed" : "Auction window"}
          </span>
          <span className="font-mono">{formatUtc(auction.deadline)}</span>
        </div>
        <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-white/[0.06]">
          <div
            className={`h-full rounded-full transition-all duration-500 ${
              closed ? "w-full bg-slate-600" : "w-2/3 bg-amber-400"
            }`}
          />
        </div>
      </div>

      <div className="mt-4">
        <p className="mb-2 text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Bid history</p>
        {auction.bids.length === 0 ? (
          <p className="rounded-lg border border-dashed border-white/[0.08] p-3 text-xs text-slate-500">
            No bids in this run.
          </p>
        ) : (
          <ul className="space-y-1.5">
            {auction.bids.map((bid) => (
              <li
                key={bid.txHash}
                className="flex items-center justify-between gap-2 rounded-lg border border-white/[0.06] bg-white/[0.02] px-2.5 py-2"
              >
                <span className="flex items-center gap-2 font-mono text-[11px] text-slate-400">
                  <Gavel className="h-3 w-3 text-slate-600" aria-hidden="true" />
                  {shortAddress(bid.bidder)}
                </span>
                <span className="font-mono text-xs tabular-nums text-slate-200">
                  ${formatUsdc(bid.amount)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="mt-auto pt-4">
        <button
          type="button"
          disabled
          title="Live bidding requires a deployed auction. Judge replay uses the recorded fixture."
          className="inline-flex w-full items-center justify-center gap-2 rounded-xl border border-white/[0.08] bg-white/[0.03] px-3 py-2.5 text-xs font-semibold text-slate-500"
        >
          <Lock className="h-3.5 w-3.5" aria-hidden="true" />
          Place bid · replay mode
        </button>
        <p className="mt-2 text-center text-[10px] leading-relaxed text-slate-600">
          Bids are escrowed in USDC on Unichain. Live bidding unlocks after testnet deployment.
        </p>
      </div>
    </section>
  )
}
