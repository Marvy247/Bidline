# 08 — Submission

**Purpose:** package the work so a judge can verify it in two minutes, and submit before the deadline with every claim backed by a link.

---

## 1. Submission facts

| Item | Value |
|---|---|
| Hackathon | Reactive Omni Buildathon |
| Track | Every Second Counts (ECC) |
| Deadline | 5 December 2026, 20:00 UTC |
| Internal submit target | 5 December 2026, 12:00 UTC |
| Project name | **Bidline** |
| Tagline | *Liquidations become global auctions. Borrowers keep the upside.* |
| Repo | `https://github.com/{{ORG}}/bidline` |
| Demo | `https://{{VERCEL_URL}}` |
| Judge replay | `https://{{VERCEL_URL}}/judge` |
| Video | `https://youtu.be/{{VIDEO_ID}}` |
| License | MIT |

**Status (4 Dec 2026):** contracts deployed and wired on all three chains; 15 runs recorded
(13 success, 1 fallback, 1 slash) with real hashes; latency generated from the CSV; dashboard,
screenshots and docs complete. Remaining before submit: push the repo, deploy the dashboard,
record and upload the video, paste the links into §1, then fill the DoraHacks form.

---

## 2. DoraHacks fields

### 2.1 Project name

**Bidline**

### 2.2 Track

**Every Second Counts**

### 2.3 One-line vision

**Bidline turns liquidation into a cross-chain auction, opens it in ~2 seconds with Reactive, and returns the surplus to the borrower.**

### 2.4 Description

Use this as the base. Replace the bracketed numbers with the measured results.

```markdown
When a loan becomes unhealthy, a local bot repays the debt, seizes the collateral, and keeps
the upside. The borrower usually receives nothing above the debt and penalty, and capital on
another chain cannot compete without bridging first.

Bidline inserts an auction between "unhealthy" and "liquidated." The lending market marks the
position `auctionPending` and blocks local liquidation for a grace period. A Reactive contract
on Lasna sees the event and opens an English auction on Unichain in about two seconds. Bidders
compete with USDC that never had to bridge. A bonded solver, pre-funded on Base, repays the
market; the winner receives the collateral on Base; the borrower receives the surplus on
Unichain. If the auction fails or the solver times out, the market falls back to local
liquidation.

In the demo, a local bot would capture $390. Bidline gives $100 to the winning bidder, $13 to
the solver, $110 to the protocol, and $277 to the borrower. The borrower is never worse off
than the status quo.

The MVP is a reference lending market on Base Sepolia, an auction on Unichain Sepolia, and a
coordinator on Reactive Lasna. The full loop is live: 13 successful runs (one of them settled by a
bid placed from the dashboard), 1 fallback run and 1 slash run, real tx hashes, and a measured latency table. The mock market and the single bonded solver are
disclosed; Morpho/Aave adapters and a permissionless solver registry are the roadmap. The MVP
requires EOA recipients for borrower surplus, winner collateral, solver payment, and treasury. Base settlement
and Unichain confirmation are two phases, not one atomic transaction; the settle/confirm race
is bounded by the timeout and disclosed in LIMITATIONS.

Repo: [link]
Demo: [link]
Video: [link]
```

### 2.5 Deployed contracts and networks

List every contract with its chain ID and explorer link. Use `deployments.json`.

