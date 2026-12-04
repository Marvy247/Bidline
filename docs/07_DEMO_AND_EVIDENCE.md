# 07 — Demo, Evidence, and Video

**Purpose:** turn a working protocol into undeniable proof. The demo is not a screen recording of logs; it is a three-minute argument with a villain, a hero, a scoreboard, and a receipt for every claim.

---

## 1. The story

**Villain:** the local liquidation race. A bot repays the debt, seizes the collateral, and keeps the upside. The borrower gets nothing. Capital on another chain cannot compete.

**Hero:** the borrower. Bidline opens a global auction before seizure, lets cross-chain capital bid, and returns the surplus.

**Scoreboard:** the value split. Local: borrower `$0`, winner `$390`. Bidline: borrower `$277`, winner `$100`, solver `$13`, protocol `$110`.

**Proof:** three captured scenarios — success, fallback and slash — each seven or fewer real transactions across three chains, with block timestamps and a latency table built from ten measured runs.

---

## 2. Canonical scenario

| Item | Value |
|---|---:|
| Collateral | `1 WETH` |
| Price at open | `$3,000` |
| Debt | `2,200 USDC` |
| Liquidation threshold | `80%` |
| Health at open | `1.0909` |
| Price after drop | `$2,700` |
| Health after drop | `0.9818` |
| Penalty | `110 USDC` |
| Solver fee | `0.5%` |
| Reserve | `2,321.608041 USDC` |
| Bids | `2,400`, `2,500`, `2,600` |
| Winner | Bidder 3 |
| Winning bid | `2,600 USDC` |
| Solver fee | `13 USDC` |
| Borrower surplus | `277 USDC` |
| Winner profit | `100 USDC` |
| Local winner profit | `390 USDC` |
| Local borrower surplus | `0` |

At close, the auction holds the winner's `2,600` in escrow. At confirmation, it pays `2,323` to the solver and `277` to the borrower. The winner receives `1 WETH` on Base. The solver's Base vault paid `2,310`; its net is `13`.

---

## 3. Success run runbook

### 3.1 Preconditions

- A fresh position ID with `1 WETH` collateral and `2,200 USDC` debt.
- Oracle at `$3,000`, fresh.
- Solver vault funded with at least `5,000 USDC`.
- Solver bond at least `5,000 USDC`.
- Three bidders with at least `3,000 USDC` each on Unichain.
- Base market and Unichain auction callback balances at least `0.05 ETH`.
- Reactive balance at least `1 REACT`, debt `0`.
- Dashboard open in live mode; judge fixture ready.

### 3.2 Steps

| # | Action | Where | Record |
|---:|---|---|---|
| 1 | Confirm position healthy | Base | `positions(id)` state `Healthy` |
| 2 | Set oracle to `$2,700` | Base | `PriceUpdated` tx |
| 3 | Call `checkHealth(id)` | Base | `PositionUnhealthy` tx, `t0` |
| 4 | Wait for `react()` | Lasna | `CallbackRequested` tx, `t1` |
| 5 | Wait for `AuctionOpened` | Unichain | tx, `t2`, reserve, deadline |
| 6 | Bid `2,400` | Unichain | `BidPlaced` tx |
| 7 | Bid `2,500` | Unichain | `BidPlaced` tx |
| 8 | Bid `2,600` | Unichain | `BidPlaced` tx |
| 9 | Wait for deadline; `close` | Unichain | `AuctionSettled` tx, `t3` |
| 10 | Wait for `PositionSettled` | Base | tx, `t4` |
| 11 | Wait for `SettlementConfirmed` | Unichain | tx, `t5` |
| 12 | Verify balances | All | Value split |
| 13 | Export run JSON and CSV | Local | `results/` |

### 3.3 What the camera shows

- Step 2: the oracle price drops; the health gauge turns amber.
- Step 3: the position card flips to `PENDING`; the timeline pulses from Base.
- Step 4: the Lasna node lights up; the callback request appears.
- Step 5: the Unichain auction panel opens; the reserve appears.
- Steps 6–8: three bids climb; the borrower surplus preview rises from `$0` to `$277`.
- Step 9: the countdown hits zero; `AuctionSettled`.
- Step 10: Base settlement; collateral moves to the winner.
- Step 11: the surplus counter animates to `$277`; the solver fee and winner profit appear.
- Step 12: the value split bar reconciles to `$2,700`.

---

## 4. Fallback run runbook

### 4.1 Scenario

A second position with the same terms. No bids, or one bid below the reserve. The auction fails; Reactive unlocks local liquidation; the local bot liquidates.

