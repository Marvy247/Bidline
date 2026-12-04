# 09 — Execution Plan

**Purpose:** turn the specification into a sequence of small, verifiable increments that end with a submitted, working three-chain demo. This is the schedule and the go/no-go contract. If a task is not on this page, it is not on the critical path.

---

## 1. Operating context

| Item | Value |
|---|---|
| Now | 3 December 2026, ~12:30 UTC |
| Submission deadline | 5 December 2026, 20:00 UTC |
| Internal submit target | 5 December 2026, 12:00 UTC |
| Working time to internal target | ~47.5 hours |
| Working time to deadline | ~55.5 hours |
| Chains | Base Sepolia `84532`, Unichain Sepolia `1301`, Reactive Lasna `5318007` |
| Build | Foundry contracts, Reactive coordinator, Vite/React dashboard, TypeScript scripts |
| Team assumption | Three people in parallel, or one focused builder with AI assistance |

### 1.1 The prime directive

> **A working three-chain loop with ugly UI beats a beautiful system with no loop.**

The judge gate is explicit: entries without on-chain reactive transactions and callbacks are not scored. The loop is the entry. Everything else is amplification.

### 1.2 Three rules

1. **Vertical slice first.** Get one position from Base → Lasna → Unichain → Base → Unichain before adding a second scenario, a second collateral type, or a second solver.
2. **Freeze at gates.** At each gate, either pass or take the documented cut. Do not carry a failing subsystem forward "to fix later."
3. **Cut scope, never evidence.** The number of features can shrink. The number of real tx hashes, the fallback run, and the honest limitations cannot.

### 1.3 What "done" means at every hour

A task is done only when:

- The code is committed.
- The test or command that proves it is in the repo.
- The result is written to `deployments.json`, `results/`, or the gate checklist.
- Another person can reproduce it from a clean clone.

---

## 2. Critical path

```mermaid
flowchart LR
    S["Scaffold<br/>G0"] --> B["Base market<br/>tokens · oracle · vault"]
    B --> A["Unichain auction<br/>open · bid · close"]
    A --> R["Reactive coordinator<br/>route · callback · CRON"]
    R --> I["Local integration<br/>success · fallback · slash"]
    I --> D["Deploy + wire<br/>three testnets"]
    D --> L["First live loop<br/>G2"]
    L --> F["Dashboard<br/>judge replay + live"]
    F --> E["Evidence<br/>10 runs + fallback"]
    E --> V["Video + docs"]
    V --> SUB["Submit<br/>G6"]

    N["Narrative track<br/>README · JUDGES · diagrams"] -.-> S
    N -.-> L
    N -.-> V
    FS["Frontend scaffold<br/>after interfaces freeze"] -.-> F
    DS["Deploy scripts<br/>after contracts compile"] -.-> D
```

**Critical path:** Base market → auction → reactive → local integration → first live loop → evidence → video → submit.

**Parallel tracks:**

- Narrative starts at hour zero. Do not wait for the loop to write the README.
- Frontend scaffold starts once the contract interfaces are frozen; data wiring starts once the first live run exists.
- Deploy scripts start once the constructors compile; they are exercised on the first live loop.

**Slack:** there is almost none. The schedule has one real buffer: the 8 hours between G6 (12:00 UTC) and the deadline (20:00 UTC). Treat it as a link-fixing and comment-response window, not development time.

---

## 3. Gates

These are the same gates as [`README.md`](README.md). A gate is binary. "Almost" is a fail.

