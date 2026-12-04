"use client"

import { ChevronLeft, ChevronRight, Pause, Play, RotateCcw } from "lucide-react"
import { useEffect, useMemo, useState } from "react"

import { fallbackRun, latestRun, slashRun } from "@/lib/runs"
import type { Run } from "@/lib/run"

import { AuctionPanel } from "./auction-panel"
import { ChainTimeline } from "./chain-timeline"
import { LatencyTable } from "./latency-table"
import { LiveBidPanel } from "./live-bid-panel"
import { PercentileTable } from "./percentile-table"
import { PositionCard } from "./position-card"
import { StatusPill } from "./status-pill"
import { TxProofList } from "./tx-proof-list"
import { ValueSplitBar } from "./value-split-bar"

type PositionState = "PENDING" | "OPEN" | "SETTLED" | "FALLBACK" | "LIQUIDATED" | "SLASHED"

function deriveState(run: Run, revealed: number): PositionState {
  if (revealed === 0) return "PENDING"
  const last = run.events[Math.min(revealed, run.events.length) - 1]?.name

  if (run.status === "slashed" && (last === "SolverSlashed" || last === "AuctionFailed")) return "SLASHED"
  if (last === "AuctionFailed" || last === "FallbackEnabled") return "FALLBACK"
  if (last === "Liquidated") return "LIQUIDATED"
  if (last === "AuctionSettled" || last === "PositionSettled") return "SETTLED"
  if (last === "SettlementConfirmed") return "SETTLED"
  if (last === "AuctionOpened" || last === "BidPlaced") return "OPEN"
  return "PENDING"
}

