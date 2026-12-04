import summary from "@/data/latency-summary.json"

import { formatSeconds } from "@/lib/format"

interface Percentile {
  p50Ms: number | null
  p95Ms: number | null
}

interface Segment {
  key: string
  label: string
  onchain: Percentile
  client: Percentile
}

const data = summary as { n: number; clientN?: number; method: string; segments: Segment[] }

export function PercentileTable() {
  return (
    <section
      className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5"
      aria-labelledby="percentile-title"
    >
      <div className="mb-4 flex items-start justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Across runs</p>
          <h2 id="percentile-title" className="mt-1 text-lg font-semibold text-white">
            Latency p50 / p95
          </h2>
        </div>
        <span className="rounded-full border border-white/[0.08] px-2.5 py-1 font-mono text-[11px] text-slate-400">
          n = {data.n}
        </span>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full min-w-[420px] text-left text-sm">
          <thead>
            <tr className="border-b border-white/[0.06] text-[10px] uppercase tracking-wider text-slate-500">
              <th scope="col" className="py-2 pr-3 font-medium">Segment</th>
              <th scope="col" className="py-2 px-3 text-right font-medium">On-chain p50</th>
              <th scope="col" className="py-2 px-3 text-right font-medium">On-chain p95</th>
              <th scope="col" className="py-2 pl-3 text-right font-medium">Client p50 / p95</th>
            </tr>
          </thead>
          <tbody>
            {data.segments.map((segment) => (
              <tr key={segment.key} className="border-b border-white/[0.04] last:border-0">
                <th scope="row" className="py-2.5 pr-3 font-normal text-slate-200">
                  {segment.label}
                </th>
                <td className="py-2.5 px-3 text-right font-mono tabular-nums text-slate-100">
                  {formatSeconds(segment.onchain.p50Ms)}
                </td>
                <td className="py-2.5 px-3 text-right font-mono tabular-nums text-slate-100">
                  {formatSeconds(segment.onchain.p95Ms)}
                </td>
                <td className="py-2.5 pl-3 text-right font-mono tabular-nums text-slate-400">
                  {formatSeconds(segment.client.p50Ms)} / {formatSeconds(segment.client.p95Ms)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <p className="mt-3 text-[10px] leading-relaxed text-slate-600">
        {data.method}; with n = {data.n} the p95 is the maximum observed value. Success runs only — the fallback and
        slash scenarios are excluded because their timelines differ.{" "}
        {data.clientN && data.clientN !== data.n
          ? `Client columns use the ${data.clientN} runs that recorded client timings. `
          : ""}
        Source:{" "}
        <span className="font-mono">results/latency.csv</span>.
      </p>
    </section>
  )
}
