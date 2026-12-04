# 04 — Frontend and Dashboard

**Purpose:** make the three-chain mechanism visible, legible, and provable in under three minutes. The dashboard is not decoration; it is the judge's proof surface.

---

## 1. Goals

A judge must be able to:

1. Understand the problem in 15 seconds.
2. Watch a recorded run from Base → Lasna → Unichain → Base → Unichain without a wallet.
3. See the borrower surplus land at **$277**.
4. See the winner profit, solver fee, and protocol penalty reconcile to the collateral value.
5. Click every hop and land on a real explorer transaction.
6. See the latency table and the fallback run.
7. Connect a wallet on Unichain and place a bid with test USDC.

A non-technical judge must not need a wallet, a chain switch, or an explanation to understand the recorded run.

---

## 2. Routes and modes

| Route | Mode | Wallet | Data source |
|---|---|---|---|
| `/` | Live | Optional for reading; required to bid | RPC polling of Base, Unichain, Lasna |
| `/judge` | Replay | Never | `web/src/fixtures/latest.json` |
| `/judge?run=002` | Replay a specific run | Never | `dashboard/data/runs/002.json` |
| `/proof` | Evidence | Never | `deployments.json` + latest run |

The header has a two-state toggle: **Replay** / **Live**. The default landing page is **Replay** if no wallet is connected, and **Live** if a wallet is connected. A judge who opens the link cold sees the replay.

---

## 3. Page layout

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│  BIDLINE   Liquidations become global auctions.        [Replay] [Live]  [↗]  │
│  Base Sepolia · Reactive Lasna · Unichain Sepolia          [Connect wallet]   │
├──────────────────────────────────────────────────────────────────────────────┤
│  ┌─────────────────────┐  ┌──────────────────────────┐  ┌─────────────────┐  │
│  │ POSITION            │  │ THREE-CHAIN TIMELINE     │  │ AUCTION         │  │
│  │ 1 WETH collateral   │  │ ① Base  PositionUnhealthy│  │ Reserve  $2,321 │  │
│  │ 2,200 USDC debt     │  │ ② Lasna react → open     │  │ Highest  $2,600 │  │
│  │ HF 0.98  [PENDING]  │  │ ③ Unichain AuctionOpened │  │ Next min $2,626 │  │
│  │ Oracle $2,700       │  │ ④ Unichain BidPlaced ×3  │  │ Bidders  3      │  │
│  │ Borrower recipient  │  │ ⑤ Unichain AuctionSettled│  │ Ends in  00:42  │  │
│  │ 0x...               │  │ ⑥ Base PositionSettled   │  │ [Place bid]     │  │
│  └─────────────────────┘  │ ⑦ Unichain Confirmed     │  └─────────────────┘  │
│                           └──────────────────────────┘                       │
├──────────────────────────────────────────────────────────────────────────────┤
│  VALUE SPLIT                                                                  │
│  [Debt $2,200][Penalty $110][Solver $13][Borrower surplus $277][Winner $100]  │
│  Borrower surplus:  $277  ← the money shot                                    │
│  Local liquidation: $0 borrower surplus, $390 winner profit                   │
├──────────────────────────────────────────────────────────────────────────────┤
│  LATENCY          on-chain p50 / p95        client-observed p50 / p95         │
│  Auction open     2.1s / 2.8s               2.3s / 3.0s                       │
│  Close → settled  1.9s / 2.7s               2.1s / 2.9s                       │
│  Confirmation     1.8s / 2.6s               2.0s / 2.8s                       │
│  Coordination     5.8s / 7.4s               6.4s / 8.1s                       │
├──────────────────────────────────────────────────────────────────────────────┤
│  TX PROOF   [Base] [Lasna] [Unichain]  every hash, block, timestamp, link     │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 3.1 Mobile

Stack the columns in this order:

1. Status and surplus counter.
2. Timeline.
3. Auction panel.
4. Position card.
5. Value split.
6. Latency.
7. Proof list.

The money shot must be visible above the fold on a 390×844 viewport.

---

## 4. Data model

The replay and live modes share one `Run` type. The fixture is the contract between the script and the UI.

### 4.1 `Run` JSON schema