| Gate | Deadline (UTC) | Pass condition | Evidence | If fail |
|---|---|---|---|---|
| **G0** | Dec 3, 13:00 | Public repo; `forge build`, `forge test`, `npm run build` pass on a skeleton; three wallets funded; `.env.example` complete | CI run; wallet balances | Spend up to 30 more minutes on tooling only. Do not start contracts until green. |
| **G1** | Dec 3, 22:00 | Local integration test opens, bids, settles, confirms, and falls back; auth tests pass | `forge test --match-contract IntegrationTest` green | Cut the bond/slash path; keep success + fallback. If still red at 23:30, take the Lite branch. |
| **G2** | Dec 4, 15:00 | First real three-chain loop with explorer links; auction opens < 5s; settlement + confirmation complete | `deployments.json`; `results/runs/001.json`; three explorer tabs | **Hard cutoff: Dec 4, 18:00.** If no live loop by then, switch to Bidline Lite. Do not attempt the full build after 18:00. |
| **G3** | Dec 4, 23:00 | Dashboard live; judge replay works without a wallet; value split reconciles | Vercel URL; `/judge`; screenshot | Ship judge replay only; cut live bidding. |
| **G4** | Dec 5, 03:00 | 10 successful runs + 1 fallback run recorded; every hop has a tx hash | `results/latency.csv`; `results/runs/*.json` | Ship the runs you have. Five clean runs beat ten unverified ones. Do not fake the rest. |
| **G5** | Dec 5, 09:00 | README, JUDGES, RESULTS, THREAT_MODEL, LIMITATIONS, and a < 3:00 video complete | Repo; YouTube; `/judge` | Submit with the video and README you have. Fix links only. |
| **G6** | Dec 5, 12:00 | DoraHacks submission confirmed; every field filled; preview checked | Confirmation screenshot | Submit immediately. The deadline is 20:00; the buffer is for fixes, not features. |

### 3.1 Solo variant

The G1/G2 timings above assume three people. A solo builder uses this shift:

| Gate | Solo target | Solo hard cutoff |
|---|---|---|
| G0 | Dec 3, 13:00 | Dec 3, 14:00 |
| G1 | Dec 4, 14:00 | Dec 4, 15:00 |
| G2 | Dec 4, 16:00 | **Dec 4, 18:00** |
| G3 | Dec 5, 01:00 | Dec 5, 02:00 |
| G4 | Dec 5, 05:00 | Dec 5, 05:00 |
| G5 | Dec 5, 09:30 | Dec 5, 10:00 |
| G6 | Dec 5, 12:00 | Dec 5, 20:00 |

If solo and G1 is not green by **Dec 4, 15:00**, stop building the full version and move to Bidline Lite (§8.2). The Lite path is still a valid entry; a broken full version is not.

### 3.2 Gate discipline

- One person owns the gate checklist. That person calls pass/fail, not the person who wrote the code.
- A gate review takes 15 minutes, not an hour. Open the evidence; click the links; run the command.
- If a gate fails, write one sentence: what is missing, who owns it, and what is cut. Put it in the decision log in [`00_SCOPE.md`](00_SCOPE.md).
- Do not renegotiate a gate because "it will be faster tomorrow." The schedule already assumes speed.

---

## 4. Three-person schedule

### 4.1 Roles

| Role | Owns | Does not own |
|---|---|---|
| **Contract lead** | Tokens, oracle, vault, market, auction, invariants, deploy scripts | Dashboard, video |
| **Reactive/frontend lead** | Coordinator, mock system, live scripts, dashboard, judge replay | Contract economics |
| **Narrative lead** | README, JUDGES, public docs, diagrams, video, submission, social | Contract code |

The contract lead and reactive lead pair on the integration test. The narrative lead starts writing on day one and records the first successful run; do not wait for the final numbers to draft.

### 4.2 Hour-by-hour

All times UTC. Blocks include short breaks; the table is a coordination contract, not a minute-by-minute micromanagement tool.