```markdown
Base Sepolia (84532)
- MockWETH: 0xa9563eb426368e0618289a2331534ab1c8e805ae — https://sepolia.basescan.org/address/0xa9563eb426368e0618289a2331534ab1c8e805ae
- MockUSDC: 0x1d19bfcbd32792fd7a4dcee05c7cc086c0db93e8 — https://sepolia.basescan.org/address/0x1d19bfcbd32792fd7a4dcee05c7cc086c0db93e8
- MockOracle: 0xc760cdb837e9fb8cc72133dcf22f7ed665340db4 — https://sepolia.basescan.org/address/0xc760cdb837e9fb8cc72133dcf22f7ed665340db4
- SolverVault: 0xd54094c2431968e7171dcb4f78015e86dc40f2ce — https://sepolia.basescan.org/address/0xd54094c2431968e7171dcb4f78015e86dc40f2ce
- MockLendingMarket: 0xde2d3175a01c70a7b28c856b64467bf0022eae08 — https://sepolia.basescan.org/address/0xde2d3175a01c70a7b28c856b64467bf0022eae08
- Base callback proxy: 0x476F44b11F5C942c58f4c8E3d0300E5710743585

Unichain Sepolia (1301)
- MockUSDC: 0x95c033e817023e2b1c4e6e55f70d488fec39fd24 — https://sepolia.uniscan.xyz/address/0x95c033e817023e2b1c4e6e55f70d488fec39fd24
- BidlineAuction: 0xea3582ec1b7f43daf91d4850bb33d56b50edc25e — https://sepolia.uniscan.xyz/address/0xea3582ec1b7f43daf91d4850bb33d56b50edc25e
- Unichain callback proxy: 0x775c9B990ADe401060B78D0e98684eEf8d2466C1

Reactive Lasna (5318007)
- BidlineReactive: 0xc6dFd5ad02d877582A4c81840Ab4E944c608021a — https://lasna.reactscan.net/address/0xc6dFd5ad02d877582A4c81840Ab4E944c608021a
- Reactive system contract: 0x8888888888888888888888888888888888888888

Actors (solver, treasury, borrower, three bidders) are listed in `deployments.json`.
```

### 2.6 Transaction hashes showing the full loop

Provide **three complete loops**, **one failed/fallback loop** and **one slash loop**. For each loop:

```markdown
Loop 1 — position 3, auction 0xb6265abf42b1e4094dfb708538ca8da2e5f517417b377c703fc2971367e22782 (run 001)
1. Base PositionUnhealthy: 0x8af01173fc882fcc0c603c02d9e1aa2ff5ca2c6077e5ccf03065bfaa3378b404
2. Lasna react() → openAuction: 0xaf55405b56acc6112a5ec5986d933f6953cf53fc5fc6996cf805982084613001
3. Unichain AuctionOpened: 0x346c25049412109feee4116e16344df0b75ee98e9db2521edf5323f560241fd0
4. Unichain BidPlaced (bidder 1, 2,400): 0x6e5e673ecb0b890a74f0a8afc7af3ae9b6201dfda2971d3ee19558f77e14f8db
5. Unichain BidPlaced (bidder 2, 2,500): 0x506e109f0d217bac4745649fd034c9adb17e1292d8fa6560c9577499746118a4
6. Unichain BidPlaced (bidder 3, 2,600): 0xc2a37d5e851b8a87d68d8635bfbfe1064b758b10ee64dc1c6a6ef19d481e8eca
7. Unichain AuctionSettled: 0x81848df447470785c742486747384c374e4f50a60585cf9f6fa6290d0b28eec3
8. Base PositionSettled: 0x31677d368659893426b63f5c1ebeeb18198fec6920e2400c747c11323ad6ca89
9. Unichain SettlementConfirmed: 0x16dda315527f5374e2059bfd46507bdd9d308ab10a1a794142d2a0623707c794

Loop 2 — position 23, auction 0x76502eb8c14372cffa8cab34fc1a0c9b0f62a0bc4ef21ef39d9d10c0d4ba29f5 (run 013)
1. Base PositionUnhealthy: 0x46a35fd7d6c69235bbc1f19165f7fb83ac7549ad673c1ba9bbf447741ae80b86
2. Lasna react() → openAuction: 0x4941b39b1804f1670a51681693d5bfa490179569c0f4a74c4b121bdbbc8aed98
3. Unichain AuctionOpened: 0x0a607cc4f73abb71c9b90088ad90b70c427d6b267250e056903970420d7dae5b
4. Unichain BidPlaced (bidder 1, 2,400): 0x0e02b69c07cef082b81f676c2eb9e11a7f0da5557f9f273d63cbecd180e5b233
5. Unichain BidPlaced (bidder 2, 2,500): 0xf22c86e57c1b83ea02cdff1b3d5f1438801c0c30b20c1b602fd793dba19d6009
6. Unichain BidPlaced (bidder 3, 2,600): 0x17caa3c679b2a6f4ddd0ef1d3ce13be7ad3638ba733a09c84b8d5af6d9aa586d
7. Unichain AuctionSettled: 0xc5dfe2efdadf22cacc394a86ab9776f8677346b3a2b65c15c7bf4b8f29fd756b
8. Base PositionSettled: 0x0e950ef31077f242b2450bacb1f5c0ef8d4bf233749993b29ddc5a70cb446a77
9. Unichain SettlementConfirmed: 0xbc698944c206fd12264a3f0ce63ffbb51009f488d52a27b5c5befab569429eb5

Loop 3 — position 26, auction 0x17615c0b292400153c65c3d2d63fc4cf27f18069ca25ea71ec3f9adea27196ce (run 016, bid placed from the dashboard)
1. Base PositionUnhealthy: 0x82ed679d573dc2b438c8113ee3170739683e9a242f4751c088b9463aa5f0b1ba
2. Lasna react() → openAuction: 0x015b6ebf28cbb08e20c31511177589b972b005fa67897aa6448bc9bad7b7a718
3. Unichain AuctionOpened: 0xc1c5e64075785d3aabcd9ecef63ebf866b1ab1a8757947a13d07c7acfdfc0867
4. Unichain BidPlaced (dashboard, 2,700): 0x101352604c07f78e591e254b26eb7807c988194402fa92e54605a42a67218d6a
5. Unichain AuctionSettled: 0xe681a491f4b1b0739fa3309c9a2260674d46558d8e88e7cc373baad4d0aca0d3
6. Base PositionSettled: 0xe07a3e4679fe302cd97e20e2ecc8f88f922a7bc68ecfd174eda4ae6830a398f2
7. Unichain SettlementConfirmed: 0x93ef18c4e9f32e9b22e8963627c01b8bcdaef7d072d422b471f1f78a3d229f1f

Fallback — position 19, auction 0x466c4861c467d0b47d20311814ff0af5a302ae19a118e411ce50423cc32c9ff3 (run 002)
1. Base PositionUnhealthy: 0x0f3766c8a9d7a2a1c10f2e4621549eaa77b03a7dcbd936edb86b77950cacf0ec
2. Lasna react() → openAuction: 0xc012d92a02298fc9ca845b792b6b36ac8f0de49fbf172c2e768313d855290906
3. Unichain AuctionOpened: 0xc1ed17c7eaf18f3f6f89a6b0e1f6aab2503f5778ed617bf05e85e0e63967aa1c
4. Unichain AuctionFailed(reason 0, no bid): 0xa94844ee1ace0739cca9826be8174872e8a7cf3f3362528603b2871221e408cb
5. Base FallbackEnabled (Reactive callback, no separate Lasna tx recorded): 0x8062d9e56f910c076bffbe25a6c6ebb7e29eb6f968f942cf9744699298d2bc69
6. Base Liquidated: 0x34ddd977819bd8506d687c028456da8897167a7929cd36c470cbf71653ba46e3

Slash — position 20, auction 0x195ef0852acccc3e521a5579a9558be13e1daa012b36827307a490721f43b4a7 (run 003)
1. Base PositionUnhealthy: 0x1a3554ca6c054d14062f6b283d1d3414ffb6562ae4767d5d2c1c97480cebc179
2. Lasna react() → openAuction: 0x36b7f4f569f6f96ec893605a078fe900d5de291dea8edfdfb0af80bc174c7ce6
3. Unichain AuctionOpened: 0x36d7bb201fb8e4b1c596c11cd0b421ae64205427f0d9883ff73b2ee349ac8d30
4. Unichain BidPlaced ×3: 0xc98f5363843efe47c8205194896647e9274081c0f1a302133f29fe233f6faec1, 0x94bed352f7ab5932ca98dd8fae9a558cbcfe9a556a8e2bf398552964564e951e, 0x7e1f2bfbd5e0a60d9a6ba1458dafea6971b0ac48d159fa42ebf09a55d8eb6a7d
5. Unichain AuctionSettled: 0x1f1873769c808b60d7ff48e781d54c59629702037cc91d43053b388908d313ac
6. Base settlement reverts on `vault.pay` (vault was drained before the run); position stays Pending
7. Unichain SolverSlashed: 0x3b5b38d2b38f09b97a5a17650990ca0ad29f651d4a3e2473108d84f567887690 (same tx emits `AuctionFailed(reason 2)`)
8. Base FallbackEnabled: 0x0f92f8d4dd9f2c3d769ab7d9d7ba93d1c894cf78ab34f8b235f9cfd9f7bf30ee
9. Base Liquidated: 0x8e73c8265b4f16247b176007b3bf838d614f1fdf411d0047386e9fc21469ff18
```