```json
{
  "runId": "001",
  "scenario": "success",
  "createdAt": "2026-12-04T18:42:11.000Z",
  "status": "confirmed",
  "chainIds": { "base": 84532, "lasna": 5318007, "unichain": 1301 },
  "contracts": {
    "market": "0x...",
    "oracle": "0x...",
    "weth": "0x...",
    "usdcBase": "0x...",
    "vault": "0x...",
    "auction": "0x...",
    "usdcUni": "0x...",
    "reactive": "0x..."
  },
  "position": {
    "id": "1",
    "borrower": "0x...",
    "borrowerRecipient": "0x...",
    "collateralAmount": "1000000000000000000",
    "debtAmount": "2200000000",
    "priceAtOpen": "2700000000",
    "collateralValue": "2700000000",
    "healthFactor": "981818181818181818",
    "penalty": "110000000",
    "reserve": "2321608041"
  },
  "auction": {
    "id": "0x...",
    "durationSeconds": 60,
    "deadline": 1760000000,
    "winner": "0x...",
    "winningBid": "2600000000",
    "solverFee": "13000000",
    "borrowerSurplus": "277000000",
    "winnerProfit": "100000000",
    "bidCount": 3,
    "bids": [
      {
        "bidder": "0x...",
        "amount": "2400000000",
        "recipient": "0x...",
        "txHash": "0x...",
        "blockNumber": 12345678,
        "blockTimestamp": 1760000000
      }
    ]
  },
  "events": [
    {
      "id": "base-unhealthy",
      "chain": "base",
      "chainId": 84532,
      "name": "PositionUnhealthy",
      "contract": "0x...",
      "txHash": "0x...",
      "blockNumber": 12345678,
      "blockTimestamp": 1760000000,
      "clientObservedAtMs": 1760000000123,
      "explorerUrl": "https://sepolia.basescan.org/tx/0x...",
      "args": {
        "positionId": "1",
        "borrower": "0x...",
        "debtAmount": "2200000000",
        "penaltyAmount": "110000000",
        "collateralAmount": "1000000000000000000",
        "collateralValue": "2700000000"
      }
    }
  ],
  "latencies": {
    "openMs": 2100,
    "settleMs": 1900,
    "confirmMs": 1800,
    "coordinationMs": 5800,
    "auctionDurationMs": 62000,
    "clientOpenMs": 2350,
    "clientSettleMs": 2100,
    "clientConfirmMs": 2000,
    "clientCoordinationMs": 6450
  },
  "valueSplit": {
    "collateralValue": "2700000000",
    "debt": "2200000000",
    "penalty": "110000000",
    "solverFee": "13000000",
    "borrowerSurplus": "277000000",
    "winnerProfit": "100000000"
  },
  "fallback": null
}
```

### 4.2 Fallback run

```json
{
  "scenario": "fallback",
  "status": "fallback",
  "fallback": {
    "reason": 0,
    "reasonLabel": "no bid",
    "auctionFailedTx": "0x...",
    "fallbackEnabledTx": "0x...",
    "liquidatedTx": "0x...",
    "liquidator": "0x...",
    "localProfit": "390000000",
    "borrowerSurplus": "0"
  }
}
```

### 4.3 Slash run

```json
{
  "scenario": "slash",
  "status": "slashed",
  "slash": {
    "reason": 2,
    "settlementTimedOut": true,
    "winnerRefund": "2600000000",
    "borrowerCompensation": "277000000",
    "treasuryRemainder": "4723000000",
    "slashTx": "0x...",
    "fallbackEnabledTx": "0x..."
  }
}
```

### 4.4 Formatting rules

- Store all token amounts as decimal strings in base units.
- Format in the UI with `formatUnits` and the token decimals.
- Show USDC with 0–2 decimals; show WETH with 4.
- Show health factor with 2 decimals (`0.98`), colored amber below 1.0, green above 1.05.
- Show timestamps as `HH:MM:SS UTC` and relative (`+2.1s`).
- Show latency in seconds with one decimal below 10s, milliseconds above 10s? Use `2.1s` consistently; the table can show `2,100 ms` in a tooltip.

---

## 5. Live mode reads

Poll every 1,000ms. Use one `publicClient` per chain. If a chain RPC fails, keep the last value and show a `stale` badge; do not blank the page.

### 5.1 Base Sepolia

| Read | Contract | Function | UI |
|---|---|---|---|
| Position | Market | `positions(1)` | Collateral, debt, state, recipient, frozen terms |
| Health factor | Market | `healthFactor(1)` | Gauge and status |
| Oracle price | Oracle | `latestPrice()` | Price and freshness |
| Collateral balance | WETH | `balanceOf(market)` | Sanity check |
| Reserve | Market | `reserve()` | Protocol penalty earned |
| Borrower balances | WETH/USDC | `balanceOf(borrower)` | Optional detail |

### 5.2 Unichain Sepolia

