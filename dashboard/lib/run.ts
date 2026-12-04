export type ChainKey = "base" | "lasna" | "unichain"

export type RunStatus = "confirmed" | "fallback" | "slashed" | "pending"

export type RunScenario = "success" | "fallback" | "slash"

export interface RunContracts {
  market: string
  oracle: string
  weth: string
  usdcBase: string
  vault: string
  auction: string
  usdcUni: string
  reactive: string
}

export interface RunPosition {
  id: string
  borrower: string
  borrowerRecipient: string
  collateralAmount: string
  debtAmount: string
  priceAtOpen: string
  collateralValue: string
  healthFactor: string
  penalty: string
  reserve: string
}

export interface RunBid {
  bidder: string
  amount: string
  recipient: string
  txHash: string
  blockNumber: number
  blockTimestamp: number
}

export interface RunAuction {
  id: string
  durationSeconds: number
  deadline: number
  winner: string | null
  winningBid: string | null
  solverFee: string | null
  borrowerSurplus: string | null
  winnerProfit: string | null
  bidCount: number
  bids: RunBid[]
}

export interface RunEvent {
  id: string
  chain: ChainKey
  chainId: number
  name: string
  contract: string
  txHash: string
  blockNumber: number
  blockTimestamp: number
  clientObservedAtMs: number
  explorerUrl: string | null
  args: Record<string, string | number | boolean | null>
}

export interface RunLatencies {
  openMs: number | null
  settleMs: number | null
  confirmMs: number | null
  coordinationMs: number | null
  auctionDurationMs: number | null
  clientOpenMs: number | null
  clientSettleMs: number | null
  clientConfirmMs: number | null
  clientCoordinationMs: number | null
}

export interface RunValueSplit {
  collateralValue: string
  debt: string
  penalty: string
  solverFee: string
  borrowerSurplus: string
  winnerProfit: string
}

export interface RunFallback {
  reason: number
  reasonLabel: string
  auctionFailedTx: string | null
  fallbackEnabledTx: string | null
  liquidatedTx: string | null
  liquidator: string | null
  localProfit: string
  borrowerSurplus: string
}

export interface RunSlash {
  reason: number
  settlementTimedOut: boolean
  winnerRefund: string
  borrowerCompensation: string
  treasuryRemainder: string
  slashTx: string | null
  fallbackEnabledTx: string | null
}

export interface Run {
  runId: string
  scenario: RunScenario
  mode: string
  note?: string
  createdAt: string
  status: RunStatus
  chainIds: Record<ChainKey, number>
  contracts: RunContracts
  position: RunPosition
  auction: RunAuction
  events: RunEvent[]
  latencies: RunLatencies
  valueSplit: RunValueSplit
  fallback: RunFallback | null
  slash: RunSlash | null
}

export const CHAIN_META: Record<ChainKey, { label: string; short: string; color: string; dot: string }> = {
  base: {
    label: "Base Sepolia",
    short: "Base",
    color: "text-[#5B8CFF]",
    dot: "bg-[#0052FF]",
  },
  lasna: {
    label: "Reactive Lasna",
    short: "Lasna",
    color: "text-[#A78BFA]",
    dot: "bg-[#8B5CF6]",
  },
  unichain: {
    label: "Unichain Sepolia",
    short: "Unichain",
    color: "text-[#FF7AB8]",
    dot: "bg-[#FF4DA6]",
  },
}