| Time | Contract lead | Reactive/frontend lead | Narrative lead | Gate |
|---|---|---|---|---|
| **Dec 3** | | | | |
| 12:30–13:00 | Repo, Foundry, OZ, reactive-lib, `.env.example` | Vite/React/Tailwind/viem scaffold; CI | README skeleton; DoraHacks draft; claim the repo name | G0 |
| 13:00–15:00 | `MockWETH`, `MockUSDC`, `MockOracle` + tests | Reactive skeleton: config, subscriptions, `react()` routing | Problem/solution/mechanism sections; three-chain diagram | |
| 15:00–19:00 | `SolverVault`, `MockLendingMarket` core + tests | Handler stubs, payload builders, mock system + proxy | Architecture doc; JUDGES skeleton; demo script | |
| 19:00–22:00 | Auction core: open, bid, refund, close | Reactive handlers: open, settle, fallback, confirm, CRON | Public docs; thumbnail; video shot list | |
| 22:00–23:30 | Pair: local integration success + fallback | Pair: auth, idempotency, payload assertions | Watch the first integration run; capture notes | **G1** |
| 23:30–02:00 | Deploy scripts; wire constructor args | Frontend data layer; ABI generation; fixture schema | Draft submission answers; sleep block starts at 01:00 | |
| **Dec 4** | | | | |
| 02:00–08:00 | Sleep 02:00–08:00 | On-call: deploy reactive/auction/market; fund; first smoke | Sleep 01:00–07:00 | |
| 08:00–11:00 | Debug first live loop; callback auth; gas | Live run script; event polling; error decoding | Record screen; capture explorer links | |
| 11:00–15:00 | Harden settlement, fallback, vault funding | Dashboard timeline + auction panel; judge replay | README/JUDGES with real hashes; edit first video cut | **G2 15:00** |
| 15:00–19:00 | Bond/slash run; invariants; gas | Value split, latency table, proof list, mobile | Public THREAT_MODEL/LIMITATIONS; submission description | |
| 19:00–23:00 | Sourcify; deploy verification; bug fixes | Live bidding; Vercel deploy; OG image | Script read-through; B-roll; captions | **G3 23:00** |
| 23:00–03:00 | Supervise runs; fix contract bugs only | Run 10 success + 1 fallback; export CSV/JSON | Transcribe numbers; RESULTS.md; verify links | **G4 03:00** |
| **Dec 5** | | | | |
| 03:00–05:00 | Sleep 03:00–05:00 | Sleep 03:00–05:00 | Sleep 03:00–05:00 | |
| 05:00–07:00 | Final contract/readme review | Dashboard final pass; `/judge` cold-start test | Record final video; upload; captions | |
| 07:00–09:00 | Verify addresses/source match | Fix broken links only; freeze frontend | README/JUDGES/RESULTS final; embed video | **G5 09:00** |
| 09:00–12:00 | Stand by for contract questions | Stand by for dashboard/link fixes | DoraHacks form: addresses, hashes, latency, answers; preview; submit | **G6 12:00** |
| 12:00–20:00 | No code changes | No code changes | Monitor comments; fix only broken links/typos | Buffer |

### 4.3 Rest rule

- Every person gets one continuous 4-hour sleep block per 24 hours. The blocks above give the contract lead 6 hours, the reactive lead 4–6 hours (on-call), and the narrative lead 6 hours.
- Do not let the person who wrote the funds-moving code review it at hour 40 with no sleep. Swap the reviewer.
- If someone is making repeated mistakes, they are off the critical path until they rest. A 30-minute nap is cheaper than a redeploy.

---

## 5. Solo schedule

The solo plan compresses the same sequence and cuts earlier. It assumes AI assistance for boilerplate and tests, but every line that moves funds is reviewed by a human.

| Time (UTC) | Work | Output |
|---|---|---|
| Dec 3 12:30–13:00 | Repo, Foundry, frontend scaffold, wallets, CI | G0 |
| 13:00–20:00 | Tokens, oracle, vault, market, market tests | Base lifecycle green |
| 20:00–02:00 | Auction core + tests | Auction lifecycle green |
| Dec 4 02:00–08:00 | Sleep | — |
| 08:00–14:00 | Reactive coordinator + mock system + integration tests | G1 |
| 14:00–18:00 | Deploy, wire, fund, first live loop | G2 (hard cutoff 18:00) |
| 18:00–Dec 5 01:00 | Dashboard judge replay + live bidding | G3 |
| 01:00–05:00 | 10 success runs + 1 fallback; CSV/JSON | G4 |
| 05:00–09:30 | README, JUDGES, RESULTS, THREAT_MODEL, LIMITATIONS, video | G5 |
| 09:30–12:00 | DoraHacks submission; link check; submit | G6 |
| 12:00–20:00 | Buffer; comments; broken links only | — |

**Solo cut points:**