| Read | Contract | Function | UI |
|---|---|---|---|
| Auction | Auction | `auctions(auctionId)` | Reserve, highest bid, deadline, state, winner |
| Min next bid | Auction | `minNextBid(auctionId)` | Bid input lower bound |
| Refundable | Auction | `refundable(address)` | Refund button |
| USDC balance | USDC | `balanceOf(address)` | Bid capacity |
| Allowance | USDC | `allowance(owner, auction)` | Approve step |
| Bond | Auction | `solverBond(solver)` | Solver panel |

### 5.3 Reactive Lasna

| Read | Contract | Function | UI |
|---|---|---|---|
| Tracked stage | Reactive | `tracked(auctionId)` | Timeline step and stage pill |
| Active IDs | Reactive | `activeIds(index)` | Debug panel |
| Configured | Reactive | `configured()` | Health check |
| Balance/debt | System | `debt(reactive)` and `balanceOf` | Fee warning |

### 5.4 Event polling

Use `getLogs` with a cached `fromBlock` rather than a websocket:

```ts
const logs = await baseClient.getLogs({
  address: market,
  event: positionUnhealthyEvent,
  fromBlock: lastBaseBlock + 1n,
  toBlock: await baseClient.getBlockNumber(),
});
```

- Decode with the ABI.
- Append to a local event list, deduplicate by `txHash + logIndex`.
- Compute the timeline from the event list, not from a hard-coded sequence.
- If a log is missing, the timeline shows `waiting` rather than inventing a step.

**Why polling:** public RPC websockets are unreliable on testnets; a 1s poll is enough for a 60s auction and is easier to debug.

---

## 6. Judge mode

### 6.1 Behavior

- Load `latest.json` from the build.
- Render the final state immediately, then animate the timeline from the first event.
- Auto-play at 1× (one step every ~1.2s). Controls: play/pause, restart, speed 0.5×/1×/2×, step forward/back.
- No wallet, no RPC, no chain switch.
- A banner: **"Recorded run · 4 December 2026 · no wallet needed."**
- A button: **"Go live"** switches to `/`.
- A button: **"Open all proofs"** opens the explorer links in new tabs? Browsers block multiple popups; instead, render a proof list with individual links.

### 6.2 Auto-play timing

Use the real event offsets, compressed:

```text
stepDelay = clamp(nextEvent.timestamp - currentEvent.timestamp, 800ms, 2500ms) / speed
```

The auction bidding steps should not wait 60 seconds; compress the bidding window to 2–3 seconds. The latency numbers in the table still show the real values.

### 6.3 Money shot

At the `SettlementConfirmed` step:

- Animate the surplus counter from `$0` to `$277`.
- Pulse the borrower recipient address.
- Show the value-split bar segments in sequence.
- Show a small confetti-free glow; no gimmicks.

### 6.4 Fallback mode

A toggle in the judge header: **Success run / Fallback run / Slash run**. The fallback replay shows:

- `AuctionFailed` with reason "no bid" (the contract rejects any bid below the reserve, so an empty book is
  the only way the auction fails).
- `FallbackEnabled`.
- `Liquidated`.
- Borrower surplus `$0`, local liquidator profit `$390`.
- A callout: "The borrower is never worse off than the status quo; the auction is optional upside."

The slash replay (`003`) shows `AuctionSettled` → `SolverSlashed` after the settlement timeout →
`AuctionFailed(reason "solver timeout")` → `FallbackEnabled` → `Liquidated`, with the winner refunded and the
bond split between the borrower and the treasury.

### 6.5 Proof view

A table with one row per hop:

| # | Chain | Event | Tx | Block | Time | Explorer |
|---:|---|---|---|---:|---|---|
| 1 | Base | PositionUnhealthy | `0x...` | 123 | 18:42:11 | ↗ |
| 2 | Lasna | CallbackRequested | `0x...` | 456 | 18:42:12 | ↗ |
| 3 | Unichain | AuctionOpened | `0x...` | 789 | 18:42:13 | ↗ |
| ... |

Copy buttons for hashes. A "verify" link for each chain's explorer.

---

## 7. Components

### 7.1 `App`

- Reads the route (`/` or `/judge`).
- Loads the fixture in judge mode.
- Sets up live polling in live mode.
- Renders the header and the three-column grid.
- Error boundary: if a component throws, show a fallback with the proof list.

### 7.2 `Header`

- Logo and one-line tagline.
- Mode toggle.
- Chain badges with colored dots: Base blue, Lasna purple, Unichain pink.
- Wallet button.
- Link to the GitHub repo and the video.

### 7.3 `PositionCard`

