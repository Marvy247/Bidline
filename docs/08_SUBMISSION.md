# 08 — Submission

**Purpose:** the DoraHacks project submission, ready to copy. Each `COPY` block is final text —
paste it into the matching form field and change nothing inside it.

---

## 1. Form fields and links

| Field | Value |
|---|---|
| Project name | **Bidline** |
| Tagline | *Liquidations become global auctions. Borrowers keep the upside.* |
| Track | Every Second Counts (Reactive Omni Buildathon) |
| Repo | `https://github.com/Marvy247/Bidline` |
| Demo | *pending — Vercel deploy of `dashboard/`* |
| Judge replay | *pending — `/judge` on the same deploy* |
| Video | *pending — `bash scripts/demo-video.sh`, upload, then paste* |
| License | MIT |

| Fact | Value |
|---|---|
| Deadline | 5 December 2026, 20:00 UTC |
| Internal submit target | 5 December 2026, 12:00 UTC |
| Contracts | Base Sepolia 84532 · Unichain Sepolia 1301 · Reactive Lasna 5318007 |
| Evidence | 15 runs: 13 success, 1 fallback, 1 slash |

**Status (4 Dec 2026):** contracts deployed and wired on all three chains, 15 runs recorded with
real hashes, latency generated from the CSV, dashboard and screenshots complete. The repository
is pushed. Still open: deploy the dashboard, record and upload the video, then paste the three
links above.

---

## 2. Copy blocks

### COPY: project name

```text
Bidline
```

### COPY: tagline

```text
Liquidations become global auctions. Borrowers keep the upside.
```

### COPY: track

```text
Every Second Counts
```

### COPY: description

