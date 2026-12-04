"use client"

import { Check, Copy, Download } from "lucide-react"
import { useState } from "react"

import { formatUtc, shortHash } from "@/lib/format"
import { CHAIN_META, type ChainKey, type Run } from "@/lib/run"

const CHAIN_ORDER: ChainKey[] = ["base", "lasna", "unichain"]

export function TxProofList({ run }: { run: Run }) {
  const [copied, setCopied] = useState<string | null>(null)

  async function copy(value: string) {
    try {
      await navigator.clipboard.writeText(value)
      setCopied(value)
      setTimeout(() => setCopied(null), 1500)
    } catch {
      setCopied(null)
    }
  }

  function download() {
    const blob = new Blob([JSON.stringify(run, null, 2)], { type: "application/json" })
    const url = URL.createObjectURL(blob)
    const link = document.createElement("a")
    link.href = url
    link.download = `bidline-run-${run.runId}.json`
    link.click()
    URL.revokeObjectURL(url)
  }

  return (
    <section className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5" aria-labelledby="proof-title">
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Evidence</p>
          <h2 id="proof-title" className="mt-1 text-lg font-semibold text-white">
            Transaction proofs
          </h2>
        </div>
        <button
          type="button"
          onClick={download}
          className="inline-flex items-center gap-1.5 rounded-lg border border-white/[0.08] bg-white/[0.03] px-2.5 py-1.5 text-[11px] font-medium text-slate-300 transition-colors hover:bg-white/[0.06]"
        >
          <Download className="h-3 w-3" aria-hidden="true" />
          Download run JSON
        </button>
      </div>

      {run.events.every((event) => !event.explorerUrl) ? (
        <p className="mb-3 rounded-lg border border-amber-500/20 bg-amber-500/[0.06] px-3 py-2 text-[11px] text-amber-200/80">
          Reference fixture: tx hashes are placeholders. Explorer links appear once the live testnet deployment is
          published in <span className="font-mono">deployments.json</span>.
        </p>
      ) : null}

      <div className="space-y-4">
        {CHAIN_ORDER.map((chain) => {
          const events = run.events.filter((event) => event.chain === chain)
          if (events.length === 0) return null
          const meta = CHAIN_META[chain]

          return (
            <div key={chain}>
              <h3 className={`mb-1.5 flex items-center gap-1.5 text-[10px] font-semibold uppercase tracking-wider ${meta.color}`}>
                <span className={`h-1.5 w-1.5 rounded-full ${meta.dot}`} aria-hidden="true" />
                {meta.label}
              </h3>
              <ul className="space-y-1">
                {events.map((event) => (
                  <li
                    key={event.id}
                    className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg border border-white/[0.04] bg-white/[0.02] px-2.5 py-2 text-[11px]"
                  >
                    <span className="min-w-[130px] font-medium text-slate-300">{event.name}</span>
                    <span className="font-mono text-slate-500" title={event.txHash}>
                      {shortHash(event.txHash)}
                    </span>
                    <span className="font-mono text-slate-600">#{event.blockNumber}</span>
                    <span className="font-mono text-slate-600">{formatUtc(event.blockTimestamp)}</span>
                    <span className="ml-auto flex items-center gap-1.5">
                      <button
                        type="button"
                        onClick={() => copy(event.txHash)}
                        aria-label={`Copy ${event.name} transaction hash`}
                        className="rounded p-1 text-slate-500 transition-colors hover:bg-white/[0.06] hover:text-slate-300"
                      >
                        {copied === event.txHash ? (
                          <Check className="h-3 w-3 text-emerald-400" aria-hidden="true" />
                        ) : (
                          <Copy className="h-3 w-3" aria-hidden="true" />
                        )}
                      </button>
                      {event.explorerUrl ? (
                        <a
                          href={event.explorerUrl}
                          target="_blank"
                          rel="noreferrer"
                          className="rounded px-1.5 py-0.5 text-[10px] font-medium text-sky-400 hover:bg-sky-500/10"
                        >
                          explorer ↗
                        </a>
                      ) : (
                        <span className="px-1.5 py-0.5 text-[10px] text-slate-600">fixture</span>
                      )}
                    </span>
                  </li>
                ))}
              </ul>
            </div>
          )
        })}
      </div>
    </section>
  )
}