export function JudgeDashboard() {
  const [runId, setRunId] = useState<"001" | "002" | "003">("001")
  const run = useMemo(
    () => (runId === "002" ? fallbackRun : runId === "003" ? slashRun : latestRun),
    [runId],
  )
  const [revealed, setRevealed] = useState(0)
  const [playing, setPlaying] = useState(true)
  const [speed, setSpeed] = useState(1)

  useEffect(() => {
    setRevealed(0)
    setPlaying(true)
  }, [runId])

  useEffect(() => {
    if (!playing) return
    if (revealed >= run.events.length) {
      setPlaying(false)
      return
    }

    const previous = revealed === 0 ? null : run.events[revealed - 1].blockTimestamp
    const next = run.events[revealed].blockTimestamp
    const raw = previous ? Math.abs(next - previous) * 1000 : 1000
    const delay = Math.min(2500, Math.max(800, raw)) / speed

    const timer = setTimeout(() => setRevealed((value) => value + 1), delay)
    return () => clearTimeout(timer)
  }, [playing, revealed, run, speed])

  const complete = revealed >= run.events.length
  const state = deriveState(run, revealed)
  const surplus = complete && run.status === "confirmed" ? (run.valueSplit.borrowerSurplus ?? "0") : "0"
  const localProfit = String(
    Number(run.valueSplit.collateralValue) -
      Number(run.valueSplit.debt) -
      Number(run.valueSplit.penalty),
  )

  function restart() {
    setRevealed(0)
    setPlaying(true)
  }

  function togglePlay() {
    if (complete) restart()
    else setPlaying((value) => !value)
  }

  return (
    <div className="min-h-screen bg-[#080C18] text-slate-100">
      <div
        className="pointer-events-none fixed inset-0"
        style={{
          background:
            "radial-gradient(ellipse 70% 45% at 15% 0%, rgba(0,82,255,0.10) 0%, transparent 60%), radial-gradient(ellipse 55% 40% at 85% 0%, rgba(139,92,246,0.10) 0%, transparent 60%)",
        }}
        aria-hidden="true"
      />

      <div className="relative mx-auto max-w-[1400px] px-4 py-6 sm:px-6 lg:px-8">
        <header className="flex flex-wrap items-center justify-between gap-4 border-b border-white/[0.06] pb-5">
          <div className="flex items-center gap-3">
            <div className="flex h-10 w-10 items-center justify-center rounded-xl border border-sky-500/30 bg-sky-500/10">
              <span className="font-mono text-lg font-bold text-sky-400">B</span>
            </div>
            <div>
              <div className="flex items-center gap-2">
                <h1 className="text-xl font-bold tracking-tight text-white">Bidline</h1>
                <StatusPill label="REPLAY" />
              </div>
              <p className="text-xs text-slate-500">Liquidations become global auctions. Borrowers keep the upside.</p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2 text-[11px]">
            <span className="inline-flex items-center gap-1.5 rounded-full border border-white/[0.08] px-2.5 py-1 text-slate-400">
              <span className="h-1.5 w-1.5 rounded-full bg-[#0052FF]" aria-hidden="true" /> Base Sepolia
            </span>
            <span className="inline-flex items-center gap-1.5 rounded-full border border-white/[0.08] px-2.5 py-1 text-slate-400">
              <span className="h-1.5 w-1.5 rounded-full bg-[#8B5CF6]" aria-hidden="true" /> Reactive Lasna
            </span>
            <span className="inline-flex items-center gap-1.5 rounded-full border border-white/[0.08] px-2.5 py-1 text-slate-400">
              <span className="h-1.5 w-1.5 rounded-full bg-[#FF4DA6]" aria-hidden="true" /> Unichain Sepolia
            </span>
          </div>
        </header>

        <div className="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-sky-500/20 bg-sky-500/[0.06] px-4 py-2.5">
          <p className="text-xs text-sky-200/80">
            <span className="font-semibold text-sky-200">
              {run.mode === "live" ? "Live testnet run" : "Recorded reference run"}
            </span>{" "}
            · no wallet, no RPC · {
              run.scenario === "fallback"
                ? "fallback scenario"
                : run.scenario === "slash"
                  ? "settlement-timeout slash scenario"
                  : "success scenario"
            }{" "}
            ·{" "}
            {run.mode === "live"
              ? "every hop is a real transaction on Base Sepolia, Lasna, and Unichain Sepolia."
              : "every hop is a fixture event asserted by the Foundry suite."}
          </p>
          <div className="flex items-center gap-1" role="group" aria-label="Scenario">
            {(["001", "002", "003"] as const).map((id) => (
              <button
                key={id}
                type="button"
                onClick={() => setRunId(id)}
                aria-pressed={runId === id}
                className={`rounded-md px-2.5 py-1 text-[11px] font-semibold transition-colors ${
                  runId === id
                    ? "bg-sky-500/20 text-sky-200"
                    : "text-slate-500 hover:bg-white/[0.04] hover:text-slate-300"
                }`}
              >
                {id === "001" ? "Success run" : id === "002" ? "Fallback run" : "Slash run"}
              </button>
            ))}
          </div>
        </div>

        <div className="mt-4 flex flex-wrap items-center gap-2 rounded-xl border border-white/[0.06] bg-[#111827]/60 px-3 py-2">
          <button
            type="button"
            onClick={togglePlay}
            className="inline-flex items-center gap-1.5 rounded-lg bg-sky-500/15 px-2.5 py-1.5 text-[11px] font-semibold text-sky-200 transition-colors hover:bg-sky-500/25"
          >
            {playing ? <Pause className="h-3 w-3" aria-hidden="true" /> : <Play className="h-3 w-3" aria-hidden="true" />}
            {playing ? "Pause" : complete ? "Replay" : "Play"}
          </button>
          <button
            type="button"
            onClick={restart}
            className="inline-flex items-center gap-1.5 rounded-lg border border-white/[0.08] px-2.5 py-1.5 text-[11px] font-medium text-slate-300 transition-colors hover:bg-white/[0.04]"
          >
            <RotateCcw className="h-3 w-3" aria-hidden="true" />
            Restart
          </button>
          <div className="flex items-center gap-1">
            <button
              type="button"
              onClick={() => setRevealed((value) => Math.max(0, value - 1))}
              aria-label="Previous hop"
              className="rounded-lg border border-white/[0.08] p-1.5 text-slate-400 hover:bg-white/[0.04]"
            >
              <ChevronLeft className="h-3 w-3" aria-hidden="true" />
            </button>
            <button
              type="button"
              onClick={() => setRevealed((value) => Math.min(run.events.length, value + 1))}
              aria-label="Next hop"
              className="rounded-lg border border-white/[0.08] p-1.5 text-slate-400 hover:bg-white/[0.04]"
            >
              <ChevronRight className="h-3 w-3" aria-hidden="true" />
            </button>
          </div>
          <div className="ml-auto flex items-center gap-1" role="group" aria-label="Playback speed">
            {[0.5, 1, 2].map((option) => (
              <button
                key={option}
                type="button"
                onClick={() => setSpeed(option)}
                aria-pressed={speed === option}
                className={`rounded-md px-2 py-1 font-mono text-[10px] transition-colors ${
                  speed === option ? "bg-white/[0.10] text-white" : "text-slate-500 hover:text-slate-300"
                }`}
              >
                {option}×
              </button>
            ))}
          </div>
        </div>

        <main className="mt-4 space-y-4">
          <div className="grid grid-cols-1 gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)_minmax(0,1fr)]">
            <PositionCard run={run} state={state} />
            <ChainTimeline run={run} revealed={revealed} />
            <AuctionPanel run={run} state={state} />
          </div>

          <ValueSplitBar run={run} />

          <LiveBidPanel />

          {run.status === "fallback" && complete ? (
            <div className="rounded-xl border border-orange-500/25 bg-orange-500/[0.07] px-4 py-3">
              <p className="text-sm font-semibold text-orange-200">Auction failed — local liquidation ran instead.</p>
              <p className="mt-1 text-xs leading-relaxed text-orange-200/70">
                The highest bid did not clear the reserve. The market enabled permissionless local liquidation, the
                borrower received <span className="font-mono">$0</span> surplus, and the local liquidator captured{" "}
                <span className="font-mono">${(Number(run.fallback?.localProfit ?? 0) / 1e6).toFixed(2)}</span>. The
                borrower is never worse off than the status quo; the auction is optional upside.
              </p>
            </div>
          ) : null}

          {run.status === "slashed" && complete ? (
            <div className="rounded-xl border border-rose-500/25 bg-rose-500/[0.07] px-4 py-3">
              <p className="text-sm font-semibold text-rose-200">Settlement timed out — the solver bond was slashed.</p>
              <p className="mt-1 text-xs leading-relaxed text-rose-200/70">
                The auction settled on Unichain, but Base settlement could not be paid inside the auction&apos;s
                settlement timeout, so the coordinator slashed the bond: <span className="font-mono">$
                  {(Number(run.slash?.treasuryRemainder ?? 0) / 1e6).toFixed(2)}
                </span>{" "}
                to the treasury, <span className="font-mono">$
                  {(Number(run.slash?.winnerRefund ?? 0) / 1e6).toFixed(2)}
                </span>{" "}
                refunded to the winning bidder, and <span className="font-mono">$
                  {(Number(run.slash?.borrowerCompensation ?? 0) / 1e6).toFixed(2)}
                </span>{" "}
                to the borrower. A local bot then liquidated the position. The winner keeps no collateral when the
                solver fails to settle.
              </p>
            </div>
          ) : null}

          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <div className="space-y-4">
              <LatencyTable latencies={run.latencies} runId={run.runId} />
              <PercentileTable />
            </div>
            <TxProofList run={run} />
          </div>

          <div className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5">
            <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Borrower surplus</p>
            <div className="mt-2 flex flex-wrap items-end justify-between gap-3">
              <div className="flex items-baseline gap-2">
                <span className="font-mono text-4xl sm:text-5xl tabular-nums text-emerald-400">${surplus === "0" ? "0.00" : (Number(surplus) / 1e6).toFixed(2)}</span>
                <span className="text-sm text-slate-500">kept by the borrower</span>
              </div>
              <p className="max-w-xl text-xs leading-relaxed text-slate-500">
                A local bot would have captured{" "}
                <span className="font-mono text-slate-300">${(Number(localProfit) / 1e6).toFixed(2)}</span> of
                upside. The auction competes that value back to the borrower while the protocol penalty and the
                winner&apos;s profit remain unchanged.
              </p>
            </div>
          </div>
        </main>

        <footer className="mt-6 flex flex-wrap items-center justify-between gap-3 border-t border-white/[0.06] pt-4 text-[11px] text-slate-600">
          <p>
            Reference market · bonded solver · testnet MVP. Not audited, not production-ready.{" "}
            {run.mode === "live"
              ? `Recorded from live transactions on ${run.chainIds.base}, ${run.chainIds.unichain} and ${run.chainIds.lasna}.`
              : "Fixture data, not live transactions."}
          </p>
          <p className="font-mono">Bidline · Every Second Counts</p>
        </footer>
      </div>
    </div>
  )
}