**Rules:**

- Every hash must be a successful transaction.
- Every hash must exist on the chain's explorer.
- Do not paste a hash from a local Anvil run.
- Do not include a hash that does not show the event you claim.

### 2.7 ECC latency

Use the measured numbers. Draft:

```markdown
Method: 13 live runs on Base Sepolia, Unichain Sepolia, and Reactive Lasna. On-chain numbers use
block timestamps; client-observed numbers use the script's first observation. Coordination
excludes the 60-second bidding window. p95 with n=13 is the maximum observed value.

Auction open (Base PositionUnhealthy → Unichain AuctionOpened):
  on-chain p50 2.0s, p95 3.0s
  client p50 5.3s, p95 11.0s

Close → settled (Unichain AuctionSettled → Base PositionSettled):
  on-chain p50 1.0s, p95 2.0s
  client p50 8.4s, p95 14.0s

Confirmation (Base PositionSettled → Unichain SettlementConfirmed):
  on-chain p50 2.0s, p95 4.0s
  client p50 0.0s, p95 6.5s

Coordination total, excluding bidding:
  on-chain p50 5.0s, p95 8.0s
  client p50 14.8s, p95 21.7s

Raw data: results/latency.csv (15 rows: 13 confirmed, 1 fallback, 1 slash); the thirteen confirmed
runs feed the on-chain percentiles, the twelve that recorded client timings feed the client columns.
```

These are the generated values; `docs/RESULTS.md` and the dashboard's percentile card are produced from the same CSV by `scripts/latency-summary.py`. If a later run is worse, publish the real value. Judges reward honesty.

### 2.8 First time building with Reactive?

Answer honestly. Template if yes:

```markdown
Yes. This was our first Reactive Omni build. The hardest part was the callback payload: the
proxy replaces the first argument's 160-bit address field with the reactive contract's address,
so the first argument must be an address and the destination must authenticate both the
callback proxy and the sender. We built a local mock system and callback proxy to test the
exact auth path before spending testnet gas. We also learned to keep the reactive contract
funded: any debt blocks execution.
```

If no, mention prior work and what was new.

### 2.9 Hardest part

```markdown
The cross-chain state machine. The auction must open before a local liquidator can seize the
position, and the settlement must be triggered by an outcome on another chain. We solved the
front-running problem at the market level with an `auctionPending` grace period, and the
liveness problem with a bonded solver, a confirmation hop, a CRON timeout, and a permissionless
local fallback. The callback payload's first-160-bits overwrite was the most common source of
bugs; we added a regression test for it.
```

### 2.10 How did you hear about the hackathon?

Honest answer. Do not overthink.

### 2.11 Links

- GitHub repo.
- Live demo.
- Judge replay.
- Video.
- `deployments.json`.
- `results/latency.csv`.
- `JUDGES.md`.
- `docs/THREAT_MODEL.md`.
- `docs/LIMITATIONS.md`.

---

## 3. README structure

The README is the judge's first stop. Keep it under 250 lines. Link, don't duplicate.

