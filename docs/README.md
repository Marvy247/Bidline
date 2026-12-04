# Bidline — Implementation Documentation

**Liquidations become global auctions. Borrowers keep the upside.**

This directory is the build contract for Bidline, the Every Second Counts entry for the Reactive Omni Buildathon. The strategy document at [`../BIDLINE_STRATEGY.md`](../BIDLINE_STRATEGY.md) explains why Bidline should win. These documents explain exactly what to build, in what order, how to test it, how to deploy it, how to demo it, and how to submit it.

> **Rule:** if this documentation and the strategy report disagree on an implementation detail, this documentation wins. If a change alters the thesis, economics, or track, update the strategy report first and record the decision in [`00_SCOPE.md`](00_SCOPE.md).

---

## 1. Read this first

Bidline inserts an auction between "this loan is unhealthy" and "a local bot seizes it."

1. A position on Base becomes unhealthy.
2. The market marks it `auctionPending` and freezes local liquidation for a grace period.
3. Reactive Lasna sees `PositionUnhealthy` and requests a callback on Unichain.
4. An English auction opens on Unichain with a reserve that preserves the protocol's debt and penalty.
5. Bidders compete with USDC that never had to bridge.
6. A bonded solver, pre-funded on Base, repays the market.
7. The winner receives the collateral on Base.
8. The borrower receives the surplus on Unichain.
9. If anything fails, local liquidation still works.

The demo number: a local bot would capture **$390**. Bidline gives **$100** to the winning bidder, **$13** to the solver, **$110** to the protocol, and **$277** to the borrower.

---

## 2. Canonical constants

Every document uses these values. Do not redefine them locally.

| Item | Value |
|---|---|
| Project name | **Bidline** |
| Tagline | *Liquidations become global auctions. Borrowers keep the upside.* |
| Track | Every Second Counts (ECC) |
| Base Sepolia chain ID | `84532` |
| Unichain Sepolia chain ID | `1301` |
| Reactive Lasna chain ID | `5318007` |
| Reactive system contract | `0x8888888888888888888888888888888888888888` |
| Base callback proxy | `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |
| Unichain callback proxy | `0x775c9B990ADe401060B78D0e98684eEf8d2466C1` |
| CRON emitter | `0x0000000000000000000000000000000000fffFfF` |
| CRON topic0 | `0x04463f7c1651e6b9774d7f85c85bb94654e3c46ca79b0c16fb16d4183307b687` |
| `REACTIVE_IGNORE` | `0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad` |
| Solidity | `0.8.29` |
| USDC decimals | `6` |
| WETH decimals | `18` |
| Basis points | `10_000` |
| Max LTV | `7_500` bps (75%) |
| Liquidation threshold | `8_000` bps (80%) |
| Liquidation penalty | `500` bps (5% of debt) |
| Solver fee | `50` bps (0.5% of winning bid) |
| Minimum bid increment | `1e6` USDC or 1% of highest bid |
| Anti-snipe window | `30` seconds |
| Anti-snipe extension | `30` seconds, max `3` |
| Demo auction duration | `60` seconds |
| Production auction duration | `300` seconds |
| Demo grace period | `300` seconds |
| Production grace period | `1_800` seconds |
| Demo settlement timeout | `90` seconds |
| Production settlement timeout | `600` seconds |
| Solver bond | `5_000e6` USDC |
| Reactive callback gas | `250_000`–`500_000` |
| Minimum callback gas | `100_000` |
| Maximum `react()` gas | `900_000` |

### Demo economics (canonical)

| Item | Value |
|---|---:|
| Collateral | `1 WETH` |
| Oracle price at open | `$3,000` |
| Debt | `2,200 USDC` |
| Oracle price after drop | `$2,700` |
| Collateral value at drop | `2,700 USDC` |
| Health factor | `0.9818` |
| Penalty | `110 USDC` |
| Reserve | `2,321.608041 USDC` |
| Winning bid | `2,600 USDC` |
| Solver fee | `13 USDC` |
| Borrower surplus | `277 USDC` |
| Winner profit | `100 USDC` |
| Local-liquidation winner profit | `390 USDC` |
| Local-liquidation borrower surplus | `0` |

The arithmetic must reconcile everywhere:

```text
bid = debt + penalty + solverFee + borrowerSurplus
2600 = 2200 + 110 + 13 + 277