### 4.2 Steps

| # | Action | Event |
|---:|---|---|
| 1 | Create position 2 | `PositionOpened` |
| 2 | Drop oracle to `$2,700` | `PriceUpdated` |
| 3 | `checkHealth(2)` | `PositionUnhealthy` |
| 4 | Wait for `AuctionOpened` | `AuctionOpened` |
| 5 | No bids | — |
| 6 | `close(auctionId)` after deadline | `AuctionFailed(reason=0)` |
| 7 | Reactive fallback | `FallbackEnabled` |
| 8 | Local bot `liquidate(2)` | `Liquidated` |
| 9 | Verify | Borrower `$0`; bot profit `$390` |

### 4.3 Why this shot matters

It answers the judge's first safety question before they ask: "What if no one bids?" The answer is: the protocol falls back to the status quo. The borrower is never worse off than local liquidation. The auction is optional upside.

### 4.4 Slash run runbook (captured as run 003)

This is the strongest safety proof and is captured, not optional.

Trigger: settle an auction while the solver's Base vault is unfunded, so `settleAuction`
reverts on `vault.pay` and the position stays `Pending`.

| # | Action | Event |
|---:|---|---|
| 1 | Drain `SolverVault` past `minBalance` | `Withdrawn` |
| 2 | `checkHealth(id)`; open, bid, close as in §3 | `AuctionOpened`, `AuctionSettled` |
| 3 | Base settlement reverts on `vault.pay`; position stays `Pending` | — |
| 4 | After `settlementTimeout` (90s demo) | `SolverSlashed` |
| 5 | Bond split: treasury `4,723`, winner refund `2,600`, borrower `277` | — |
| 6 | `AuctionFailed(reason=2)` → `FallbackEnabled` | Base flag |
| 7 | Local bot `liquidate(id)` | `Liquidated` |
| 8 | Restore vault and re-bond the solver | `registered` again |

Observed on run 003: 99s from `AuctionSettled` to `SolverSlashed` (90s policy plus cron
granularity) and 14s from `FallbackEnabled` to `Liquidated`. Evidence lives in
`results/runs/003.json` and is replayed by the judge dashboard's slash toggle.

Without the deliberate drain the run is unreachable: a funded solver settles in ~2s, which is
exactly why the timeout exists as a backstop rather than a routine path.

---

## 5. Latency methodology

### 5.1 Timestamps

| Symbol | Event | Chain | Source |
|---|---|---|---|
| `t0` | `PositionUnhealthy` | Base | Block timestamp of the tx |
| `t1` | `react()` with `openAuction` | Lasna | Block timestamp |
| `t2` | `AuctionOpened` | Unichain | Block timestamp |
| `t3` | `AuctionSettled` | Unichain | Block timestamp |
| `t4` | `PositionSettled` | Base | Block timestamp |
| `t5` | `SettlementConfirmed` | Unichain | Block timestamp |

### 5.2 Metrics

```text
open         = t2 - t0
settle       = t4 - t3
confirm      = t5 - t4
coordination = open + settle + confirm
auction      = t3 - t2   (policy, not latency)
```

Report `coordination` excluding the bidding window. Report the auction duration separately.

### 5.3 On-chain vs client

- **On-chain:** block timestamps. Base has 1-second granularity despite 200ms blocks; Unichain and Lasna are ~1s. This is the conservative, verifiable number.
- **Client-observed:** `Date.now()` in the script when the event is first seen. This includes polling and RPC latency. Label it separately; do not mix it with block timestamps.
- **User-perceived:** the dashboard's animation time is not a latency measurement. Do not report it.

### 5.4 Percentiles

Use the nearest-rank method:

```text
sorted = sort(values)
p50 = sorted[ceil(0.50 * n) - 1]
p95 = sorted[ceil(0.95 * n) - 1]
```

With 13 runs, p95 is the 13th value (the max). State that explicitly: "p95 with n=13 is the
maximum observed value." Do not imply statistical confidence beyond the sample.

`scripts/latency-summary.py` implements this over the thirteen `confirmed` rows and writes
`dashboard/data/latency-summary.json`; `record-run.py` calls it after every run, so the judge
dashboard's percentile card and `docs/RESULTS.md` never disagree. Current values (n = 13, client
percentiles over the 12 runs that recorded client timings): open 2.0/3.0s, close → settled
1.0/2.0s, confirmation 2.0/4.0s, coordination 5.0/8.0s on-chain; client coordination
14.8/21.7s.

### 5.5 What not to do

