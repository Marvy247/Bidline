import summary from "@/data/latency-summary.json"

import { formatSeconds } from "@/lib/format"
import type { RunLatencies } from "@/lib/run"

const ROWS = [
  { key: "open", label: "Auction open", hint: "Base event → auction open on Unichain" },
  { key: "settle", label: "Close → settled", hint: "AuctionSettled → PositionSettled on Base" },
  { key: "confirm", label: "Confirmation", hint: "PositionSettled → SettlementConfirmed" },
  { key: "coordination", label: "Coordination total", hint: "Excluding the bidding window" },
] as const

function value(latencies: RunLatencies, key: (typeof ROWS)[number]["key"]): number | null {
  switch (key) {
    case "open":
      return latencies.openMs
    case "settle":
      return latencies.settleMs
    case "confirm":
      return latencies.confirmMs
    case "coordination":
      return latencies.coordinationMs
  }
}

function clientValue(latencies: RunLatencies, key: (typeof ROWS)[number]["key"]): number | null {
  switch (key) {
    case "open":
      return latencies.clientOpenMs
    case "settle":
      return latencies.clientSettleMs
    case "confirm":
      return latencies.clientConfirmMs
    case "coordination":
      return latencies.clientCoordinationMs
  }
}

export function LatencyTable({ latencies, runId }: { latencies: RunLatencies; runId: string }) {
  return (
    <section className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5" aria-labelledby="latency-title">
      <div className="mb-4">
        <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Latency</p>
        <h2 id="latency-title" className="mt-1 text-lg font-semibold text-white">
          Run {runId} · measured hops
        </h2>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full min-w-[420px] text-left text-sm">
          <thead>
            <tr className="border-b border-white/[0.06] text-[10px] uppercase tracking-wider text-slate-500">
              <th scope="col" className="py-2 pr-3 font-medium">Segment</th>
              <th scope="col" className="py-2 px-3 text-right font-medium">On-chain</th>
              <th scope="col" className="py-2 pl-3 text-right font-medium">Client-observed</th>
            </tr>
          </thead>
          <tbody>
            {ROWS.map((row) => (
              <tr key={row.key} className="border-b border-white/[0.04] last:border-0">
                <th scope="row" className="py-2.5 pr-3 font-normal">
                  <span className="text-slate-200">{row.label}</span>
                  <span className="mt-0.5 block text-[10px] text-slate-600">{row.hint}</span>
                </th>
                <td className="py-2.5 px-3 text-right font-mono tabular-nums text-slate-100">
                  {formatSeconds(value(latencies, row.key))}
                </td>
                <td className="py-2.5 pl-3 text-right font-mono tabular-nums text-slate-400">
                  {formatSeconds(clientValue(latencies, row.key))}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <p className="mt-3 text-[10px] leading-relaxed text-slate-600">
        On-chain = block timestamps, 1s granularity. Client = first observation by the run script, bounded by its 2s
        poll. The bidding window ({formatSeconds(latencies.auctionDurationMs)}) is policy, not latency, and is excluded
        from coordination. Percentiles over {summary.n} confirmed runs are in{" "}
        <span className="font-mono">docs/RESULTS.md</span>; with n = {summary.n} the p95 is the maximum observed
        value.
      </p>
    </section>
  )
}