- If the auction is not green by Dec 4 02:00, cut the bond/slash and the anti-snipe; keep open/bid/close/confirm.
- If the reactive is not green by Dec 4 14:00, take the Lite branch.
- If the first live loop is not green by Dec 4 18:00, take the Lite branch.
- If the dashboard is not green by Dec 5 01:00, ship judge replay only.
- If the video is not recorded by Dec 5 09:30, record a 90-second screen capture with voiceover. Do not skip the video.

---

## 6. Work breakdown structure

Estimates are for one focused person. With three people, parallelize by role.

### 6.1 Phase 0 — Scaffold (2 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| P0-01 | Public repo, MIT license, `.gitignore`, `.env.example` | 0.25 | — | Contract | `git clone` works; no secrets |
| P0-02 | Foundry, OZ, `reactive-lib-omni`, remappings | 0.5 | P0-01 | Contract | `forge build` on an empty contract |
| P0-03 | Vite/React/TS/Tailwind/viem scaffold | 0.5 | P0-01 | Frontend | `npm run build` |
| P0-04 | Wallets, RPCs, faucets, Lasna REACT | 0.5 | — | All | Balances printed |
| P0-05 | CI: fmt, build, test, web build | 0.25 | P0-02, P0-03 | Frontend | Green CI |
| P0-06 | `deployments.json` skeleton, address placeholders | 0.25 | P0-01 | Contract | Schema matches 06 |

### 6.2 Phase 1 — Base (6 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| B-01 | `MockERC20`, `MockWETH`, `MockUSDC` | 0.5 | P0-02 | Contract | Mint/burn/decimals tests |
| B-02 | `MockOracle` with staleness | 0.5 | B-01 | Contract | Set/zero/stale tests |
| B-03 | `SolverVault` | 1.0 | B-01 | Contract | Pay once; min balance; market auth |
| B-04 | Market: open, repay, add/withdraw collateral, recipient | 2.0 | B-01, B-02, B-03 | Contract | Healthy lifecycle tests |
| B-05 | Market: health, freeze, settle, fallback, liquidate | 2.0 | B-04 | Contract | Unhealthy lifecycle; frozen terms |
| B-06 | Market tests + two invariants | 2.0 | B-05 | Contract | Coverage targets; invariant green |

### 6.3 Phase 2 — Auction (7 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| A-01 | Config, storage, `openAuction`, deterministic ID | 2.0 | B-05 | Contract | Bad ID/bond/busy rejected; event exact |
| A-02 | `bid`, min increment, refunds, anti-snipe | 1.5 | A-01 | Contract | Three bids; outbid refund; max 3 extensions |
| A-03 | `close`, settle/fail, fee/surplus split | 1.5 | A-02 | Contract | Reserve boundary; reason codes |
| A-04 | `confirmSettlement`, slash, bond, admin | 2.0 | A-03 | Contract | Payout exact; refund + compensation; no double |
| A-05 | Auction tests + fund-conservation invariant | 2.0 | A-04 | Contract | Green; gas targets |

### 6.4 Phase 3 — Reactive (8 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| R-01 | Skeleton, constructor, `configure`, five subscriptions | 1.5 | A-01 | Reactive | Exact subscribe args; one-time |
| R-02 | Handlers: unhealthy, opened, settled, failed, position settled | 3.0 | R-01 | Reactive | Payloads decode exactly; first arg zero |
| R-03 | CRON, `_syncCron`, pause/resume, retry, coverDebt | 1.5 | R-02 | Reactive | Bounded loop; unsubscribe on empty |
| R-04 | Reactive tests + topic regression + capacity | 2.0 | R-03 | Reactive | 22+ cases; constants match keccak |

### 6.5 Phase 4 — Integration (6 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| I-01 | Mock system at `0x8888`, mock proxy, log builders | 1.5 | R-02 | Reactive | First-arg overwrite matches real proxy |
| I-02 | Success integration: open→bid→close→settle→confirm | 1.5 | I-01 | Pair | Exact balances; seven events |
| I-03 | Fallback integration: no bid/below reserve | 1.0 | I-02 | Pair | `AuctionFailed` → `FallbackEnabled` → `Liquidated` |
| I-04 | Slash integration: unfunded vault, timeout | 1.0 | I-02 | Pair | Principal refund; compensation; treasury |
| I-05 | Auth, replay, idempotency, gas, coverage | 1.0 | I-04 | Pair | No double transfer; targets met |

