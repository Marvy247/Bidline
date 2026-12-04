"use client"

import { useState } from "react"

import { formatUsdc } from "@/lib/format"
import type { Run } from "@/lib/run"

import { SurplusCounter } from "./surplus-counter"

const SEGMENTS = [
  { key: "debt", label: "Debt repaid", color: "bg-slate-500" },
  { key: "penalty", label: "Protocol penalty", color: "bg-amber-500" },
  { key: "solverFee", label: "Solver fee", color: "bg-sky-500" },
  { key: "borrowerSurplus", label: "Borrower surplus", color: "bg-emerald-500" },
  { key: "winnerProfit", label: "Winner profit", color: "bg-violet-500" },
] as const

export function ValueSplitBar({ run }: { run: Run }) {
  const [mode, setMode] = useState<"bidline" | "local">("bidline")
  const { valueSplit, position } = run

  const localProfit = String(
    Number(valueSplit.collateralValue) - Number(valueSplit.debt) - Number(valueSplit.penalty),
  )

  const values =
    mode === "bidline"
      ? {
          debt: valueSplit.debt,
          penalty: valueSplit.penalty,
          solverFee: valueSplit.solverFee,
          borrowerSurplus: valueSplit.borrowerSurplus,
          winnerProfit: valueSplit.winnerProfit,
        }
      : {
          debt: valueSplit.debt,
          penalty: valueSplit.penalty,
          solverFee: "0",
          borrowerSurplus: "0",
          winnerProfit: localProfit,
        }

  const total = Number(valueSplit.collateralValue)

  return (
    <section
      className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5"
      aria-labelledby="value-split-title"
    >
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Value split</p>
          <h2 id="value-split-title" className="mt-1 text-lg font-semibold text-white">
            Where the collateral value goes
          </h2>
          <p className="mt-1 text-xs text-slate-500">
            {formatUsdc(position.collateralValue)} USDC of collateral · every unit reconciles.
          </p>
        </div>

        <div className="flex rounded-lg border border-white/[0.08] bg-white/[0.02] p-0.5" role="group" aria-label="Split mode">
          {(["bidline", "local"] as const).map((option) => (
            <button
              key={option}
              type="button"
              onClick={() => setMode(option)}
              aria-pressed={mode === option}
              className={`rounded-md px-3 py-1.5 text-[11px] font-semibold transition-colors ${
                mode === option ? "bg-white/[0.10] text-white" : "text-slate-500 hover:text-slate-300"
              }`}
            >
              {option === "bidline" ? "Bidline" : "Local liquidation"}
            </button>
          ))}
        </div>
      </div>

      <div className="mt-5 flex h-4 overflow-hidden rounded-full border border-white/[0.06]">
        {SEGMENTS.map((segment) => {
          const width = (Number(values[segment.key]) / total) * 100
          if (width <= 0) return null
          return (
            <div
              key={segment.key}
              className={`${segment.color} h-full border-r border-black/20 last:border-r-0`}
              style={{ width: `${width}%` }}
              title={`${segment.label}: ${formatUsdc(values[segment.key])} USDC`}
            />
          )
        })}
      </div>

      <div className="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-5">
        {SEGMENTS.map((segment) => (
          <div key={segment.key} className={segment.key === "borrowerSurplus" ? "col-span-2 sm:col-span-1" : ""}>
            <div className="flex items-center gap-1.5">
              <span className={`h-2 w-2 rounded-sm ${segment.color}`} aria-hidden="true" />
              <span className="text-[10px] uppercase tracking-wider text-slate-500">{segment.label}</span>
            </div>
            <p
              className={`mt-1 font-mono text-sm tabular-nums ${
                segment.key === "borrowerSurplus" && Number(values[segment.key]) > 0
                  ? "font-semibold text-emerald-300"
                  : "text-slate-200"
              }`}
            >
              ${formatUsdc(values[segment.key])}
            </p>
          </div>
        ))}
      </div>

      <div className="mt-5 flex flex-col gap-4 rounded-xl border border-emerald-500/20 bg-emerald-500/[0.06] p-4 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-emerald-300/70">
            Borrower surplus
          </p>
          <div className="mt-1">
            <SurplusCounter value={mode === "bidline" ? values.borrowerSurplus : "0"} />
          </div>
          <p className="mt-1 text-xs text-emerald-200/60">
            {mode === "bidline"
              ? "Paid to the borrower on Unichain after settlement is confirmed on Base."
              : "The baseline: a local bot repays debt plus penalty and keeps the entire $390 upside."}
          </p>
        </div>
        <div className="text-left sm:text-right">
          <p className="text-[10px] uppercase tracking-wider text-slate-500">Winning bidder · local bot</p>
          <p className="mt-1 font-mono text-lg tabular-nums text-slate-200">
            ${formatUsdc(values.winnerProfit)}
          </p>
          <p className="text-[10px] uppercase tracking-wider text-slate-500">
            {mode === "bidline" ? "Bidline winner profit" : "Local liquidation profit"}
          </p>
        </div>
      </div>
    </section>
  )
}