```markdown
# Bidline

**Liquidations become global auctions. Borrowers keep the upside.**

Reactive Omni Buildathon · Every Second Counts

[Live demo] · [Judge in 2 minutes] · [3-min video] · [Contracts] · [Results] · [Limitations]

## Judge in 2 minutes

1. Open the demo.
2. Click "Replay latest auction" (no wallet).
3. Watch Base → Lasna → Unichain → Base → Unichain.
4. See the borrower surplus: $277.
5. Check the tx hashes and the latency table.
6. Toggle the fallback and slash scenarios.

## The problem

Local liquidation is a race. The fastest bot wins, not the best valuation. The borrower loses
the upside. Cross-chain capital cannot compete without bridging.

## The solution

Bidline opens a global auction before seizure. Reactive coordinates three chains. A bonded
solver settles on Base. The borrower keeps the surplus.

## Why Reactive

- Event-driven detection; no keeper server.
- ~1s finality; the auction opens inside the grace period.
- Cross-chain settlement and confirmation.
- A deterministic state machine, not a hot key.
- A liveness fallback if a callback fails.

## Architecture

[Mermaid diagram]
[Link to docs/ARCHITECTURE.md]

## Results

[13 success runs + 1 fallback + 1 slash, p50/p95 table, screenshots, links to results/latency.csv]

## Contracts

[Table of addresses, chain IDs, explorers, Sourcify links]

## Tests

[Number of tests, invariants, commands, coverage]

## Limitations

- Reference lending market, not a live Morpho/Aave position.
- One bonded solver; the registry is roadmap.
- Testnet only; no audit.
- Owner-set mock oracle; production needs Chainlink/Pyth.
- Borrower surplus paid on Unichain; CCTP is phase 2.
- EOA-only recipients for borrower surplus, winner collateral, solver payment, and treasury; smart accounts need pull-based claims.
- Base settlement and Unichain confirmation are two phases; the boundary race is disclosed and bounded by the timeout.
- `auctionPending` requires a market-native hook or a Bidline vault.

## Run it yourself

[Clone, install, test, deploy, run the live script]

## License

MIT
```

### 3.1 The first screen

The first screen must contain:

- The name.
- The one-line pitch.
- The demo link.
- The video link.
- The phrase "Judge in 2 minutes."
- The `$277` number.

A judge who reads only the first screen should understand the project.

---

## 4. JUDGES.md

One page. Every claim linked.

```markdown
# Judge in 2 minutes

## What to click
1. Demo: [link]
2. Replay: [link]
3. Video: [link]

## The claim
A local liquidation pays the borrower $0. Bidline pays the borrower $277.

## The proof
| Hop | Chain | Tx |
|---|---|---|
| PositionUnhealthy | Base | 0x8af01173fc882fcc0c603c02d9e1aa2ff5ca2c6077e5ccf03065bfaa3378b404 |
| react → openAuction | Lasna | 0xaf55405b56acc6112a5ec5986d933f6953cf53fc5fc6996cf805982084613001 |
| AuctionOpened | Unichain | 0x346c25049412109feee4116e16344df0b75ee98e9db2521edf5323f560241fd0 |
| BidPlaced ×3 | Unichain | 0x6e5e673e… (2,400) · 0x506e109f… (2,500) · 0xc2a37d5e… (2,600), full hashes below |
| AuctionSettled | Unichain | 0x81848df447470785c742486747384c374e4f50a60585cf9f6fa6290d0b28eec3 |
| PositionSettled | Base | 0x31677d368659893426b63f5c1ebeeb18198fec6920e2400c747c11323ad6ca89 |
| SettlementConfirmed | Unichain | 0x16dda315527f5374e2059bfd46507bdd9d308ab10a1a794142d2a0623707c794 |

## The numbers
| Metric | Value |
|---|---:|
| Auction open p50 | 2.0s |
| Close → settled p50 | 1.0s |
| Confirmation p50 | 2.0s |
| Coordination p50 | 5.0s |
| Borrower surplus | $277 |
| Winner profit | $100 |
| Solver fee | $13 |
| Protocol penalty | $110 |

## The safety
- Failed auction → local liquidation.
- Solver timeout → bond slashed, winner refunded, borrower compensated.
- 13 success runs + 1 fallback run + 1 slash run.

## The limits
- Reference market, testnet, one bonded solver.
- Owner-set mock oracle; not audited.
- EOA-only recipients in the MVP; no smart accounts.
- Cross-chain settle/confirm race, bounded by the 90s demo timeout and disclosed.
```