- Do not measure from the script's start time; measure from the on-chain event.
- Do not include the 60-second bidding window in coordination.
- Do not round a 2.6s measurement down to 2s.
- Do not use the fastest run as the headline; use p50 and disclose p95.
- Do not claim sub-second latency if the block timestamps cannot support it.

---

## 6. Results schema

### 6.1 `results/latency.csv`

```csv
run_id,scenario,position_id,auction_id,t0_base_unhealthy,t1_lasna_react,t2_uni_open,t3_uni_settled,t4_base_settled,t5_uni_confirmed,open_ms,settle_ms,confirm_ms,coordination_ms,auction_duration_ms,bid_count,winning_bid_usdc,borrower_surplus_usdc,winner_profit_usdc,status,client_open_ms,client_settle_ms,client_confirm_ms,client_coordination_ms,slash_ms,liquidated_ms
001,success,3,0xb626...,1796322314,1796322313,1796322316,1796322382,1796322383,1796322386,2000,1000,3000,6000,66000,3,2600.000000,277.000000,100.000000,confirmed,5312,8688,7,14007,,
002,fallback,4,0x...,1760000100,1760000101,1760000102,1760000162,,,,38000,,,38000,0,0,0,0,fallback,90000,,,,,
003,slash,5,0x...,1760000200,1760000201,1760000203,1760000263,,,,3000,,,3000,60000,3,2600.000000,277.000000,0.000000,slashed,12000,,,,99000,14000
```

Rules:

- One row per run; the live file holds twelve rows, of which ten `confirmed` runs feed the percentiles and the
  `fallback`/`slashed` rows are kept as evidence.
- `t*` are Unix seconds from block timestamps.
- `*_ms` are computed as `(t_b - t_a) * 1000`.
- `client_*_ms` are the run script's first observation of each stage, kept separate from block timestamps.
- `bid_count` is the number of `BidPlaced` events.
- `status` is `confirmed`, `fallback`, or `slashed`.
- `slash_ms` is `SolverSlashed - AuctionSettled`; `liquidated_ms` is `Liquidated - FallbackEnabled`.
- Empty cells for hops that did not happen.

### 6.2 `results/runs/<id>.json`

Use the schema in [`04_FRONTEND.md`](04_FRONTEND.md) §4. Include:

- Every event with chain, tx hash, block, timestamp, args.
- Every bid.
- The value split.
- The latency object.
- The fallback/slash object if applicable.
- Explorer URLs.

### 6.3 `docs/RESULTS.md`

Generate from the CSV. Template:

```markdown
# Results

## Summary

| Metric | p50 | p95 | n |
|---|---:|---:|---:|
| Auction open | 2.1s | 2.8s | 10 |
| Close → settled | 1.9s | 2.7s | 10 |
| Confirmation | 1.8s | 2.6s | 10 |
| Coordination (excl. bidding) | 5.8s | 7.4s | 10 |

## Runs

| # | Scenario | Open | Settled | Confirmed | Coordination | Winner | Surplus | Status |
|---:|---|---:|---:|---:|---:|---|---:|---|
| 001 | success | 2.1s | 1.9s | 1.8s | 5.8s | 0x... | $277 | confirmed |
...

## Method

- Block timestamps; Base 1s granularity.
- Coordination = open + settle + confirm; excludes the 60s bidding window.
- p95 with n=10 is the maximum observed value.
- Raw data: `results/latency.csv`.

## Fallback

- Run 011: no bids; `AuctionFailed(0)`; `FallbackEnabled`; `Liquidated`.
- Borrower surplus: $0. Local liquidator profit: $390.
```

Replace every number with the generated data. Never hand-edit.

---

## 7. Video script (2:45 target, 3:00 max)

### 0:00–0:15 — The villain

**Visual:** a health factor gauge drops below 1.00. A local bot seizes the collateral. The borrower's surplus counter stays at `$0`.

**Voiceover:**
> "When your loan is liquidated, you lose the upside. A local bot repays your debt, takes your collateral, and keeps the difference. If your capital is on another chain, you cannot even compete. That is not a market. It is a race."

### 0:15–0:35 — The idea

**Visual:** the Bidline logo; three chain nodes animate Base → Lasna → Unichain.

**Voiceover:**
> "Bidline turns liquidation into a global auction. Reactive opens it in about two seconds, bidders compete from another chain, and the borrower keeps the surplus."

### 0:35–1:30 — The live run

**Visual:** the dashboard. Base event; Lasna react; Unichain auction opens; three bids climb; countdown; close; Base settlement; Unichain confirmation.

