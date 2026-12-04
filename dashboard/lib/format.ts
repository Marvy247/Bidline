const USDC_DECIMALS = 6
const WETH_DECIMALS = 18

function toNumber(value: string, decimals: number): number {
  return Number(value) / 10 ** decimals
}

export function formatUsdc(value: string | null | undefined, decimals = 2): string {
  if (value === null || value === undefined) return "—"
  const amount = toNumber(value, USDC_DECIMALS)
  return amount.toLocaleString("en-US", {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  })
}

export function formatUsdcCompact(value: string | null | undefined): string {
  if (value === null || value === undefined) return "—"
  const amount = toNumber(value, USDC_DECIMALS)
  if (amount >= 1_000_000) return `${(amount / 1_000_000).toFixed(2)}M`
  return amount.toLocaleString("en-US", { maximumFractionDigits: 0 })
}

export function formatWeth(value: string | null | undefined, decimals = 4): string {
  if (value === null || value === undefined) return "—"
  return toNumber(value, WETH_DECIMALS).toLocaleString("en-US", {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  })
}

export function formatHealth(value: string | null | undefined): string {
  if (!value) return "—"
  return (Number(value) / 1e18).toFixed(2)
}

export function formatPrice(value: string | null | undefined): string {
  if (!value) return "—"
  return `$${Number(value).toLocaleString("en-US", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`
}

export function shortAddress(address: string | null | undefined): string {
  if (!address) return "—"
  if (address.length <= 12) return address
  return `${address.slice(0, 6)}…${address.slice(-4)}`
}

export function shortHash(hash: string | null | undefined): string {
  if (!hash) return "—"
  if (hash.length <= 18) return hash
  return `${hash.slice(0, 10)}…${hash.slice(-6)}`
}

export function formatSeconds(ms: number | null | undefined): string {
  if (ms === null || ms === undefined) return "—"
  return `${(ms / 1000).toFixed(1)}s`
}

export function formatUtc(seconds: number | null | undefined): string {
  if (!seconds) return "—"
  return new Date(seconds * 1000)
    .toISOString()
    .slice(11, 19)
    .concat(" UTC")
}

export function formatDate(iso: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return iso
  return date.toLocaleDateString("en-US", {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  })
}

export function usdc(value: number): string {
  return Math.round(value * 10 ** USDC_DECIMALS).toString()
}

export function minNextBid(highestBid: string | null, reserve: string): string {
  const highest = Number(highestBid ?? 0)
  if (highest === 0) return reserve
  const increment = Math.max(1_000_000, Math.floor(highest / 100))
  return String(highest + increment)
}
