// Minimal EVM plumbing for the live bid panel: an injected wallet (EIP-1193) for
// writes, plain JSON-RPC for reads. No wallet library is bundled, so the judge
// dashboard keeps working with no wallet installed.

export const BASE_RPC = process.env.NEXT_PUBLIC_BASE_RPC_URL ?? "https://sepolia.base.org"
export const UNICHAIN_RPC = process.env.NEXT_PUBLIC_UNICHAIN_RPC_URL ?? "https://sepolia.unichain.org"

export const BASE_MARKET = process.env.NEXT_PUBLIC_BASE_MARKET ?? "0xdE2d3175A01C70A7b28c856b64467Bf0022eAe08"
export const UNI_AUCTION = process.env.NEXT_PUBLIC_UNI_AUCTION ?? "0xea3582ec1b7f43daf91d4850bb33d56b50edc25e"
export const UNI_USDC = process.env.NEXT_PUBLIC_UNI_USDC ?? "0x95c033e817023e2b1c4e6e55f70d488fec39fd24"

export const UNICHAIN_SEPOLIA_CHAIN_ID = 1301
export const UNICHAIN_SEPOLIA_HEX = "0x515"
export const UNICHAIN_EXPLORER = "https://sepolia.uniscan.xyz"

// Selectors for `cast sig`: auctionId(uint256), getAuction(uint256),
// bid(uint256,uint256,address), approve(address,uint256), allowance(address,address), balanceOf(address).
const SELECTOR = {
  auctionId: "0x881dce2b",
  getAuction: "0x78bd7935",
  bid: "0x742f0a90",
  approve: "0x095ea7b3",
  allowance: "0xdd62ed3e",
  balanceOf: "0x70a08231",
} as const

export interface EthereumProvider {
  request(args: { method: string; params?: unknown[] }): Promise<unknown>
}

export interface AuctionView {
  auctionId: bigint
  positionId: bigint
  solver: string
  reservePrice: bigint
  highestBid: bigint
  highestBidder: string
  deadline: number
  settledAt: number
  state: number
}

export const AUCTION_STATE = ["None", "Open", "Settled", "Confirmed", "Failed", "Slashed"] as const

function word(value: bigint | string): string {
  return BigInt(value).toString(16).padStart(64, "0")
}

function addressWord(address: string): string {
  return address.toLowerCase().replace(/^0x/, "").padStart(64, "0")
}

function addressFromWord(hex: string): string {
  return `0x${hex.slice(-40)}`
}

// The public testnet RPCs intermittently drop requests, so reads retry a few
// times before the panel surfaces an error. Mirrors the retries in scripts/.
const RPC_ATTEMPTS = 3

async function rpcOnce<T>(url: string, method: string, params: unknown[]): Promise<T> {
  const response = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
  })
  if (!response.ok) throw new Error(`RPC ${method} failed: ${response.status}`)
  const payload = (await response.json()) as { result?: T; error?: { message?: string } }
  if (payload.error) throw new Error(payload.error.message ?? `RPC ${method} failed`)
  if (payload.result === undefined) throw new Error(`RPC ${method} returned no result`)
  return payload.result
}

async function rpc<T>(url: string, method: string, params: unknown[]): Promise<T> {
  let lastError: unknown
  for (let attempt = 0; attempt < RPC_ATTEMPTS; attempt += 1) {
    try {
      return await rpcOnce<T>(url, method, params)
    } catch (cause) {
      lastError = cause
      if (attempt < RPC_ATTEMPTS - 1) {
        await new Promise((resolve) => setTimeout(resolve, 250 * (attempt + 1)))
      }
    }
  }
  throw lastError instanceof Error ? lastError : new Error(`RPC ${method} failed`)
}

export function encodeAuctionId(positionId: string): string {
  return SELECTOR.auctionId + word(BigInt(positionId))
}

export function encodeBid(auctionId: bigint, amount: bigint, recipient: string): string {
  return SELECTOR.bid + word(auctionId) + word(amount) + addressWord(recipient)
}