### 6.6 Phase 5 — Deploy (5 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| D-01 | Deploy scripts for Lasna/Base/Unichain + configure | 2.0 | I-02 | Contract | Dry run prints addresses |
| D-02 | Deploy + wire on testnets | 1.5 | D-01, G1 | Contract | `_CALLBACK_SENDER`, vault market, configs |
| D-03 | Fund/seed: vault, bond, bidders, borrower, proxies, REACT | 1.0 | D-02 | Reactive | `scripts/setup.ts` green |
| D-04 | First live loop | 2.0 | D-03 | Pair | G2 evidence |
| D-05 | Verify source; explorer links | 1.0 | D-04 | Contract | Sourcify or honest fallback |

### 6.7 Phase 6 — Dashboard (8 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| F-01 | Types, ABI, reads, fixture schema, formatting | 1.5 | D-04 | Frontend | Judge fixture renders |
| F-02 | Layout, position card, timeline, auction panel, value split | 3.0 | F-01 | Frontend | Desktop + mobile |
| F-03 | Judge replay: animation, controls, fallback toggle | 1.5 | F-02 | Frontend | No wallet/RPC |
| F-04 | Live mode: wallet, bid, approve, refund, errors | 2.0 | F-02 | Frontend | Bid in <2 min |
| F-05 | Vercel, OG image, accessibility, link check | 1.0 | F-03, F-04 | Frontend | Cold-start pass |

### 6.8 Phase 7 — Evidence (5 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| E-01 | `scripts/run.ts` end-to-end with timestamps | 1.5 | D-04 | Reactive | One command; JSON + CSV |
| E-02 | 10 success runs | 2.0 | E-01 | Reactive | 10/10 verified |
| E-03 | 1 fallback run | 0.5 | E-01 | Reactive | Reason code + liquidation |
| E-04 | Latency percentiles + `docs/RESULTS.md` | 1.0 | E-02, E-03 | Narrative | Generated, not hand-typed |
| E-05 | Hash/link verification | 1.0 | E-02 | Narrative | Every link logged-out |

### 6.9 Phase 8 — Submission (7 h)

| ID | Task | Est. | Depends | Owner | Acceptance |
|---|---|---:|---|---|---|
| S-01 | README, JUDGES one-pager | 2.0 | E-04 | Narrative | First screen pitch + $277 |
| S-02 | Public ARCHITECTURE, THREAT_MODEL, LIMITATIONS, TESTING | 2.0 | E-04 | Narrative | Every claim linked/honest |
| S-03 | Video record, edit, captions, upload | 3.0 | E-02 | Narrative | <3:00; real hashes |
| S-04 | DoraHacks fields, addresses, hashes, latency, answers | 1.5 | S-01, S-03 | Narrative | Preview complete |
| S-05 | X + Telegram post | 0.5 | S-04 | Narrative | One post each; no spam |

**Total:** ~54 person-hours. The calendar is 48 hours; the plan only works with three people parallelizing or a solo builder accepting the Lite cut points.

---

## 7. Vertical slices

Build and verify in this order. Each slice is demoable on its own.

| Slice | What works | Proof |
|---|---|---|
| **V0** | Repo, CI, wallets, empty contracts, empty dashboard | G0 commands green |
| **V1** | Base-only: open, drop oracle, `checkHealth`, liquidate, fallback | Market tests; local trace |
| **V2** | Unichain-only: open, three bids, close, confirm, slash | Auction tests; balance reconciliation |
| **V3** | Reactive-only: event log → decoded payload → mock callback request | Reactive tests; topic regression |
| **V4** | Local three-chain: success + fallback + slash through mock proxy | Integration tests |
| **V5** | Live three-chain: first real loop with explorer hashes | `results/runs/001.json` |
| **V6** | Dashboard judge replay + live bid | `/judge` and live URL |
| **V7** | Evidence + video + submission | 10 runs; video; DoraHacks confirmed |