- Collateral: `1.0000 WETH`.
- Debt: `2,200.00 USDC`.
- Oracle price: `$2,700.00` with a freshness dot.
- Health factor: `0.98` with a gauge; threshold marker at `1.00`.
- State pill: `HEALTHY`, `PENDING`, `SETTLED`, `FALLBACK`, `LIQUIDATED`.
- Borrower recipient: truncated address with a copy button.
- A small "why pending?" tooltip: "Local liquidation is blocked for 300s while the auction opens and settles."

### 7.4 `ChainTimeline`

- Seven steps, each with chain color, icon, label, timestamp, and explorer link.
- States: `done`, `active`, `waiting`, `failed`.
- Animated connector pulse from the active step to the next.
- On mobile, vertical; on desktop, vertical in the center column.
- Step labels:
  1. `PositionUnhealthy` — Base.
  2. `react()` → `openAuction` — Lasna.
  3. `AuctionOpened` — Unichain.
  4. `BidPlaced` × N — Unichain.
  5. `AuctionSettled` — Unichain.
  6. `PositionSettled` — Base.
  7. `SettlementConfirmed` — Unichain.
- In fallback mode, step 5 becomes `AuctionFailed`, step 6 `FallbackEnabled`, step 7 `Liquidated`.

### 7.5 `AuctionPanel`

- Reserve, current highest bid, minimum next bid, bidder count.
- Countdown with a progress ring; turns amber in the last 30s.
- `Place bid` button.
- `Withdraw refund` button if `refundable > 0`.
- `Get test USDC` button (mint on Unichain).
- Bid history list: bidder, amount, time, recipient.
- Winner state: show the winner and the collateral recipient.
- If the auction is not open, show the next action and a link to the position.

### 7.6 `BidModal`

Fields:

- Amount (USDC), prefilled with `minNextBid`.
- Collateral recipient on Base (default: connected address).
- The MVP accepts an EOA recipient only; a contract address is rejected with `InvalidRecipient`. Show this as a field hint, not a silent failure.
- Summary: new highest bid, new borrower surplus (if this bid wins at close), winner profit at the stored collateral value.
- Actions:
  1. Switch to Unichain if needed.
  2. Approve USDC if allowance is insufficient.
  3. `bid(auctionId, amount, recipient)`.
  4. Wait for the receipt; show the tx link.
- Errors:
  - User rejected.
  - Wrong chain.
  - Insufficient USDC.
  - Bid below minimum (refresh).
  - Auction ended (refresh).
  - Recipient zero.

### 7.7 `ValueSplitBar`

- A stacked horizontal bar with five segments: debt, penalty, solver fee, borrower surplus, winner profit.
- Total equals the collateral value.
- Labels and amounts below the bar; hover/tap highlights a segment.
- A toggle: **Bidline / Local liquidation**.
  - Bidline: debt 2,200, penalty 110, solver 13, borrower 277, winner 100.
  - Local: debt 2,200, penalty 110, borrower 0, winner 390.
- The surplus counter is the largest number on the page.

### 7.8 `LatencyTable`

- Rows: auction open, close → settled, confirmation, coordination.
- Columns: on-chain p50, on-chain p95, client p50, client p95.
- A footnote: "On-chain = block timestamps (1s granularity). Client = first observation by the script. Bidding window excluded from coordination."
- A small bar chart per row; no 3D, no gradients that hide the numbers.

### 7.9 `TxProofList`

- Grouped by chain.
- Each row: event, tx hash (truncated), block, timestamp, explorer link, copy button.
- A "download JSON" button for the run.
- A "verify all" checklist that turns green as each link is clicked? Do not fake verification; just list.

### 7.10 `SurplusCounter`

- Animates from 0 to the target over 1.2s with `requestAnimationFrame`.
- Uses `Intl.NumberFormat` for USD.
- Respects `prefers-reduced-motion`: jump to the final value.

### 7.11 `WalletButton`

- Detects `window.ethereum`.
- `eth_requestAccounts`.
- Shows a truncated address and a disconnect option.
- If on the wrong chain, offers `Switch to Unichain` with `wallet_switchEthereumChain`; if the chain is missing, `wallet_addEthereumChain`.
- Never blocks judge mode.

### 7.12 `StatusPill`

- `LIVE` (green pulse), `REPLAY` (blue), `PENDING` (amber), `SETTLED` (green), `FALLBACK` (orange), `SLASHED` (red).
- Text plus color; never color alone.

---

## 8. Design system

### 8.1 Palette