Replace the numbers with the measured values.

---

## 5. Supporting docs

### 5.1 `docs/ARCHITECTURE.md`

- System diagram.
- Contract map.
- Success, fallback, and slash sequences.
- State machines.
- Subscriptions and callback payloads.
- Trust boundaries.
- Latency budget.

### 5.2 `docs/THREAT_MODEL.md`

- Actors and assets.
- Attack table with mitigations.
- Invariants.
- Owner powers.
- Known race conditions.
- Audit checklist.

### 5.3 `docs/LIMITATIONS.md`

- Mock market.
- One solver.
- Testnet.
- No audit.
- Owner-set oracle.
- Surplus chain.
- Hook adoption.
- EOA-only recipients.
- Cross-chain race.
- Callback liveness.

### 5.4 `docs/RESULTS.md`

- Generated from `results/latency.csv`.
- p50/p95.
- Per-run table.
- Fallback.
- Method.

### 5.5 `docs/CONTRACTS.md`, `docs/TESTING.md`, `docs/DEPLOYMENT.md`

Public-facing versions of the internal docs. Remove wallet secrets, internal TODOs, and team notes.

---

## 6. Social and outreach

### 6.1 X

One post with the GIF and the demo link. Tag `@0xReactive`. Use `#ReactiveOmni` and `#Buildathon`.

```text
Liquidations should not be a race.

Bidline opens a cross-chain auction in ~2s on @0xReactive, lets capital bid from Unichain,
and returns the surplus to the borrower.

Demo: 1 WETH liquidated. Local bot: borrower gets $0.
Bidline: borrower gets $277.

[gif]
[demo link]
```

### 6.2 Telegram

One post in the Reactive dev group. Ask for feedback, not votes.

### 6.3 DoraHacks comments

Post a short "Judge in 2 minutes" comment with the replay link. Respond to every comment within an hour during the submission window.

### 6.4 Do not

- Spam multiple channels with the same message.
- Ask for votes.
- Overclaim production readiness.
- Argue with competitors.
- Post a broken link.

---

## 7. Timing

| Time (UTC) | Action |
|---|---|
| Dec 5, 09:00 | Freeze code; final test run |
| Dec 5, 09:30 | Generate `RESULTS.md` from the CSV |
| Dec 5, 10:00 | Record the video; upload; embed |
| Dec 5, 10:30 | Fill the DoraHacks form |
| Dec 5, 11:00 | Check every link from a logged-out browser |
| Dec 5, 12:00 | **Submit** |
| Dec 5, 12:00–18:00 | Buffer: fix broken links, answer comments |
| Dec 5, 18:00 | Final confirmation screenshot |
| Dec 5, 20:00 | Deadline |

Do not add features after 09:00. Do not change contracts after submission. The tx hashes must remain valid.

---

## 8. Final checklist

State on 4 December 2026. Ticked items were verified in this checkout; the unticked
ones are the remaining work.

### Repo

- [ ] Public GitHub repo — the tree is committed (30 commits) but nothing is pushed yet.
- [x] MIT license (`LICENSE`).
- [x] `README.md` with the first-screen pitch, the `$277` claim and five screenshots.
- [ ] `JUDGES.md` one-pager — §4 below is ready to save once the repo and demo URLs exist.
- [x] `docs/01_ARCHITECTURE.md`.
- [x] `docs/10_RISK_AND_SECURITY.md` (threat model, owner powers, races).
- [x] Limitations, in the README and `docs/00_SCOPE.md`.
- [x] `docs/RESULTS.md`.
- [x] `deployments.json`.
- [x] `results/latency.csv`.
- [x] `results/runs/*.json`, 15 runs.
- [x] No `.env`, private keys or secrets tracked.
- [x] `forge build` and `forge test` pass (98 tests).
- [x] `npm run build` in `dashboard/` passes (7 static routes).

### Contracts