**Do not start slice N+1 until slice N is green.** The most common failure mode is building the dashboard before the callback auth works.

---

## 8. Cut list and Bidline Lite

### 8.1 Priority tiers

**P0 — never cut:**

- Three-chain success loop: Base unhealthy → Lasna react → Unichain open → bid → close → Base settle → Unichain confirm.
- Authenticated callbacks with the first-arg address and both modifiers.
- Real tx hashes for every hop.
- Judge replay without a wallet.
- Borrower surplus and the value split.
- At least one fallback run.
- README, JUDGES, limitations, video, submission.

**P1 — cut in this order if behind:**

1. Morpho watcher skeleton.
2. Live bidding UI (keep judge replay; bidders can use `cast`).
3. Sourcify verification (link source and commit instead).
4. Anti-snipe (keep a fixed 60s auction).
5. Slash run (keep the bond code; cut the recorded run).
6. Mobile polish.
7. Gas golf beyond the callback limits.
8. Coverage above 85% on non-fund paths.

**P2 — cut only in Lite:**

- Bond and slashing.
- Confirmation hop (last resort; discloses a trusted solver).
- 10 runs (ship 5 clean runs).
- p95 latency (report p50 + max).
- Separate live/judge routes (one page with a fixture toggle).
- Animations.

**Never cut:** the honest limitations, the fallback explanation, or a real tx hash. If a hash is missing, say so; do not invent it.

### 8.2 Bidline Lite

Use Lite if G2 misses the **Dec 4, 18:00 UTC** hard cutoff, or if a solo builder misses G1 at Dec 4, 15:00.

**Keep:**

- Mock market with `auctionPending`, frozen terms, and local liquidation.
- English auction on Unichain with reserve, escrow, three bids, close.
- Reactive coordinator with `PositionUnhealthy` → `openAuction`, `AuctionSettled` → `settleAuction`, and `PositionSettled` → `confirmSettlement`.
- Fallback: `AuctionFailed` → `FallbackEnabled` → `Liquidated`.
- Judge replay with the value split and real hashes.
- 5 clean success runs + 1 fallback.
- A 2-minute video and an honest limitations section.

**Cut:**

- Solver bond and slashing.
- Anti-snipe.
- Live bidding UI (use a script; show the txs).
- Morpho watcher.
- Sourcify.
- 10 runs, p95.

**Disclose in the first paragraph:**

> "Bidline Lite is the same cross-chain auction and confirmation loop, with a single trusted solver and no bond. The full design adds a bonded solver, slashing, and a permissionless fallback; those are implemented in the repo but not demonstrated live."

If even the confirmation hop is failing, the last-resort Lite is: pay the solver and borrower at close, with a trusted solver, and state it loudly. Do not pretend the confirmation hop exists.

### 8.3 What to do when a task overruns

| Overrun | Action |
|---|---|
| A contract test is red for 45 minutes | Isolate it; if it is not on the funds path, skip it and file a TODO. |
| A deployment fails twice | Check constructor args and chain ID; use a fresh nonce; do not redeploy the same bytecode blindly. |
| A live callback fails three times | Decode the revert; check funding, first arg, gas, state; if still red, use the fallback path and record it. |
| The dashboard is 2 hours late | Ship the fixture-only judge replay; live mode is P1. |
| The video is late | Record a 90-second single take with the judge replay and explorer tabs. A short real video beats a missing one. |

---

## 9. Contingency playbooks

### 9.1 Reactive does not fire

**First check, in order:**

1. `reactive.configured() == true`, `reactive.active() == true`.
2. `SYSTEM.debt(reactive) == 0`; if not, `coverDebt()` and fund via `depositTo`.
3. Subscription args: chain ID `84532`, market address, topic0 exact.
4. `react()` was called on Lasna: Reactscan / Lasna explorer.
5. The callback was requested: `CallbackRequested` event.
6. The callback reached Unichain: `AuctionOpened` or a revert.

**Fixes:** top up, `coverDebt`, owner `retry`, redeploy the reactive with the correct config. **Do not** fake a callback or edit the explorer. If the Reactive network is down, record the failure and use the fallback/recorded run; disclose.

