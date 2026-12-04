# Results

## Summary

Thirteen recorded live runs on Base Sepolia, Unichain Sepolia and Reactive Lasna: twelve
success runs (one of them settled by a bid placed from the judge dashboard), one fallback run and
one slash run. Latencies are per-segment and exclude the 60s bidding window, which is policy rather
than latency.

| Segment | on-chain p50 | on-chain p95 | client p50 | client p95 | n |
|---|---:|---:|---:|---:|---:|
| Auction open (block) | 2.0s | 3.0s | 5.3s | 11.0s | 13 / 12 |
| Close → settled (block) | 1.0s | 2.0s | 8.4s | 14.0s | 13 / 12 |
| Confirmation (block) | 2.0s | 4.0s | 0.0s | 6.5s | 13 / 12 |
| Coordination total (block) | 5.0s | 8.0s | 14.8s | 21.7s | 13 / 12 |

Percentiles use nearest rank. With 13 confirmed runs the on-chain p95 is the 13th value, so it is
the maximum observed. Twelve runs recorded client timings; run 016 does not, because the dashboard bid
extended the deadline (anti-snipe) and the run script exited before it could stamp the closing stages.
That is not a statistical guarantee: it is a sample.

On-chain numbers are wall-clock spans between block timestamps, so Base's 2s blocks are the
granularity floor. Client numbers are the run script's first observation of each stage; a 0.0s
confirmation means the stage was already true when the loop looked, not that the hop took no time.

## Runs

| # | Scenario | Open | Settled | Confirmed | Coordination | Bids | Winning bid | Status |
|---:|---|---:|---:|---:|---:|---:|---:|---|
| 001 | success | 2.0s | 1.0s | 3.0s | 6.0s | 3 | 2,600 | confirmed |
| 002 | fallback | 38.0s | — | — | 38.0s | 0 | — | fallback |
| 003 | slash | 3.0s | — | — | 3.0s | 3 | 2,600 | slashed |
| 004 | success | 1.0s | 1.0s | 2.0s | 4.0s | 3 | 2,600 | confirmed |
| 005 | success | 2.0s | 1.0s | 2.0s | 5.0s | 3 | 2,600 | confirmed |
| 006 | success | 2.0s | 1.0s | 2.0s | 5.0s | 3 | 2,600 | confirmed |
| 007 | success | 1.0s | 1.0s | 2.0s | 4.0s | 3 | 2,600 | confirmed |
| 008 | success | 3.0s | 1.0s | 2.0s | 6.0s | 3 | 2,600 | confirmed |
| 009 | success | 2.0s | 1.0s | 2.0s | 5.0s | 3 | 2,600 | confirmed |
| 010 | success | 3.0s | 1.0s | 2.0s | 6.0s | 3 | 2,600 | confirmed |
| 011 | success | 2.0s | 1.0s | 2.0s | 5.0s | 3 | 2,600 | confirmed |
| 012 | success | 3.0s | 2.0s | 3.0s | 8.0s | 3 | 2,600 | confirmed |
| 013 | success | 3.0s | 1.0s | 2.0s | 6.0s | 3 | 2,600 | confirmed |
| 014 | success | 3.0s | 1.0s | 4.0s | 8.0s | 3 | 2,600 | confirmed |
| 016 | success (dashboard bid) | 2.0s | 1.0s | 2.0s | 5.0s | 4 | 2,700 | confirmed |

Raw data: `results/latency.csv` (one row per run) and `results/runs/<id>.json` (every event
with tx hash, block, block timestamp and explorer link). `results/timings/<id>.json` keeps the
client observations the recorder consumed.

## Method

- Every number is derived from chain data by `scripts/record-run.py`; nothing is hand-entered.
- Latency window: `PositionUnhealthy` on Base → `AuctionOpened` on Unichain → `AuctionSettled`
  on Unichain → `PositionSettled` on Base → `SettlementConfirmed` on Unichain.
- Coordination = open + settle + confirm. The bidding window (60s policy) is excluded.
- A run is driven end to end by `scripts/new-position.sh` + `scripts/run-success.sh`
  (`scripts/run-fallback.sh` for the empty-book failure, `scripts/run-slash.sh` for the settlement timeout).
- `scripts/latency-summary.py` writes `dashboard/data/latency-summary.json`, the percentile card the judge
  dashboard renders; `record-run.py` runs it after every recorded run.

## Run 001 detail