- [x] Deployed on Base Sepolia, Unichain Sepolia and Reactive Lasna.
- [x] `_CALLBACK_SENDER` is the Reactive coordinator on both callback contracts.
- [x] Vault market is the market; auction and Reactive config match `deployments.json`.
- [x] Solver bond registered.
- [ ] Contracts verified on explorers — Sourcify returns 404 for both the market and the
      auction, and the Basescan v1 API is retired. Until verified, link the source files and
      the commit hash instead (`docs/06_DEPLOYMENT.md` §10.2).
- [x] Addresses match `deployments.json`.
- [ ] Source commit matches the deployed bytecode — re-check after the first push.

### Evidence

- [x] 13 success runs (001–016, `016` settled by a bid placed from the dashboard).
- [x] 1 fallback run (002, position 19).
- [x] 1 slash run (003, position 20, `SolverSlashed` 99s after settlement).
- [x] Every hop has a tx hash (`results/runs/*.json`).
- [x] Every tx hash succeeded.
- [x] Latency p50/p95 generated from the CSV (`scripts/latency-summary.py`).
- [x] Value split reconciles to `$2,700` (2,200 debt + 110 penalty + 13 solver + 100 winner + 277 borrower).
- [x] Fallback run shows borrower `$0`.
- [x] Slash run shows the bond split: treasury 4,723 / winner refund 2,600 / borrower 277.
- [x] No local Anvil screenshot presented as testnet.

### Dashboard

- [x] `/judge` works with no wallet and no RPC.
- [x] Timeline shows all hops.
- [x] Surplus counter reaches `$277`.
- [x] Value split sums to `$2,700`.
- [x] Scenario toggle (success / fallback / slash) works.
- [x] Latency table and percentile card work (`n = 13`, client `n = 12`).
- [x] Live bid panel places a real bid on the open auction (run 016,
      tx `0x101352604c07f78e591e254b26eb7807c988194402fa92e54605a42a67218d6a`).
- [ ] Mobile usable — checked at desktop widths only.
- [ ] All links work logged out — re-check after the Vercel deploy.
- [ ] Open Graph image works — `/og-image.svg` ships, not yet previewed on a live URL.

### Video

- [ ] Under 3:00.
- [ ] Captions.
- [ ] Real hashes.
- [ ] Fallback and slash shown.
- [ ] Limitations stated.
- [ ] Embedded in README.
- [ ] Backup downloaded.

`scripts/demo-video.sh` prints the §7 beat sheet with the measured numbers and pauses
between beats, so the take and the narration stay in sync. See §7.1 of `07_DEMO_AND_EVIDENCE.md`.

### Submission

- [x] Track selected: Every Second Counts.
- [x] Name, vision and description written (§2.1–§2.4).
- [x] Addresses and networks filled (§2.5).
- [x] Three loops plus one fallback and one slash filled with real hashes (§2.6).
- [x] Latency method and numbers filled (§2.7).
- [x] First-time answer and hardest part drafted (§2.8–§2.9).
- [ ] How heard filled.
- [ ] Repo, demo and video links filled (§1).
- [x] Disclosures: mock market, one solver, testnet, owner oracle, no audit, EOA recipients,
      cross-chain settle/confirm race (§2.4).
- [ ] Preview checked.
- [ ] Submitted by 12:00 UTC.
- [ ] Confirmation screenshot saved.

---

## 9. Post-submission

- Monitor DoraHacks comments and Telegram.
- Keep the dashboard and RPCs alive through judging.
- Fix broken links immediately; do not change contracts.
- If a judge reports a bug, reproduce it, fix the docs/dashboard if possible, and disclose.
- Do not add features that invalidate the submitted hashes.
- If you have time, add a 60-second "judge walkthrough" video or an FAQ.

---

## 10. Submission gate

The submission is ready when a stranger can:

1. Open the demo.
2. Understand the problem in 15 seconds.
3. Watch the loop without a wallet.
4. See the `$277` surplus.
5. Click every hop to a real explorer.
6. Read the latency method.
7. See the fallback.
8. Read the limitations.
9. Find the repo and the video.

If any step fails, fix it before submitting.