### 9.2 Open callback reverts

Likely causes: bad auction ID, solver not bonded, solver busy, wrong chain ID, wrong market address, first arg not `address(0)`, gas too low, Unichain ETH balance low.

**Fix:** decode the revert with `cast run`/Tenderly; check `auction.config()`, `solverBond`, `activeAuctionsBySolver`; raise gas to 500k; fund the proxy; retry.

### 9.3 Base settlement reverts

Likely causes: vault unfunded, `paid[positionId]` true, market state not `Pending`, split mismatch, winner recipient is a contract (`InvalidRecipient`; MVP is EOA-only), stale terms.

**Fix:** top up the vault; check `settleAuction` args against the frozen terms; retry before the 90s timeout; if the timeout passes, let the slash/fallback run and record the failure.

### 9.4 Confirmation reverts

Likely causes: auction state not `Settled`, wrong position ID, callback auth, low ETH.

**Fix:** read `auctions(auctionId).state`; verify `confirmSettlement(address(0), auctionId, positionId)`; fund the auction; owner `retry`; CRON retries three times.

### 9.5 No bids

The reserve is formulaic; do not lower it by changing the fee mid-run. Use the scripted bidders. If the market is thin, run the fallback scenario intentionally and explain the reserve policy. The fallback is a feature, not a failure.

### 9.6 Faucet or RPC down

- Use a backup RPC (Alchemy/QuickNode/public) and record which one.
- Use a second funded wallet; bridge only if the bridge is reliable.
- Ask in the Reactive Discord/Telegram for faucet help; do not post private keys.
- If Lasna REACT is unavailable, the live loop is blocked; use the recorded fixture and disclose. Do not switch to a different chain silently.

### 9.7 Dashboard is broken at demo time

- Switch to `/judge` (fixture only, no RPC).
- Open the explorer tabs directly; the tx hashes are the proof.
- Use the local build (`npm run dev`) if Vercel is down.
- If the dashboard is unrecoverable, record the video from the explorer + terminal and explain the UI is a viewer, not the protocol.

### 9.8 Key compromise

- Testnet only; no mainnet funds.
- Pause the reactive; rotate the solver via `setSolver` when no active auctions; move remaining test funds.
- Disclose in the submission comments; do not hide it.
- If the deployer key is compromised, the owner functions are at risk; redeploy if time permits, otherwise document.

### 9.9 Time overrun at G2

At **Dec 4, 18:00 UTC**, if there is no live loop:

1. Stop all full-version work.
2. Switch to Bidline Lite (§8.2).
3. Keep the contracts that already work; cut the bond/slash, live bidding, and 10-run target.
4. Re-plan the remaining 26 hours: 6h live loop, 6h dashboard replay, 4h evidence, 6h video/docs, 4h submission.
5. Tell the team and write it in the decision log.

### 9.10 Last-minute contract bug

- If it does not move funds or block the loop: document it; do not patch after G5.
- If it can move funds incorrectly: stop the demo, fix it, add a regression test, redeploy, and re-run the evidence. A broken tx hash is worse than a missing feature.
- After submission: no contract changes. Fix docs/dashboard only.

---

## 10. Cadence and communication

### 10.1 Standup every two hours

Five minutes, three questions:

1. What is green since the last standup?
2. What is blocked?
3. What is the next gate, and are we on track?

No status essays. No design debates. If a decision is needed, the owner decides and writes it in [`00_SCOPE.md`](00_SCOPE.md).

### 10.2 Single sources of truth

| Artifact | Owner | Update rule |
|---|---|---|
| `deployments.json` | Contract lead | Immediately after every deploy/configure |
| `results/latency.csv` | Reactive lead | Append after every run; never hand-edit |
| `results/runs/*.json` | Reactive lead | One file per run; committed |
| `README.md` / `JUDGES.md` | Narrative lead | Links and numbers from the CSV/deployments only |
| `docs/RESULTS.md` | Narrative lead | Generated from the CSV |
| Gate checklist | Gate owner | Pass/fail with evidence link |

### 10.3 Commit and tag discipline