**Voiceover:**
> "Here is a real position on Base: one WETH, 2,200 USDC of debt. The oracle drops. Health factor 0.98. Watch the timeline. Base emits the unhealthy event. Reactive requests the auction on Unichain. The auction opens with a reserve of 2,321 dollars. Three bidders compete: 2,400, 2,500, 2,600. The auction closes. The solver repays the debt on Base. The winner receives the collateral. The borrower receives 277 dollars — the surplus a local bot would have taken."

### 1:30–1:55 — The scoreboard

**Visual:** the value-split bar animates: debt 2,200, penalty 110, solver 13, borrower 277, winner 100. A toggle shows local liquidation: borrower 0, winner 390.

**Voiceover:**
> "The winner still makes 100 dollars. The solver earns 13. The protocol gets the same 110-dollar penalty. The borrower keeps 277. Local liquidation would have paid the borrower zero."

### 1:55–2:20 — The proof

**Visual:** three explorer tabs: Base, Lasna, Unichain. Then the settlement triplet. The latency table.

**Voiceover:**
> "Every hop is a real transaction. Here are the hashes: Base origin, Lasna react, Unichain open, Unichain close, Base settlement, Unichain confirmation. The auction opened in 2.0 seconds. Full coordination took 5.0 seconds, excluding the 60-second bidding window. These are block timestamps, not marketing numbers."

### 2:20–2:35 — The safety

**Visual:** the fallback run: `AuctionFailed` → `FallbackEnabled` → `Liquidated`, then the slash run: `SolverSlashed` → `AuctionFailed(2)` → `FallbackEnabled` → `Liquidated`.

**Voiceover:**
> "If no bid clears the reserve, the auction fails and the market falls back to local liquidation. The borrower is never worse off. And if the solver cannot settle, the auction's 90-second timeout fires for real — here is the transaction. The bond is slashed: the winner is refunded, the borrower is compensated, and the rest goes to the treasury. Then the market falls back to local liquidation."

### 2:35–2:50 — The vision

**Visual:** adapter diagram: Morpho, Aave, Bidline Vault; roadmap.

**Voiceover:**
> "Today, Bidline works with a reference lending market. Next: Morpho and Aave adapters, a permissionless solver registry, and surplus delivery on any chain. Liquidations should not be a race. They should be an auction."

### 2:50–3:00 — The call to action

**Visual:** dashboard judge mode; the surplus `$277`; the repo and demo links.

**Voiceover:**
> "Try judge mode. Replay a run, place a bid, check the hashes. Bidline — liquidations become global auctions."

### 7.1 Recording with the script

`scripts/demo-video.sh` prints these beats one at a time, with the exact voiceover
line and a pause for the narrator. The numbers in it are the measured p50 values
from `docs/RESULTS.md`; if a run changes them, change the script and re-record.

```bash
bash scripts/demo-video.sh --plan          # read the beat sheet
bash scripts/demo-video.sh --no-pause      # rehearse once, no waiting
bash scripts/demo-video.sh --serve --open  # build, serve, open each beat
bash scripts/demo-video.sh                 # the take: pause at every beat
```

Start the screen recorder before the first beat and stop it after the last. Pauses
land between beats, so narration can run long or short without desynchronising the
visuals. Every beat is the recorded replay in `/judge`: no wallet, no testnet run,
and a re-take costs nothing.

---

## 8. Shot list

| # | Shot | Source | Duration | Notes |
|---:|---|---|---:|---|
| 1 | Health gauge drops | Dashboard | 5s | Amber, then red |
| 2 | Local bot seizes | Dashboard/local sim | 5s | Borrower `$0` |
| 3 | Three-chain diagram | Static/animated | 5s | Base → Lasna → Unichain |
| 4 | Position card | Dashboard | 5s | 1 WETH, 2,200 USDC |
| 5 | Oracle drop | Dashboard | 3s | $3,000 → $2,700 |
| 6 | Base event | Explorer + dashboard | 5s | `PositionUnhealthy` |
| 7 | Lasna react | Explorer + dashboard | 5s | Callback request |
| 8 | Auction opens | Dashboard | 5s | Reserve |
| 9 | Three bids | Dashboard | 10s | Surplus preview rises |
| 10 | Close | Dashboard | 3s | Countdown zero |
| 11 | Base settlement | Explorer + dashboard | 5s | Collateral moves |
| 12 | Confirmation | Dashboard | 5s | Surplus `$277` |
| 13 | Value split | Dashboard | 8s | Reconciles to $2,700 |
| 14 | Local comparison | Dashboard | 5s | Borrower $0, winner $390 |
| 15 | Proof tabs | Explorers | 10s | Seven hashes |
| 16 | Latency table | Dashboard | 5s | p50/p95 |
| 17 | Fallback run | Dashboard | 10s | Failed → fallback |
| 18 | Bond/slash | Dashboard | 10s | Run 003, real `SolverSlashed` |
| 19 | Roadmap | Static | 5s | Morpho/Aave |
| 20 | CTA | Dashboard | 5s | Judge mode |