winnerProfit = collateralValue - bid
100 = 2700 - 2600

solverPayment = debt + penalty + solverFee
2323 = 2200 + 110 + 13

solverNet = solverPayment - (debt + penalty)
13 = 2323 - 2310
```

---

## 3. Document map

Read in this order. Each document has a build gate at the end.

| # | Document | What it decides | Read before |
|---|---|---|---|
| 00 | [`00_SCOPE.md`](00_SCOPE.md) | MVP boundary, non-goals, repo layout, definition of done | Any code |
| 01 | [`01_ARCHITECTURE.md`](01_ARCHITECTURE.md) | System design, state machines, sequence diagrams, trust boundaries | Contract interfaces |
| 02 | [`02_CONTRACTS.md`](02_CONTRACTS.md) | Every contract's storage, functions, events, errors, math, and edge cases | Writing Solidity |
| 03 | [`03_REACTIVE.md`](03_REACTIVE.md) | Subscriptions, topics, callback payloads, `react()` logic, CRON, funding | Writing the coordinator |
| 04 | [`04_FRONTEND.md`](04_FRONTEND.md) | Dashboard, judge mode, live mode, data model, design system | Writing the UI |
| 05 | [`05_TESTING.md`](05_TESTING.md) | Unit, integration, invariant, fuzz, and live tests; acceptance matrix | Merging any contract |
| 06 | [`06_DEPLOYMENT.md`](06_DEPLOYMENT.md) | Address book, deploy order, wiring, funding, verification, runbook | Deploying anything |
| 07 | [`07_DEMO_AND_EVIDENCE.md`](07_DEMO_AND_EVIDENCE.md) | Demo scenario, latency method, result schema, video shot list | Recording evidence |
| 08 | [`08_SUBMISSION.md`](08_SUBMISSION.md) | DoraHacks answers, README, JUDGES, social, final checklist | Submitting |
| 09 | [`09_EXECUTION_PLAN.md`](09_EXECUTION_PLAN.md) | Hour-by-hour plan, gates, cut list, contingencies | Starting work |
| 10 | [`10_RISK_AND_SECURITY.md`](10_RISK_AND_SECURITY.md) | Threat model, attack table, invariants, known limitations | Reviewing funds flow |

---

## 4. Build sequence

Do not skip ahead. The order is chosen to surface integration failures as early as possible.

```text
Phase 0  Scope, repo, wallets, faucets, CI                 2 h
Phase 1  Tokens, oracle, market, solver vault              6 h
Phase 2  Auction contract                                  7 h
Phase 3  Reactive coordinator                              8 h
Phase 4  Local integration loop                            6 h
Phase 5  Deploy and wire to testnets                       5 h
Phase 6  Dashboard                                         8 h
Phase 7  10 live runs + fallback + evidence                5 h
Phase 8  README, video, submission                         7 h
```

Total: ~54 person-hours. The calendar is 48 hours; the plan assumes three people or the solo cut points in [`09_EXECUTION_PLAN.md`](09_EXECUTION_PLAN.md) §3.1.

### Gates

| Gate | Deadline (UTC) | Pass condition |
|---|---|---|
| G0 | Dec 3, 13:00 | `forge build`, `forge test`, `npm run build` pass; three wallets funded |
| G1 | Dec 3, 22:00 | Local integration test opens, bids, settles, confirms, and falls back |
| G2 | Dec 4, 15:00 | First real three-chain loop with explorer links |
| G3 | Dec 4, 23:00 | Dashboard live; judge replay works without a wallet |
| G4 | Dec 5, 03:00 | 10 successful runs + 1 fallback run + 1 slash run recorded |
| G5 | Dec 5, 09:00 | README, JUDGES, video, and docs complete |
| G6 | Dec 5, 12:00 | DoraHacks submission confirmed |

These are the three-person gates. A solo builder uses the compressed targets and cut points in [`09_EXECUTION_PLAN.md`](09_EXECUTION_PLAN.md) §3.1: G1 by Dec 4 14:00, G2 by Dec 4 16:00, dashboard by Dec 5 01:00.

If G2 slips past **Dec 4, 18:00 UTC**, switch to the Bidline Lite path in [`09_EXECUTION_PLAN.md`](09_EXECUTION_PLAN.md). Do not attempt the full build after that point. The 18:00 cutoff applies to solo and team builds.

---

## 5. Definition of done

A submission is done only when all of the following are true:

- [ ] Public GitHub repo with MIT license.
- [ ] Contracts deployed on Base Sepolia, Unichain Sepolia, and Reactive Lasna.
- [ ] The full loop is live: unhealthy → reactive → auction → bid → close → settle → confirm.
- [ ] A failed auction produces `AuctionFailed` and a Base fallback liquidation.
- [ ] 10 successful runs and 1 fallback run recorded with tx hashes; 1 slash run captured.
- [ ] Latency CSV and `docs/RESULTS.md` generated from real data.
- [ ] Dashboard works without a wallet in judge mode and with a wallet in live mode.
- [ ] 50+ focused tests, including the I1–I3 and I9 stateful invariants and the I4 reserve fuzz, pass.
- [ ] Contracts verified where the explorer supports it.
- [ ] README, JUDGES.md, ARCHITECTURE.md, THREAT_MODEL.md, LIMITATIONS.md, RESULTS.md complete.
- [ ] 3-minute video with captions, embedded in the README.
- [ ] DoraHacks submission confirmed by Dec 5, 12:00 UTC.
- [ ] All claims are true, measured, or explicitly labeled as a judgment.

---

## 6. Conventions

### Units

- USDC amounts are `uint256` with 6 decimals. `2_200e6` is 2,200 USDC.
- WETH amounts are `uint256` with 18 decimals. `1e18` is 1 WETH.
- Prices are USDC per whole WETH with 6 decimals. `2_700e6` means $2,700.
- Health factors and percentages are `uint256` with 18 decimals. `1e18` = 100%.
- Time is Unix seconds unless a field is explicitly named `Ms`.
- BPS values are out of `10_000`.

### Naming

- `auctionId = uint256(keccak256(abi.encode(baseChainId, market, positionId)))`.
- `positionId` is a monotonically increasing `uint256` on the market.
- A position has one active auction. A resolved position never re-auctions.
- The solver is singular in the MVP. The data model supports a registry later.
- "Settlement" means the Base market has cleared the debt and moved collateral.
- "Confirmation" means the Unichain auction has paid the solver and borrower and unlocked the bond.

### Address placeholders

Use these placeholders in docs and code until deployment:

```text
{{BASE_MARKET}}
{{BASE_ORACLE}}
{{BASE_WETH}}
{{BASE_USDC}}
{{BASE_VAULT}}
{{UNI_AUCTION}}
{{UNI_USDC}}
{{REACTIVE}}
{{SOLVER}}
{{BORROWER}}
{{BIDDER_1}}
{{BIDDER_2}}
{{BIDDER_3}}
{{TREASURY}}
```

`deployments.json` is the only file that holds real addresses. The frontend imports it; scripts read it; docs link to it.

---

## 7. Key implementation refinements

The strategy report is the thesis. These are deliberate refinements made while designing the build. They must be reflected in the README and video.

1. **Payouts happen at confirmation, not at close.**
   At `close`, the winner's bid stays escrowed. The solver payment and borrower surplus are released only after Base emits `PositionSettled` and Reactive calls `confirmSettlement` on Unichain. This makes the confirmation hop load-bearing and prevents a solver from taking the payment without settling. The economic split is unchanged.

2. **The coordinator has five event subscriptions plus CRON.**
   The strategy counted four economic subscriptions. The implementation adds `AuctionOpened` so the coordinator can track the real deadline without trusting its own clock. It adds no economic hop. Total: `PositionUnhealthy`, `AuctionOpened`, `AuctionSettled`, `AuctionFailed`, `PositionSettled`, plus CRON.

3. **`AuctionFailed` carries a reason.**
   `0 = no bid`, `1 = below reserve`, `2 = solver timeout`. The same event drives the Base fallback for all three. This avoids a sixth subscription for slashing.

4. **Local liquidation is full-seizure with a cash penalty.**
   The reference market's local liquidation lets a liquidator repay `debt + penalty` and receive all collateral. This is the baseline that pays the borrower zero. The mock market is explicit about this rule. Aave/Morpho adapters map their own rules in the adapter layer.

5. **The reserve is grossed up for the solver fee.**
   `reserve = ceil((debt + penalty) * 10_000 / (10_000 - feeBps))`. This guarantees that any bid at or above reserve covers debt, penalty, and the fee, with surplus starting at zero.

6. **The market freezes auction terms.**
   At `checkHealth`, the market stores `auctionDebt`, `auctionPenalty`, `auctionCollateral`, `auctionCollateralValue`, and `pendingGracePeriod`. Governance, oracle, or grace changes during an auction cannot alter the terms. Settlement, fallback, and local liquidation use the frozen values. The auction separately freezes `feeBps`, `solver`, and `settlementTimeout` at open.

7. **Fallback is unlock-only.**
   `fallbackLiquidate` on Base only clears the pending state and emits `FallbackEnabled`. The actual local liquidation is permissionless and happens in a separate `liquidate` call. This avoids a trusted fallback liquidator and keeps the callback cheap.

8. **The winner's principal is always refundable from escrow.**
   On slashing, the auction returns the winner's bid from escrow and pays borrower compensation from the solver bond. The winner is never dependent on the bond for their principal.

9. **A permissionless `close` and `forceSlash` back up Reactive.**
   Reactive is the fast path. If CRON is late or a callback fails, anyone can close an expired auction or force a slash after the timeout. The protocol does not depend on a single keeper.

10. **The mock market and trusted solver are disclosed everywhere.**
    README, JUDGES, video, and submission answers say "reference market, testnet, one bonded solver in the MVP." No overclaiming.

---

## 8. What not to build

The following are explicitly out of scope for the submission. They are roadmap items, not missing pieces.

- A production Morpho or Aave adapter (interface and path only).
- A permissionless solver registry with fee competition.
- CCTP surplus delivery.
- Dutch auctions, sealed bids, or NFT collateral.
- An AI reserve model.
- A backend, database, or account system.
- Mainnet deployment.
- A mobile app.
- Governance, tokens, or a DAO.

If a judge asks, the answer is: "The mechanism is the contribution. The adapters are thin by design, and the reference market proves the loop end to end."

---

## 9. Source-of-truth files

| Artifact | Path |
|---|---|
| Strategy report | `../BIDLINE_STRATEGY.md` |
| Contract ABIs | `out/<Contract>.sol/<Contract>.json` after `forge build` |
| Deployments | `deployments.json` |
| Raw latency data | `results/latency.csv` |
| Per-run evidence | `results/runs/<runId>.json` |
| Dashboard fixture | `web/src/fixtures/latest.json` |
| Submission text | `docs/08_SUBMISSION.md` and the DoraHacks form |

When a number appears in more than one place, it must come from `results/latency.csv` or `deployments.json`. Never hand-edit a latency number into the README.

---

## 10. The one-line reminder

> **Do not try to out-Sluice Sluice. Win by changing what the market does.**

Bidline is not a faster queue, a better keeper, or a bridge. It is a new liquidation mechanism with a new beneficiary. Every implementation decision should make that mechanism undeniable in a three-minute demo.