- Commit every 30–60 minutes; small, named commits.
- Tag at each gate: `g0-scaffold`, `g1-local-loop`, `g2-first-live`, `g3-dashboard`, `g4-evidence`, `g5-submission-ready`, `g6-submitted`.
- The deployed source commit must match the tag in the README.
- Do not rewrite history after deployment; tx hashes reference the deployed bytecode.

### 10.4 Stuck rule

If a task is stuck for 20 minutes:

1. Write the exact error and the last command.
2. Check the troubleshooting table in [`06_DEPLOYMENT.md`](06_DEPLOYMENT.md).
3. Ask the other lead; pair for 15 minutes.
4. If still stuck, cut the task or use the fallback. Do not spend an hour on a non-critical path.

---

## 11. Final 24 hours

| Time (UTC) | Must be true | Action |
|---|---|---|
| Dec 4, 12:00 | G1 green; deployment scripts ready | Stop adding contract features |
| Dec 4, 15:00 | G2: first live loop | Freeze the contract economics |
| Dec 4, 18:00 | Hard Lite cutoff | If no live loop, switch to Lite |
| Dec 4, 23:00 | G3: dashboard judge replay | Freeze the UI feature set |
| Dec 5, 01:00 | Evidence runs started | No new dashboard features |
| Dec 5, 03:00 | G4: 10 runs + fallback | Freeze code; only bug fixes |
| Dec 5, 05:00 | Video recording starts | Use the best run; do not wait for a perfect run |
| Dec 5, 07:00 | Video uploaded; README numbers final | Freeze docs content |
| Dec 5, 09:00 | G5: submission-ready | No code changes; link fixes only |
| Dec 5, 09:30 | DoraHacks form filled | Preview in a logged-out browser |
| Dec 5, 12:00 | G6: submitted | Save the confirmation screenshot |
| Dec 5, 12:00–20:00 | Buffer | Fix broken links, answer comments, do not add features |

---

## 12. Definition of done

The submission is done when all of the following are true:

- [ ] Public repo with MIT license and no secrets.
- [ ] Contracts deployed on Base Sepolia, Unichain Sepolia, and Reactive Lasna.
- [ ] Full loop live: unhealthy → reactive → auction → bid → close → settle → confirm.
- [ ] Failed auction → `AuctionFailed` → `FallbackEnabled` → local liquidation.
- [ ] 10 successful runs + 1 fallback with real tx hashes (Lite: 5 + 1).
- [ ] Latency CSV and `docs/RESULTS.md` generated from real data.
- [ ] Dashboard `/judge` works without a wallet; live mode bids with test USDC.
- [ ] 50+ focused tests, including the invariants, pass.
- [ ] Contracts verified where supported, or source/commit linked honestly.
- [ ] README, JUDGES, ARCHITECTURE, THREAT_MODEL, LIMITATIONS, RESULTS complete.
- [ ] Video < 3:00, captions, embedded, real hashes.
- [ ] DoraHacks submission confirmed by Dec 5, 12:00 UTC.
- [ ] Every claim is true, measured, or labeled as a judgment.

---

## 13. Start-now checklist

Do these before writing the first contract:

- [ ] Create the public repo and MIT license.
- [ ] Install Foundry and `reactive-lib-omni`; pin the commit.
- [ ] Create the Vite/React/TS/Tailwind/viem scaffold; `npm run build` passes.
- [ ] Generate three wallets: deployer, solver, bidder. Fund all three chains.
- [ ] Write `.env.example`; confirm `.env` is ignored.
- [ ] Create `deployments.json` with the canonical chain IDs and callback proxies.
- [ ] Copy the gate table into the repo's project board or a pinned note.
- [ ] Freeze the scope in [`00_SCOPE.md`](00_SCOPE.md).
- [ ] Start the narrative draft; do not wait for code.
- [ ] Pair for 15 minutes on the callback auth design before anyone writes it twice.

> **The one reminder:** the judge does not need a perfect protocol. They need to see a real auction, a real cross-chain callback, a real fallback, and a borrower surplus that reconciles. Build that first. Everything else is polish.

Proceed to [`10_RISK_AND_SECURITY.md`](10_RISK_AND_SECURITY.md).