---

## 9. Recording checklist

Run `bash scripts/demo-video.sh` for the take; it prints each voiceover line with the
measured numbers and waits for a keypress between beats.

- [ ] 1080p, 30fps, clear voiceover.
- [ ] Captions (YouTube auto-captions are acceptable if corrected).
- [ ] No dead air; every claim has a visual.
- [ ] Real tx hashes; never fake a number.
- [ ] Under 3:00; target 2:45.
- [ ] The surplus counter is visible and legible.
- [ ] The value split sums correctly on screen.
- [ ] The latency numbers match `docs/RESULTS.md`.
- [ ] The fallback run and the slash run are included.
- [ ] The limitation is stated: "reference market, testnet, one bonded solver."
- [ ] The video is uploaded to YouTube (unlisted or public) and embedded in the README.
- [ ] A 10-second GIF of the surplus counter is exported for the DoraHacks thumbnail and X post.
- [ ] The video is downloaded locally as a backup.

---

## 10. Thumbnail and social assets

### 10.1 Thumbnail

- Dark background.
- Large `$277` in green.
- Small line: "The borrower keeps the surplus."
- Three chain dots: Base blue, Lasna purple, Unichain pink.
- Bidline wordmark.

### 10.2 X post

```text
Liquidations should not be a race.

Bidline opens a cross-chain auction in ~2s on @0xReactive, lets capital bid from Unichain, and returns the surplus to the borrower.

Demo: 1 WETH liquidated. Local bot: borrower gets $0.
Bidline: borrower gets $277.

#ReactiveOmni #Buildathon
```

Attach the 10-second GIF and the demo link. Tag `@0xReactive`. One post per channel; no spam.

### 10.3 Telegram

```text
Bidline is live on the Reactive Omni testnet: a cross-chain liquidation auction that returns the surplus to the borrower. 10 measured runs, real tx hashes, a fallback path, and a judge replay that needs no wallet. Feedback welcome — especially on the auction-pending hook and the bonded solver model.
```

---

## 11. Evidence package

| Artifact | Path | Content |
|---|---|---|
| README | `README.md` | Story, judge path, contracts, results, limitations |
| JUDGES | `JUDGES.md` | One page, every claim linked |
| Architecture | `docs/ARCHITECTURE.md` | Diagrams, state machines, subscriptions |
| Results | `docs/RESULTS.md` | 10 runs, p50/p95, fallback + slash |
| Threat model | `docs/THREAT_MODEL.md` | Actors, attacks, mitigations |
| Limitations | `docs/LIMITATIONS.md` | Mock market, solver, testnet, no audit |
| Raw latency | `results/latency.csv` | Every run |
| Run JSON | `results/runs/*.json` | Every event and hash |
| Deployments | `deployments.json` | Every address and explorer link |
| Video | YouTube + README | Under 3 minutes, captions |
| Verification | Sourcify/explorer | Where supported |
| Social | X/Telegram | One post each |

---

## 12. Evidence integrity checks

Before submitting:

- [ ] Every tx hash in the README exists and succeeded.
- [ ] Every explorer link opens from a logged-out browser.
- [ ] Every latency number is derived from the CSV.
- [ ] The value split in the README matches the JSON and the dashboard.
- [ ] The fallback run is a real run, not a mock.
- [ ] The video's numbers match `docs/RESULTS.md`.
- [ ] The contract addresses in the video match `deployments.json`.
- [ ] The repo commit hash in the video/README matches the deployed source.
- [ ] No screenshot shows a local Anvil chain while claiming testnet.
- [ ] The limitations section is visible, not buried.

---

## 13. Demo gate

Before recording:

- [ ] 13 success runs, 1 fallback run and 1 slash run are verified.
- [ ] The judge dashboard's percentile card matches `docs/RESULTS.md`.
- [ ] The dashboard judge mode replays the latest run.
- [ ] The live mode reads all three chains.
- [ ] The value split reconciles.
- [ ] The latency table is generated.
- [ ] The explorer links work.
- [ ] The video script is rehearsed once end to end.
- [ ] The backup video/fixture is ready.

Proceed to [`08_SUBMISSION.md`](08_SUBMISSION.md).