export function encodeApprove(spender: string, amount: bigint): string {
  return SELECTOR.approve + addressWord(spender) + word(amount)
}

export function encodeAllowance(owner: string, spender: string): string {
  return SELECTOR.allowance + addressWord(owner) + addressWord(spender)
}

export function encodeBalanceOf(owner: string): string {
  return SELECTOR.balanceOf + addressWord(owner)
}

export function decodeUint(hex: string): bigint {
  return hex && hex !== "0x" ? BigInt(hex) : 0n
}

export function decodeAuction(hex: string): AuctionView {
  const raw = hex.replace(/^0x/, "")
  const parts: string[] = []
  for (let index = 0; index < raw.length; index += 64) parts.push(raw.slice(index, index + 64))
  const at = (index: number) => BigInt(`0x${parts[index] || "0"}`)
  return {
    auctionId: at(0),
    positionId: at(1),
    solver: addressFromWord(parts[7] || ""),
    reservePrice: at(13),
    highestBid: at(14),
    highestBidder: addressFromWord(parts[15] || ""),
    deadline: Number(at(19)),
    settledAt: Number(at(20)),
    state: Number(at(23)),
  }
}

export async function readAuctionId(positionId: string): Promise<bigint> {
  const result = await rpc<string>(BASE_RPC, "eth_call", [
    { to: BASE_MARKET, data: encodeAuctionId(positionId) },
    "latest",
  ])
  return decodeUint(result)
}

export async function readAuction(auctionId: bigint): Promise<AuctionView> {
  const result = await rpc<string>(UNICHAIN_RPC, "eth_call", [
    { to: UNI_AUCTION, data: SELECTOR.getAuction + word(auctionId) },
    "latest",
  ])
  return decodeAuction(result)
}

export async function readAllowance(owner: string, spender: string): Promise<bigint> {
  const result = await rpc<string>(UNICHAIN_RPC, "eth_call", [
    { to: UNI_USDC, data: encodeAllowance(owner, spender) },
    "latest",
  ])
  return decodeUint(result)
}

export async function readUsdcBalance(owner: string): Promise<bigint> {
  const result = await rpc<string>(UNICHAIN_RPC, "eth_call", [
    { to: UNI_USDC, data: encodeBalanceOf(owner) },
    "latest",
  ])
  return decodeUint(result)
}

export async function waitForReceipt(hash: string): Promise<{ status: string } | null> {
  for (let attempt = 0; attempt < 60; attempt += 1) {
    const receipt = await rpc<{ status: string } | null>(UNICHAIN_RPC, "eth_getTransactionReceipt", [hash])
    if (receipt) return receipt
    await new Promise((resolve) => setTimeout(resolve, 2000))
  }
  return null
}

export function getInjectedProvider(): EthereumProvider | null {
  if (typeof window === "undefined") return null
  const injected = (window as unknown as { ethereum?: EthereumProvider }).ethereum
  return injected ?? null
}

export async function connectInjected(provider: EthereumProvider): Promise<string> {
  const accounts = (await provider.request({ method: "eth_requestAccounts" })) as string[]
  if (!accounts?.length) throw new Error("No account returned by the wallet")
  return accounts[0]
}

export async function ensureUnichain(provider: EthereumProvider): Promise<void> {
  const chainId = (await provider.request({ method: "eth_chainId" })) as string
  if (chainId.toLowerCase() === UNICHAIN_SEPOLIA_HEX) return
  try {
    await provider.request({
      method: "wallet_switchEthereumChain",
      params: [{ chainId: UNICHAIN_SEPOLIA_HEX }],
    })
  } catch {
    await provider.request({
      method: "wallet_addEthereumChain",
      params: [
        {
          chainId: UNICHAIN_SEPOLIA_HEX,
          chainName: "Unichain Sepolia",
          nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
          rpcUrls: [UNICHAIN_RPC],
          blockExplorerUrls: [UNICHAIN_EXPLORER],
        },
      ],
    })
  }
}