- Base market `0xde2d3175a01c70a7b28c856b64467bf0022eae08`, Unichain auction
  `0xea3582ec1b7f43daf91d4850bb33d56b50edc25e`, Lasna coordinator
  `0xc6dFd5ad02d877582A4c81840Ab4E944c608021a`.
- Position: 1 WETH collateral, 2,200 USDC debt, oracle dropped to $2,700.
- Bids: 2,400 / 2,500 / 2,600 USDC; winner paid 2,600.
- Split: solver 2,323 (debt 2,200 + penalty 110 + fee 13), borrower 277, winner 1 WETH + 100 USDC.
- Hashes: `PositionUnhealthy` `0x8af01173…78b404`, `CallbackRequested` `0xaf55405b…613001`,
  `AuctionOpened` `0x346c2504…241fd0`, three `BidPlaced`, `AuctionSettled` `0x81848df4…28eec3`,
  `PositionSettled` `0x31677d36…d6ca89`, `SettlementConfirmed` `0x16dda315…07c794`.

## Run 002 (fallback)

- The auction is opened by the coordinator and closes with an empty book, because the
  contract rejects any bid below the reserve. `AuctionFailed(reason=0, "no bid")` follows,
  the coordinator requests `fallbackLiquidate` on Base, and a local bot liquidates at
  debt + penalty (2,310 USDC) for the 1 WETH collateral.
- The 38s open is not a protocol hop: the coordinator's Lasna requests were delivered with a
  backlog, which is why this run's open is far above the success-run p95. The fallback path
  itself (fail → fallback flag → liquidation) completed within one block of the flag.
- Local liquidator profit: 390 USDC (2,700 collateral value − 2,310 cost), borrower surplus 0.

## Run 003 (slash)

- Settlement timed out on purpose: the solver vault was emptied before the auction closed, so Base
  `settleAuction` reverted on `vault.pay` and the position stayed `Pending`.
- After the auction's 90s settlement timeout the coordinator slashed the bond: 4,723 USDC to the
  treasury, 2,600 USDC refunded to the winning bidder, 277 USDC compensation to the borrower. The
  market then enabled fallback and a local bot liquidated the position.
- Observed: 99s from `AuctionSettled` to `SolverSlashed` (90s policy + cron granularity), 14s from
  `FallbackEnabled` to `Liquidated`.
- The vault was refunded and the solver re-bonded afterwards, so the deployment continues to settle
  normally (run 012).

## Run 016 (bid placed from the dashboard)

- A judge-style user loaded position 26 in the judge dashboard's live bid panel, connected an injected
  wallet, and placed a **real 2,700 USDC bid** on the open Unichain auction:
  `BidPlaced(bidder, 2,700)` tx `0x101352604c07f78e591e254b26eb7807c988194402fa92e54605a42a67218d6a`.
- The bid arrived inside the anti-snipe window, so the auction extended its deadline by 30s. The run
  script had already read the original deadline and its `close` reverted with `AuctionNotExpired`; the
  auction was closed manually after the new deadline, then settled and confirmed as usual.
- Winner: bidder 1 at 2,700. Split: solver 2,323.5, borrower 376.5, winner profit 0 (paid 2,700 for
  2,700 collateral value). `results/runs/016.json` has every hash:
  `SolverSlashed` does not appear; the sequence is unhealthy → react → open → four bids → settled →
  position settled → confirmed.
- This is the only recorded run without client timings: the script exited on `AuctionNotExpired` before
  stamping t3–t5, so its row is on-chain only and the client percentiles use the other twelve runs.

## Reliability notes from the campaign

- The coordinator must be funded: when its Lasna REACT balance fell below the cost of
  `react()`, callbacks stopped silently and positions stalled in `Pending`. `coverDebt()` and
  a balance check before each run avoided it afterwards; testnet REACT comes from the
  Reactive faucet (`0x2afaFD298b23b62760711756088F75B7409f5967` on Base Sepolia, 1 ETH → 100 lREACT).
- Two runs were discarded rather than recorded because the coordinator missed events while
  unfunded (`007`'s first attempt, `008`'s first attempt). Their positions were cleared through
  the market's grace-period liquidation path, not counted as evidence.
- A below-reserve bid is not a valid fallback trigger; only an empty book is. `dashboard/data/runs/002.json`
  now reflects that real sequence instead of the earlier reference fixture.
- The live bid panel reads through the public RPCs, which intermittently drop requests; the panel retries a
  read three times, mirroring the run scripts.