```markdown
## The problem

When a position becomes unhealthy, the race is already over. The fastest liquidation bot repays
the debt, seizes the collateral at a fixed penalty, and keeps everything above it. In our demo
position a local bot captures $390 of upside and the borrower receives $0. Capital sitting on
another chain cannot compete: it would have to bridge first, which takes minutes, not blocks.

## What Bidline does

Bidline inserts an auction between "unhealthy" and "liquidated".

1. The lending market marks the position `auctionPending` and blocks local liquidation for a
   grace period.
2. A Reactive contract on Lasna reacts to `PositionUnhealthy` and opens an English auction on
   Unichain Sepolia about two seconds later — measured across 13 runs at p50 2.0s, p95 3.0s.
3. Bidders bid with USDC that never had to bridge. The capital is already where the auction is,
   so nothing about the outcome depends on bridge latency.
4. The auction settles. A bonded solver, pre-funded on Base, repays the debt to the market; the
   winning bidder receives the collateral on Base; the borrower receives the surplus on
   Unichain.
5. If nobody bids, or the solver misses its window, the auction fails cleanly and the market
   falls back to local liquidation. If the solver took the collateral and then timed out, its
   bond is slashed and split between the treasury, the winning bidder and the borrower.

No keeper server, no hot key, no operator deciding when to liquidate: a deterministic state
machine reacts to the event and every hop can be replayed from its transaction hash.

## The result

The reference position is 1 WETH of collateral valued at $2,700 against a $2,200 debt plus a
$110 penalty. The $390 above debt and penalty is the contested upside.

- Local liquidation: borrower $0, protocol $2,310.
- Bidline auction: winning bidder $100 profit, bonded solver $13, protocol $110, borrower $277.

The value split reconciles exactly to $2,700, and the borrower is never worse off than the
status quo — that is the invariant the market enforces, not a marketing claim.

## Evidence

15 runs on testnet: 13 successes, 1 fallback (no bid, local liquidation executed), 1 slash
(solver timed out after taking collateral, bond split). One of the successes was settled by a
bid placed from the Bidline dashboard, with no scripting in the loop.

Coordination latency, excluding the 60-second bidding window, on-chain block timestamps over
the 13 confirmed runs:

- Base `PositionUnhealthy` → Unichain `AuctionOpened`: p50 2.0s, p95 3.0s
- Unichain `AuctionSettled` → Base `PositionSettled`: p50 1.0s, p95 2.0s
- Base `PositionSettled` → Unichain `SettlementConfirmed`: p50 2.0s, p95 4.0s
- Total coordination: p50 5.0s, p95 8.0s (client-observed p50 14.8s, p95 21.7s)

One full loop, position 3, end to end:

1. Base `PositionUnhealthy` — 0x8af01173fc882fcc0c603c02d9e1aa2ff5ca2c6077e5ccf03065bfaa3378b404
2. Lasna `react()` → `openAuction` — 0xaf55405b56acc6112a5ec5986d933f6953cf53fc5fc6996cf805982084613001
3. Unichain `AuctionOpened` — 0x346c25049412109feee4116e16344df0b75ee98e9db2521edf5323f560241fd0
4. Unichain `BidPlaced` ×3 (2,400 → 2,500 → 2,600) — 0x6e5e673ecb0b890a74f0a8afc7af3ae9b6201dfda2971d3ee19558f77e14f8db, 0x506e109f0d217bac4745649fd034c9adb17e1292d8fa6560c9577499746118a4, 0xc2a37d5e851b8a87d68d8635bfbfe1064b758b10ee64dc1c6a6ef19d481e8eca
5. Unichain `AuctionSettled` — 0x81848df447470785c742486747384c374e4f50a60585cf9f6fa6290d0b28eec3
6. Base `PositionSettled` — 0x31677d368659893426b63f5c1ebeeb18198fec6920e2400c747c11323ad6ca89
7. Unichain `SettlementConfirmed` — 0x16dda315527f5374e2059bfd46507bdd9d308ab10a1a794142d2a0623707c794

Every hash is a successful transaction on its chain's explorer; the fallback and slash loops are
in `results/runs/`.

## Deployment

Base Sepolia (84532)

- MockLendingMarket — 0xde2d3175a01c70a7b28c856b64467bf0022eae08
- SolverVault — 0xd54094c2431968e7171dcb4f78015e86dc40f2ce
- MockWETH / MockUSDC / MockOracle — 0xa9563eb426368e0618289a2331534ab1c8e805ae / 0x1d19bfcbd32792fd7a4dcee05c7cc086c0db93e8 / 0xc760cdb837e9fb8cc72133dcf22f7ed665340db4

Unichain Sepolia (1301)

- BidlineAuction — 0xea3582ec1b7f43daf91d4850bb33d56b50edc25e
- MockUSDC — 0x95c033e817023e2b1c4e6e55f70d488fec39fd24

Reactive Lasna (5318007)

- BidlineReactive — 0xc6dFd5ad02d877582A4c81840Ab4E944c608021a

## What is real, and what is not

Real: the three contracts are deployed and wired on three chains, the cross-chain loop runs
unattended, the 15 runs are on-chain, and the latency numbers come from the block timestamps of
those runs.

Not real yet, stated plainly:

- The lending market is a reference implementation on Base Sepolia, not a live Morpho or Aave
  position. Adapters are the next step.
- There is one bonded solver. The solver registry is permissionless on the roadmap.
- Testnet only, not audited, and the price oracle is owner-set mock data rather than
  Chainlink or Pyth.
- Borrower surplus, winner collateral, solver payment and treasury are paid to EOAs; smart
  accounts need a pull-based claim.
- Base settlement and Unichain confirmation are two phases, not one atomic transaction. The
  boundary race is bounded by the settlement timeout and disclosed in the repository's
  limitations document.

## Repository

https://github.com/Marvy247/Bidline — contracts, tests, the dashboard that replays all three
scenarios without a wallet or an RPC, the latency CSV and every transaction hash.
```

### COPY: built with

```text
Solidity, Foundry, Reactive Omni, Base Sepolia, Unichain Sepolia, Reactive Lasna, Vercel, Next.js, TypeScript
```

### COPY: first time building with Reactive?

```text
Yes. This was our first Reactive Omni build, and the callback payload was the hard part: the proxy replaces the 160-bit address field of the callback's first argument with the reactive contract's address, so that argument has to be an address and the destination has to authenticate both the callback proxy and the sender. We built a mock system contract and callback proxy to exercise the exact auth path locally before spending testnet gas, and kept a regression test for the overwrite. The other lesson is funding: any debt on the reactive contract silently stops execution.
```

### COPY: hardest part

```text
The cross-chain state machine. The auction has to open before a local liquidator can seize the position, and settlement has to be triggered by an outcome on a different chain. We handled front-running at the market level with an auctionPending grace period, and liveness with a bonded solver, a confirmation hop, a timeout, and a permissionless local fallback so the market can never be stuck waiting on another chain.
```

---

## 3. Before submitting

- [ ] Deploy `dashboard/` to Vercel (root directory `dashboard`), open `/judge` logged out with no
      wallet, and paste both URLs into §1.
- [ ] Record the video, upload it, paste the URL into §1.
- [ ] Answer "How did you hear about the hackathon?" — a factual question about you, deliberately
      not drafted here.
- [ ] Preview the description on DoraHacks and check the links resolve.
- [ ] Submit before 12:00 UTC on 5 December.

Do not edit the copy blocks after submitting: the transaction hashes in them must stay valid.