| Token | Hex | Use |
|---|---|---|
| `bg` | `#080C18` | Page background |
| `surface` | `#111827` | Cards |
| `surface-2` | `#1A2338` | Nested panels |
| `border` | `#26324D` | Borders |
| `text` | `#F3F6FC` | Primary text |
| `muted` | `#93A0B8` | Secondary text |
| `base` | `#0052FF` | Base chain |
| `lasna` | `#8B5CF6` | Reactive Lasna |
| `unichain` | `#FF4DA6` | Unichain |
| `success` | `#22C55E` | Confirmed, surplus |
| `warning` | `#F59E0B` | Pending, last 30s |
| `danger` | `#EF4444` | Failed, slashed |

### 8.2 Typography

- UI: Inter, system fallback.
- Numbers and hashes: JetBrains Mono, `font-variant-numeric: tabular-nums`.
- Headings: 24/32/48px, semibold.
- Body: 14–16px, 1.5 line height.
- Hash text: 12px mono, truncated with an ellipsis.

### 8.3 Components

- 16px radius cards, 1px borders, no heavy shadows.
- 8px spacing scale.
- Buttons: primary (Base blue), secondary (surface-2), danger (red).
- Focus rings visible; keyboard navigable.
- Animations: 150–250ms ease-out; no layout shift.
- Respect `prefers-reduced-motion`.

### 8.4 Accessibility

- Contrast ratio ≥ 4.5:1 for text.
- Every icon has a label or `aria-label`.
- The timeline is a list with `aria-current="step"`.
- The surplus counter announces the final value in a live region.
- The bid modal traps focus and closes on Escape.
- The video has captions; the dashboard has text alternatives for the key numbers.

---

## 9. Live bidding flow

```text
1. User clicks "Place bid".
2. Modal reads the current auction and minNextBid.
3. If wallet is not on Unichain 1301, switch/add.
4. If USDC balance < amount, show "Get test USDC".
5. If allowance < amount, send approve; wait; then bid.
6. Send bid(auctionId, amount, recipient).
7. Wait for the receipt.
8. Refresh auction, refundable, and the timeline.
9. Show "You are the highest bidder" and the new surplus.
```

**Edge cases:**

- The auction closes while the modal is open: refresh and disable the submit button.
- A new bid lands and the minNextBid rises: refresh and show the new minimum.
- The user is outbid: show a toast and a refund button.
- The RPC is slow: show a pending state; do not double-send.
- The user rejects the wallet prompt: close the pending state; no error toast spam.

---

## 10. Live mode defaults

- Position ID: `1` (from `deployments.json` or the latest run).
- Auction ID: computed from `keccak256(abi.encode(baseChainId, market, positionId))`; the UI can read it from the latest `AuctionOpened` event or `market.auctionId(1)`.
- If no auction exists, show the position card and a "Waiting for unhealthy" state.
- If the auction is settled, show the winner and the proof.
- If the run is fallback, show the fallback panel.

---

## 11. Performance and reliability

- Poll every 1s; pause polling when the tab is hidden.
- Cache immutable contract addresses and ABIs.
- Use `Promise.allSettled` for multi-chain reads; one failing chain must not blank the page.
- Show a `last updated` timestamp and a stale badge after 5s without a successful read.
- Avoid large event scans: store the deployment block in `deployments.json`; scan from there in chunks of 2,000 blocks.
- Bundle size target: < 500 KB gzipped; lazy-load Recharts if needed.
- No backend; no API keys in the client.

---

## 12. Deployment

- Vercel project from the `web/` directory.
- Environment variables:
  ```text
  VITE_BASE_RPC=https://sepolia.base.org
  VITE_UNI_RPC=https://sepolia.unichain.org
  VITE_LASNA_RPC=https://lasna-rpc.rnk.dev/
  ```
- Addresses come from `deployments.json`, imported at build. Do not duplicate addresses in `.env`.
- The fixture `latest.json` is committed; the build does not depend on a live RPC for judge mode.
- Add an Open Graph image with the surplus number and the three-chain diagram.
- Set the page title: `Bidline — Liquidations become global auctions`.

---

## 13. Acceptance checklist

- [ ] `/judge` works with no wallet and no RPC.
- [ ] The timeline shows all seven hops with real tx links.
- [ ] The surplus counter reaches `$277`.
- [ ] The value split sums to `$2,700`.
- [ ] The local-liquidation toggle shows `$0` borrower surplus and `$390` winner profit.
- [ ] The fallback run shows `AuctionFailed` → `FallbackEnabled` → `Liquidated`.
- [ ] The latency table shows on-chain and client numbers with the method.
- [ ] A judge can connect a wallet on Unichain and bid with test USDC in under two minutes.
- [ ] The page is usable on a 390px-wide phone.
- [ ] All links work from a logged-out browser.
- [ ] No console errors.
- [ ] The Open Graph image renders correctly.

Proceed to [`05_TESTING.md`](05_TESTING.md).
