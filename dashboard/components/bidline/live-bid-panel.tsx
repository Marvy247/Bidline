"use client"

import { ExternalLink, Gavel, RefreshCw, Wallet } from "lucide-react"
import { useCallback, useEffect, useMemo, useState } from "react"

import { formatUsdc, minNextBid, shortAddress } from "@/lib/format"
import {
  AUCTION_STATE,
  UNI_AUCTION,
  UNI_USDC,
  UNICHAIN_EXPLORER,
  connectInjected,
  encodeApprove,
  encodeBid,
  ensureUnichain,
  getInjectedProvider,
  readAllowance,
  readAuction,
  readAuctionId,
  readUsdcBalance,
  waitForReceipt,
  type AuctionView,
} from "@/lib/onchain"

function toUnits(value: string): bigint | null {
  const trimmed = value.trim()
  if (!/^\d+(\.\d{0,6})?$/.test(trimmed)) return null
  const [whole, fraction = ""] = trimmed.split(".")
  return BigInt(whole) * 1_000_000n + BigInt((fraction + "000000").slice(0, 6))
}

function fromUnits(value: bigint): string {
  const padded = value.toString().padStart(7, "0")
  return `${padded.slice(0, -6)}.${padded.slice(-6)}`
}

export function LiveBidPanel() {
  const [positionId, setPositionId] = useState("")
  const [auctionId, setAuctionId] = useState<bigint | null>(null)
  const [auction, setAuction] = useState<AuctionView | null>(null)
  const [account, setAccount] = useState<string | null>(null)
  const [balance, setBalance] = useState<bigint | null>(null)
  const [allowance, setAllowance] = useState<bigint | null>(null)
  const [amount, setAmount] = useState("")
  const [message, setMessage] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [txHash, setTxHash] = useState<string | null>(null)

  const minimumBid = useMemo(() => {
    if (!auction) return null
    return BigInt(minNextBid(auction.highestBid === 0n ? null : auction.highestBid.toString(), auction.reservePrice.toString()))
  }, [auction])

  const refreshAuction = useCallback(async (id: bigint) => {
    try {
      const view = await readAuction(id)
      setAuction(view)
      return view
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Could not read the auction")
      return null
    }
  }, [])

  const refreshWallet = useCallback(async (owner: string) => {
    const [usdc, allowed] = await Promise.all([
      readUsdcBalance(owner),
      readAllowance(owner, UNI_AUCTION),
    ])
    setBalance(usdc)
    setAllowance(allowed)
  }, [])

  useEffect(() => {
    if (auctionId === null) return
    const timer = setInterval(() => void refreshAuction(auctionId), 10000)
    return () => clearInterval(timer)
  }, [auctionId, refreshAuction])

  async function loadAuction() {
    setError(null)
    setMessage(null)
    setTxHash(null)
    if (!/^\d+$/.test(positionId.trim())) {
      setError("Enter the numeric position id that the market flagged.")
      return
    }
    try {
      const id = await readAuctionId(positionId.trim())
      if (id === 0n) {
        setError("That position has no auction yet — flag it with checkHealth first.")
        return
      }
      setAuctionId(id)
      const view = await refreshAuction(id)
      if (view) {
        const next = view.highestBid === 0n ? view.reservePrice : BigInt(minNextBid(view.highestBid.toString(), view.reservePrice.toString()))
        setAmount(fromUnits(next))
      }
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Could not resolve the auction")
    }
  }

  async function connect() {
    setError(null)
    const provider = getInjectedProvider()
    if (!provider) {
      setError("No injected wallet found. Install a browser wallet to bid; replay works without one.")
      return
    }
    try {
      const owner = await connectInjected(provider)
      await ensureUnichain(provider)
      setAccount(owner)
      await refreshWallet(owner)
      setMessage("Wallet connected on Unichain Sepolia.")
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Wallet connection failed")
    }
  }

  async function placeBid() {
    if (!auctionId || !account) return
    const units = toUnits(amount)
    if (units === null || units === 0n) {
      setError("Enter a USDC amount with up to 6 decimals.")
      return
    }
    if (minimumBid !== null && units < minimumBid) {
      setError(`Minimum accepted bid is ${fromUnits(minimumBid)} USDC.`)
      return
    }
    const provider = getInjectedProvider()
    if (!provider) {
      setError("Wallet disconnected.")
      return
    }

    setBusy(true)
    setError(null)
    setTxHash(null)
    try {
      await ensureUnichain(provider)
      if (allowance === null || allowance < units) {
        setMessage("Approving USDC…")
        const approval = (await provider.request({
          method: "eth_sendTransaction",
          params: [{ from: account, to: UNI_USDC, data: encodeApprove(UNI_AUCTION, units) }],
        })) as string
        const receipt = await waitForReceipt(approval)
        if (!receipt || receipt.status !== "0x1") throw new Error("USDC approval did not confirm")
      }

      setMessage("Sending bid…")
      const hash = (await provider.request({
        method: "eth_sendTransaction",
        params: [{ from: account, to: UNI_AUCTION, data: encodeBid(auctionId, units, account) }],
      })) as string
      setTxHash(hash)
      const receipt = await waitForReceipt(hash)
      if (!receipt) {
        setMessage("Bid submitted; waiting for the explorer to index it.")
      } else if (receipt.status !== "0x1") {
        throw new Error("The bid transaction reverted")
      } else {
        setMessage("Bid accepted on Unichain.")
      }
      await refreshWallet(account)
      await refreshAuction(auctionId)
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Bid failed")
    } finally {
      setBusy(false)
    }
  }

  const stateLabel = auction ? AUCTION_STATE[auction.state] ?? "Unknown" : "—"
  const open = auction?.state === 1
  const deadlinePassed = auction ? auction.deadline <= Math.floor(Date.now() / 1000) : false

  return (
    <section
      className="rounded-2xl border border-white/[0.08] bg-[#111827]/80 p-5"
      aria-labelledby="live-bid-title"
    >
      <div className="mb-4 flex flex-wrap items-start justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold uppercase tracking-[0.18em] text-slate-500">Live testnet</p>
          <h2 id="live-bid-title" className="mt-1 text-lg font-semibold text-white">
            Place a real bid
          </h2>
          <p className="mt-1 max-w-2xl text-[11px] leading-relaxed text-slate-500">
            Reads go straight to the public RPCs, so the auction state renders without a wallet. Sending a bid needs an
            injected wallet on Unichain Sepolia and test USDC.
          </p>
        </div>
        <button
          type="button"
          onClick={connect}
          className="inline-flex items-center gap-1.5 rounded-lg border border-white/[0.08] bg-white/[0.03] px-3 py-1.5 text-[11px] font-medium text-slate-200 transition-colors hover:bg-white/[0.06]"
        >
          <Wallet className="h-3 w-3" aria-hidden="true" />
          {account ? shortAddress(account) : "Connect wallet"}
        </button>
      </div>

      <div className="flex flex-wrap items-end gap-2">
        <label className="flex-1 min-w-[160px]">
          <span className="mb-1 block text-[10px] uppercase tracking-wider text-slate-500">Position id</span>
          <input
            value={positionId}
            onChange={(event) => setPositionId(event.target.value)}
            placeholder="e.g. 21"
            inputMode="numeric"
            className="w-full rounded-lg border border-white/[0.08] bg-[#080C18] px-3 py-2 font-mono text-sm text-slate-100 outline-none focus:border-sky-500/40"
          />
        </label>
        <button
          type="button"
          onClick={loadAuction}
          className="inline-flex items-center gap-1.5 rounded-lg bg-sky-500/15 px-3 py-2 text-[11px] font-semibold text-sky-200 transition-colors hover:bg-sky-500/25"
        >
          <RefreshCw className="h-3 w-3" aria-hidden="true" />
          Load auction
        </button>
        {auction ? (
          <button
            type="button"
            onClick={() => auctionId && void refreshAuction(auctionId)}
            className="inline-flex items-center gap-1.5 rounded-lg border border-white/[0.08] px-3 py-2 text-[11px] text-slate-300 transition-colors hover:bg-white/[0.04]"
          >
            Refresh
          </button>
        ) : null}
      </div>

      {auction ? (
        <div className="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-4">
          <div className="rounded-lg border border-white/[0.06] px-3 py-2">
            <p className="text-[10px] uppercase tracking-wider text-slate-500">State</p>
            <p className="mt-0.5 text-sm font-semibold text-slate-100">{stateLabel}</p>
          </div>
          <div className="rounded-lg border border-white/[0.06] px-3 py-2">
            <p className="text-[10px] uppercase tracking-wider text-slate-500">Reserve</p>
            <p className="mt-0.5 font-mono text-sm text-slate-100">{formatUsdc(auction.reservePrice.toString())}</p>
          </div>
          <div className="rounded-lg border border-white/[0.06] px-3 py-2">
            <p className="text-[10px] uppercase tracking-wider text-slate-500">Highest bid</p>
            <p className="mt-0.5 font-mono text-sm text-slate-100">
              {auction.highestBid === 0n ? "—" : formatUsdc(auction.highestBid.toString())}
            </p>
          </div>
          <div className="rounded-lg border border-white/[0.06] px-3 py-2">
            <p className="text-[10px] uppercase tracking-wider text-slate-500">Deadline</p>
            <p className="mt-0.5 font-mono text-sm text-slate-100">
              {auction.deadline ? new Date(auction.deadline * 1000).toISOString().slice(11, 19) + " UTC" : "—"}
            </p>
          </div>
        </div>
      ) : null}

      <div className="mt-4 flex flex-wrap items-end gap-2">
        <label className="flex-1 min-w-[160px]">
          <span className="mb-1 block text-[10px] uppercase tracking-wider text-slate-500">Bid (USDC)</span>
          <input
            value={amount}
            onChange={(event) => setAmount(event.target.value)}
            placeholder="0.00"
            inputMode="decimal"
            className="w-full rounded-lg border border-white/[0.08] bg-[#080C18] px-3 py-2 font-mono text-sm text-slate-100 outline-none focus:border-sky-500/40"
          />
        </label>
        {minimumBid !== null ? (
          <button
            type="button"
            onClick={() => setAmount(fromUnits(minimumBid))}
            className="rounded-lg border border-white/[0.08] px-3 py-2 text-[11px] text-slate-300 transition-colors hover:bg-white/[0.04]"
          >
            Min {fromUnits(minimumBid)}
          </button>
        ) : null}
        <button
          type="button"
          disabled={!account || !auctionId || busy || !open || deadlinePassed}
          onClick={placeBid}
          className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-500/15 px-3 py-2 text-[11px] font-semibold text-emerald-200 transition-colors hover:bg-emerald-500/25 disabled:cursor-not-allowed disabled:opacity-40"
        >
          <Gavel className="h-3 w-3" aria-hidden="true" />
          {busy ? "Working…" : "Place bid"}
        </button>
      </div>

      {auction && !open ? (
        <p className="mt-3 text-[11px] text-amber-200/80">
          This auction is {stateLabel.toLowerCase()}; bids are only accepted while it is open.
        </p>
      ) : null}
      {open && deadlinePassed ? (
        <p className="mt-3 text-[11px] text-amber-200/80">The deadline has passed; close the auction to settle it.</p>
      ) : null}

      {account && balance !== null ? (
        <p className="mt-3 text-[11px] text-slate-500">
          Wallet {shortAddress(account)} · {formatUsdc(balance.toString())} USDC · allowance{" "}
          {allowance === null ? "—" : formatUsdc(allowance.toString())}
        </p>
      ) : null}

      {message ? <p className="mt-2 text-[11px] text-sky-200/80">{message}</p> : null}
      {error ? <p className="mt-2 text-[11px] text-rose-300/90">{error}</p> : null}
      {txHash ? (
        <a
          href={`${UNICHAIN_EXPLORER}/tx/${txHash}`}
          target="_blank"
          rel="noreferrer"
          className="mt-2 inline-flex items-center gap-1 text-[11px] text-sky-300 hover:text-sky-200"
        >
          View bid transaction <ExternalLink className="h-3 w-3" aria-hidden="true" />
        </a>
      ) : null}
    </section>
  )
}
