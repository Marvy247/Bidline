# 10 — Risk and Security

**Purpose:** state the security claim, enumerate the ways Bidline can fail, prove the invariants that protect funds, and give the operator a runbook. This is the honest internal threat model for a testnet MVP. It is **not** an audit.

---

## 1. The security claim

Bidline makes a narrow, testable claim:

1. **No unauthenticated caller can move escrowed USDC, solver bonds, or user collateral.**
2. **No position can settle or liquidate twice.**
3. **A winner's principal is always refundable from escrow if confirmation never lands.**
4. **Every liveness failure has a permissionless escape:** `close`, `forceSlash`, `liquidate` after grace, `withdrawRefund`, `withdrawBond`.
5. **The borrower is never worse off than local liquidation in the nominal path**, and receives the surplus when the auction succeeds.
6. **No owner function can directly move auction escrow or user collateral.**

What Bidline does **not** claim:

- Production safety, an audit, formal verification, or "trustless" operation.
- Atomic cross-chain settlement. There is no bridge and no atomic transaction across Base, Lasna, and Unichain.
- A live Morpho/Aave integration. The market is a reference harness.
- Safety under a compromised owner, oracle, callback proxy, or Reactive system.
- That a winner can always realize the collateral profit without cross-chain friction.

The rest of this document is the evidence for the claim and the list of places it breaks.

---

## 2. Assets and impact

| Asset | Where it lives | Demo size | If lost or stuck |
|---|---|---:|---|
| Highest bid escrow | `BidlineAuction` on Unichain | `2,600 USDC` | Winner loses principal |
| Losing-bid refunds | `BidlineAuction` | up to `2,600 USDC` per bidder | Bidder funds stuck |
| Solver bond | `BidlineAuction` | `5,000 USDC` | Solver loses bond; borrower compensation at risk |
| Market collateral | `MockLendingMarket` on Base | `1 WETH` (`$2,700`) | Borrower loses collateral |
| Market USDC liquidity | `MockLendingMarket` | seeded, e.g. `50,000 USDC` | Lending pool insolvent |
| Solver Base inventory | `SolverVault` | `10,000 USDC` | Settlement fails; slash path |
| Borrower surplus | `BidlineAuction` | `277 USDC` | Borrower loses upside |
| Solver payment | `BidlineAuction` | `2,323 USDC` | Solver unpaid; bond slash |
| Gas balances | Lasna / Base / Unichain | `1–2 REACT`, `0.05–0.1 ETH` each | Liveness failure, no fund loss |
| Evidence integrity | Repo, `deployments.json`, results | — | Reputation; submission rejected |

**The highest-value target is not the bond. It is the combination of the market's collateral and the auction's escrow.** A bug that lets one callback settle a position twice can drain both.

---

## 3. Actors, trust, and assumptions

### 3.1 Trust levels

| Actor | Trust | Can | Cannot | If compromised |
|---|---|---|---|---|
| Borrower | Untrusted | Open, repay, add/withdraw collateral while healthy, choose surplus recipient | Change terms while pending, seize collateral, call callbacks | Can grief their own position; cannot move others' funds |
| Watcher | Untrusted | Call `checkHealth` on an unhealthy position | Mark a healthy position, bypass grace, move funds | Can start an auction early only if the position is genuinely unhealthy |
| Bidder | Untrusted | Bid, withdraw refunds, choose a Base recipient | Bid below reserve, bid after deadline, call callbacks | Can lose their own escrow; cannot touch the bond |
| Solver | Bonded, semi-trusted | Pre-fund the Base vault, register a bond, receive the fee | Take payment without Base settlement, withdraw a locked bond | Can refuse to settle; gets slashed; cannot steal escrow |
| Local liquidator | Untrusted | Liquidate after grace or after fallback | Liquidate while `Pending` inside grace | Can take the fallback collateral; that is the baseline |
| Reactive contract | Protocol coordinator | Request authenticated callbacks, retry, track events | Move user funds, read origin state, forge a callback sender | Can stop liveness; destinations still validate state |
| Callback proxy | Trusted infrastructure | Deliver callbacks, overwrite the first argument's address field, bill gas | Forge a sender other than the configured reactive contract | Can break authorization; outside the MVP's control |
| Reactive system | Trusted infrastructure | Execute `react()`, bill REACT, deliver logs | Move user funds | Can stop liveness; no custody |
| Owner | Trusted for configuration | Configure, set risk params, pause, retry, set solver/treasury | Move escrow, change a live auction's frozen terms, bypass auth | Can grief liveness and future terms; cannot directly steal escrow |
| Oracle owner | Trusted for price | Set price and staleness | Move funds | Can trigger or avoid liquidation; production must not use this oracle |
| Judge / frontend | Observer | Read, replay, bid in live mode | Access privileged functions | No protocol impact; user error only |

### 3.2 Assumptions

The design is safe only while these hold:

1. **Finality:** Base, Unichain, and Lasna do not deep-reorg a confirmed event during the demo. Testnet reorgs are rare but possible.
2. **Callback delivery:** the Reactive system executes `react()` and the callback proxies deliver the payload to the configured recipient, replacing the first argument's 160-bit address field with the reactive contract's address.
3. **Proxy authentication:** `onlyServiceProvider` on the destination checks the real callback proxy, and the proxy does not forward arbitrary caller-supplied sender addresses.
4. **Token behavior:** the only tokens are the fixed `MockWETH` and `MockUSDC` contracts. No fee-on-transfer, rebasing, blacklist, or hook that reenters.
5. **Configuration:** one market, one auction, one solver, correct chain IDs, and the correct topic0 constants.
6. **Time:** `block.timestamp` is monotonic and roughly synchronized across chains. The design uses buffers, not atomic clocks.
7. **Keys:** the deployer, owner, solver, and treasury keys are not compromised. Testnet only.
8. **Recipients:** protocol-critical recipients (borrower surplus, winner collateral, solver payment, treasury) are EOAs in the MVP. The contracts enforce this for the borrower, winner, solver, and treasury.
9. **No upgradeability:** the contracts are immutable. A bug requires redeployment, not a proxy upgrade.
10. **Scope:** no mainnet funds, no real Morpho/Aave position, no bridge, no production oracle, no audit.

### 3.3 Out of scope

- Mainnet deployment, real funds, legal/compliance, tax.
- A production Morpho/Aave adapter with a live position.
- A permissionless solver registry, fee competition, or decentralized governance.
- CCTP or any bridge for surplus delivery.
- Smart-contract wallets and general contract recipients (MVP restriction; see §9).
- Formal verification, MEV protection, private mempools, or validator-level censorship resistance.
- Oracle manipulation resistance beyond the mock's staleness check.
- Bad-debt socialization if collateral falls below `debt + penalty`.

---

## 4. Attack surface

| Surface | Entry points | Auth | Moves funds | Cross-chain |
|---|---|---|---|---|
| Market | `openPosition`, `repay`, `addCollateral`, `withdrawCollateral`, `setBorrowerRecipient`, `checkHealth`, `settleAuction`, `fallbackLiquidate`, `liquidate`, admin | Borrower / anyone / proxy / owner | Yes | `settleAuction`, `fallbackLiquidate` |
| Vault | `deposit`, `withdraw`, `pay`, `setMarket`, `setMinBalance` | Anyone / owner / market | Yes | No |
| Auction | `openAuction`, `bid`, `withdrawRefund`, `close`, `closeExpired`, `confirmSettlement`, `slashSolver`, `forceSlash`, `registerSolver`, `withdrawBond`, admin | Proxy / anyone / solver / owner | Yes | Four callbacks |
| Reactive | `react`, `configure`, `retry`, `pause`, `resume`, `coverDebt`, `withdraw` | System / owner / anyone | No user funds; REACT only | All |
| Oracle | `setPrice`, `setMaxStaleness` | Owner | No | No |
| Frontend | Read, bid, approve, claim/refund | Wallet | User-initiated only | Reads three chains |

**External calls:** ERC20 `transfer`/`transferFrom` (fixed mock tokens), the Reactive system (`subscribe`, `unsubscribe`, `requestCallbackV_1_0`, `coverDebt`), and the callback proxy (via the system). There are no arbitrary `call`s, no upgradable delegates, and no user-supplied calldata targets.

---

## 5. Attack table

### 5.1 Authorization and replay

| ID | Attack | Path | Impact | Mitigation | Residual |
|---|---|---|---|---|---|
| A1 | Forged callback sent directly to the market or auction | Attacker calls `settleAuction`/`openAuction`/`confirmSettlement` | Could settle or pay without Reactive | `onlyServiceProvider` checks the callback proxy; `onlyCallbackSender` checks the first arg against the immutable reactive address | Compromised proxy can bypass both; infrastructure trust |
| A2 | Replay a valid callback | Re-send a captured payload | Double settlement or double payout | State guards: `settleAuction` returns if not `Pending`; `confirmSettlement` returns if `Confirmed`/`Failed`/`Slashed`; `slashSolver` returns if not `Settled`; `openAuction` reverts if the ID exists | None in the state machine; a new bug could reintroduce |
| A3 | Spoof the first argument | Encode an attacker address in the first ABI slot | Auth bypass if the proxy does not overwrite | The proxy replaces the first argument's address field; the destination checks `reactive_ == _CALLBACK_SENDER`; first arg is always `address` | Proxy bug; tested against the mock proxy |
| A4 | Cross-position or cross-auction confusion | Use a valid auction ID with the wrong `positionId`, or vice versa | Settle the wrong position | `auctionId == keccak256(baseChainId, market, positionId)`; both contracts recompute/validate; market checks `auctionId`; auction checks `a.positionId` | Configuration error; setup script checks |
| A5 | Open a duplicate auction | Call `openAuction` twice for one position | Double escrow / confusion | `auctions[auctionId].state == None`; deterministic ID; `SolverBusy` for a live solver auction | None |
| A6 | Unauthorized admin call | Call `configure`, `setSolver`, `setTreasury`, `pause`, `withdraw` | Change terms or stop coordination | OpenZeppelin `Ownable`; one-time `configure`; live auctions freeze terms | Owner key compromise; see §8 |

### 5.2 Auction economics

| ID | Attack | Path | Impact | Mitigation | Residual |
|---|---|---|---|---|---|
| A7 | Bid below reserve | Bid `debt + penalty` or less | Undercut the protocol; borrower surplus negative | `minNextBid` starts at `reservePrice`; `bid` requires `amount >= minNextBid`; `close` fails below reserve | None |
| A8 | Last-second snipe | Bid just before the deadline | Win without competition | Anti-snipe: bid inside 30s extends the deadline by 30s, max 3 | After 3 extensions, a last-second bid can win; that is a normal auction end |
| A9 | Steal another bidder's refund | Withdraw `refundable` for someone else | Refund theft | `refundable[msg.sender]` only; set to zero before transfer; `nonReentrant` | Malicious token could reenter; fixed mock tokens only |
| A10 | Reentrancy through a token or recipient | Token callback reenters `bid`/`confirmSettlement`/`withdrawRefund` | Double transfer | `nonReentrant` on every fund-moving function; checks-effects-interactions; state set before external calls | A malicious token is out of scope |
| A11 | Withdraw the bond mid-auction | Solver calls `withdrawBond` while an auction is live | Unbacked settlement | `activeAuctionsBySolver[msg.sender] == 0`; bond must stay `>= minBond` | Owner can raise `minBond` and lock excess; see A26 |
| A12 | Withdraw the Base inventory before settlement | Solver drains `SolverVault` | Settlement fails; winner waits | `minBalance` soft guard; `pay` reverts if unfunded; auction times out and slashes; bond compensates | Solver can withdraw above `minBalance`; the bond is the recourse |
| A13 | Take payment without settling Base | Solver tries to trigger `confirmSettlement` early | Paid without repaying debt | Payouts only at confirmation, which only follows `PositionSettled`; the auction requires `Settled`; the market requires `Pending` and exact split | Cross-chain race; see §6 |
| A14 | Winner loses principal on solver failure | Solver times out after the auction | Winner paid collateral? No; principal at risk | On slash, the winner's `highestBid` is added to `refundable` from escrow; the bond compensates the borrower, not the winner's principal | Auction-contract bug could break refunds; tested |
| A15 | Double settlement / double confirmation / double slash | Replay or race two outcomes | Double payout | State machine + idempotent returns; `paid[positionId]` in the vault; `nonReentrant` | None in the spec |
| A16 | Rounding or underflow in the split | Bid at or near reserve | `borrowerSurplus` underflows or fee is short | Reserve is `ceil((D+P)*BPS/(BPS-f))`; fee is `ceil`; `close` only runs at `bid >= reserve`; fuzz test | Dust is assigned to the fee, never below debt+penalty |
| A17 | Grief `close` so the auction never ends | Nobody closes | Funds stuck in `Open` | `close` is permissionless after the deadline; CRON also requests `closeExpired` | If all callers disappear and CRON is down, funds wait; any user can close |
| A18 | Force a slash with a reverting winner recipient | Winner chooses a contract that rejects WETH | Base settlement fails; solver slashed | **MVP requires the winner recipient to be an EOA** (`InvalidRecipient`); the collateral transfer cannot revert for an EOA | Smart accounts are unsupported; production needs pull claims |
| A19 | Force a slash by refusing the solver payment | Solver/treasury contract rejects USDC | Confirmation/slash reverts; bond stuck | **Solver and treasury are EOA-only in the MVP** (`InvalidRecipient` at `configure`/`setSolver`/`setTreasury`); a rejecting solver is rejected at configuration, not at payout | Smart-contract solver/treasury is unsupported; see §9 |

### 5.3 Cross-chain and liveness

| ID | Attack | Path | Impact | Mitigation | Residual |
|---|---|---|---|---|---|
| A20 | Local liquidation races the auction | Liquidator calls `liquidate` after grace while settlement is stuck | Liquidator takes collateral; auction winner may be refunded | Grace `300s` demo / `1,800s` production exceeds `duration + settlementTimeout` + buffer; CRON slashes at `settledAt + timeout`; `forceSlash` is permissionless | If both CRON and all keepers fail past grace, the local liquidator can act; see §6.3 |
| A21 | Base settlement lands at the timeout boundary | Base `settleAuction` and Unichain `slashSolver` both execute | Winner could get collateral **and** a refund | 90s demo / 600s production timeout; confirmation normally ~2s; `PositionSettled` moves the coordinator to `ConfirmRequested`, and `_onAuctionFailed` returns for `ConfirmRequested`; `forceSlash` is not automatic | The residual race is real; see §6.2 |
| A22 | Reorg the origin event | Base reorgs `PositionUnhealthy` after the auction opens | Auction for a position that is healthy again; slash | Destination validates state; Base settlement returns if not `Pending`; auction times out and slashes; fallback | Solver bears the loss; testnet finality assumption |
| A23 | Out-of-order or missed events | `PositionSettled` before `AuctionSettled`; late `AuctionFailed` after confirm; `AuctionOpened` never observed | Wrong stage; premature fallback while an auction is live | Stage guards accept `OpenRequested`/`Open` for settle/confirm; late failure returns for `ConfirmRequested`/`Failed`; the coordinator **never requests `fallbackLiquidate` on an unconfirmed open**; a later `AuctionSettled`/`AuctionFailed` is still accepted; `close` is permissionless | A missed close callback can delay the auction; no fund loss |
| A24 | Exhaust the coordinator's capacity | Spam `PositionUnhealthy` until `MAX_ACTIVE` is full | New positions get no auction | `CapacityExceeded` event; position stays `Pending`; local liquidation after frozen grace; `MAX_ACTIVE = 8`; bounded `react()` | Liveness/feature denial; costs capital on mainnet |
| A25 | Drain REACT or callback ETH | Stop `react()` or callback delivery | Coordination stops | Monitor `SYSTEM.debt(reactive)`, proxy debt, and balances; `coverDebt()` is permissionless; top up via `depositTo`; fallback is local liquidation | Operator must act; no automatic top-up |
| A26 | Silent topic/config mismatch | Wrong chain ID, market, auction, or topic0 | No events; loop never starts | Topic regression tests compare every constant to `keccak256`; `scripts/setup.ts` checks config and balances; Reactscan verification | A wrong deploy can waste time; not a fund loss |
| A27 | Clock skew between chains | Lasna closes before Unichain's deadline | `closeExpired` returns early | `CLOSE_BUFFER = 120s`; `close` is permissionless after the real deadline; CRON removal does not block `close` | A stuck auction waits for a manual `close`; no fund loss |
| A28 | Stop the coordinator with `pause` | Owner pauses, or a key is lost | No new callbacks | `pause` only unsubscribes; existing auctions can still be closed, slashed, refunded, and locally liquidated after grace; `resume` restores | Owner key risk; see §8 |

### 5.4 Governance, oracle, and operations

| ID | Attack | Path | Impact | Mitigation | Residual |
|---|---|---|---|---|---|
| A29 | Manipulate the oracle | Owner sets a false price | Trigger or avoid liquidation; misprice collateral | `MockOracle` is owner-set and testnet-only; `checkHealth` requires freshness; frozen terms at `checkHealth`; the auction reserve depends on debt/penalty, not the oracle price; bidders price the collateral themselves | A compromised oracle can force auctions; production must use Chainlink/Pyth with deviation and staleness |
| A30 | Change terms mid-auction | Owner calls `setFeeBps`, `setDuration`, `setSettlementTimeout`, `setMinBond`, `setSolver` | Alter live economics | Market freezes debt/penalty/collateral/value/`pendingGracePeriod`; auction freezes `feeBps`, `solver`, `settlementTimeout` at open; `setSolver` requires no active auctions | Future auctions can change; owner trust |
| A31 | Drain escrow or collateral with an owner function | `withdrawReserve`, `rescueToken`, `withdrawBond` | Steal user funds | `rescueToken` cannot touch collateral or debt; `withdrawReserve` is capped by accrued `reserve`; `withdrawBond` is solver-only and blocked during active auctions; no owner path to auction escrow | Owner can grief future terms and pause; not direct custody |
| A32 | Lock a solver's excess bond | Owner raises `minBond` | Solver cannot withdraw excess | Documented owner power; `minBond` applies to new opens but `withdrawBond` compares against the current value | Trust assumption; production timelock |
| A33 | Redirect slashed funds | Owner sets `treasury` to an attacker address | Slash remainder goes to attacker | `setTreasury` is owner-only and requires `activeAuctions == 0`; treasury is EOA-only in the MVP. A live or settled-but-unconfirmed auction pins the current treasury until it resolves | Owner can still set a malicious treasury between auctions; production multisig/timelock |
| A34 | Brick confirmation/slashing with a reverting recipient | Borrower sets a contract recipient that rejects USDC | Surplus and compensation cannot transfer | **MVP requires `borrowerRecipient` to be an EOA** at `openPosition`/`setBorrowerRecipient`; auction also checks at open | Smart accounts unsupported; production needs pull claims |
| A35 | Phishing / fake frontend | User connects to a malicious site | User approves or bids to a fake contract | `deployments.json` is the only address source; frontend reads chain IDs; README links the canonical URL; no backend | User error; testnet only |
| A36 | Dependency or build compromise | Malicious npm/Foundry dependency | Key or funds theft | Pin versions, commit lockfiles, review CI, use a hardware wallet for production; testnet keys only | Supply-chain risk; not fully eliminable |
| A37 | Bad debt | Collateral falls below `debt + penalty` | No bid at reserve; fallback unprofitable; position stuck | Out of scope for the demo; the mock price is `2,700` vs `2,310` cost; reserve and liquidation are explicit | Production needs a bad-debt auction or write-off |
| A38 | Fee-on-transfer / rebasing / blacklist token | A non-standard token is used | Accounting mismatch; transfer reverts | Fixed mock tokens; production adapter must whitelist standard tokens | Out of scope |
| A39 | Borrower has no Unichain wallet | Borrower cannot receive surplus | Surplus stuck at the recipient | Borrower chooses the recipient; frontend warns; demo uses a funded recipient; CCTP is phase 2 | Product limitation, disclosed |
| A40 | MEV on the local fallback | Bots race `liquidate` after fallback | Local liquidator captures collateral | Expected baseline; the auction is the improvement; the fallback is permissionless | No fund loss to the protocol; borrower gets zero, same as status quo |

---

## 6. Cross-chain race analysis

### 6.1 There is no atomic cross-chain transaction

Bidline is a **two-phase commit without a bridge**:

1. **Phase 1 — Base:** `settleAuction` pulls `debt + penalty` from the solver vault, clears the debt, and transfers collateral to the winner.
2. **Phase 2 — Unichain:** `confirmSettlement` pays the solver and the borrower and unlocks the bond.

The phases are linked by events and authenticated callbacks, not by a shared transaction. The auction holds all Unichain payouts in escrow until phase 2. The gap is bounded by `settlementTimeout` (90s demo / 600s production). The design is safe if phase 1 and phase 2 both land inside that window, or if phase 1 fails and the slash path runs.

The only true atomicity gap is **phase 1 succeeds but phase 2 never lands.** That is the race in §6.2.

### 6.2 Settlement vs timeout

Assume the auction settled at `t0` with a winning bid. The coordinator requests Base settlement. Two outcomes can race:

```text
t0        AuctionSettled on Unichain; state = Settled; settledAt = t0
t0 + ~2s  Reactive sees AuctionSettled; requests settleAuction on Base
t0 + ~3s  Base settleAuction succeeds; PositionSettled emitted
t0 + ~5s  Reactive sees PositionSettled; requests confirmSettlement
t0 + ~7s  Unichain confirmSettlement pays solver + borrower; state = Confirmed

Failure branch:
t0 + 90s  settlementTimeout expires (demo)
t0 + 90s  CRON requests slashSolver; or anyone calls forceSlash
t0 + 90s  state = Slashed; winner principal refundable; bond compensates borrower
```

**The dangerous interleaving:** Base `settleAuction` succeeds at `t0 + 89s`, but the `PositionSettled` event is not observed, or `confirmSettlement` reverts. At `t0 + 90s`, `slashSolver` refunds the winner's principal and compensates the borrower from the bond. The winner already has the collateral on Base. The winner is paid twice in economic terms; the solver loses the bond and possibly the Base inventory.

**Why it is unlikely in the demo:**

- Confirmation normally lands in ~2–3s, not 90s.
- `PositionSettled` is a subscribed event. The coordinator moves to `ConfirmRequested`; `_onAuctionFailed` returns for that stage, so a late failure event does not trigger a fallback.
- CRON only slashes when the stage is `Settled` and the timeout has elapsed.
- The operator watches the run; if confirmation fails, the owner can `retry` before the timeout.
- `forceSlash` is permissionless but must be called; it is not automatic.

**Why it is not eliminated:**

- The auction cannot read Base state. It cannot distinguish "Base settlement did not happen" from "Base settlement happened but the confirmation callback was lost."
- A light client or a signed attestation from a Base observer would close the gap; that is out of scope and adds a trust root.
- A longer timeout reduces the probability but increases the window in which the winner's principal and the bond are locked.

**Mitigations, ranked:**

1. **Timeout >> confirmation latency.** 90s demo / 600s production vs ~3s expected. This is the main safety margin.
2. **Stage guard.** `PositionSettled` sets `ConfirmRequested`; a late `AuctionFailed` returns. This prevents the coordinator from *initiating* a slash after a successful Base settlement, but it does not stop a direct `forceSlash` caller.
3. **CRON retry + owner retry.** Three confirmation attempts, then a manual `retry`.
4. **Operator monitoring.** The demo script alerts if `PositionSettled` is observed but `SettlementConfirmed` is not within 30s.
5. **Production: Base light client or attestation.** Require a proof that Base did not settle before slashing. Documented as roadmap, not MVP.

**Demo policy:** use `settlementTimeout = 90`, `gracePeriod = 300`, and the normal confirmation path. If a run hits the race, do not hide it: record the hashes, explain the gap, and use the fallback runbook. A disclosed race is credible; a fake success is not.

### 6.3 Local liquidation vs settlement after grace

The market blocks `liquidate` while `Pending` until `pendingSince + pendingGracePeriod`. The demo grace is `300s`; the auction is `60s`; the settlement timeout is `90s`. If the demo bot or a keeper closes at the deadline, the outcome resolves by `~150s`, leaving `150s` of buffer before local liquidation. If only CRON closes, `CLOSE_BUFFER = 120s` pushes the close to `~180s`, the slash to `~270s`, and the remaining margin to `~30s`. That is why the demo script closes the auction immediately and why the production grace is `1,800s`.

If Base settlement is stuck and the auction times out:

```text
t0        AuctionSettled (auction closed ~60s after pending)
t0 + 90s  slashSolver: winner refundable, borrower compensated, bond slashed
t0 + 90s  AuctionFailed(2); Reactive requests fallbackLiquidate
t0 + 90s  Market state = Fallback; local liquidation is allowed immediately
pendingSince + 300s  Grace expires; local liquidation was already allowed by the fallback
```

If CRON and `forceSlash` both fail, a local liquidator can call `liquidate` once the 300s grace expires while the auction is still `Settled`. The market state becomes `Liquidated`; the liquidator pays `debt + penalty` and takes the collateral. A later `settleAuction` returns because the state is not `Pending`; a later slash refunds the winner and compensates the borrower from the bond. The market is whole, the local liquidator has the collateral, the winner has a refund, and the solver pays. This is an economic anomaly, not a double seizure of collateral.

**Mitigation:** grace > auction duration + settlement timeout + buffer; CRON and `forceSlash` before grace; monitoring. The demo values satisfy this with `150s` of slack when the auction is closed at the deadline and `~30s` in the CRON-only worst case. Production uses `1,800s`.

### 6.4 Confirmation vs fallback

If Base settlement fails (unfunded vault, bad split, reverting recipient), the auction stays `Settled`. At the timeout, `slashSolver` refunds the winner and compensates the borrower, then emits `AuctionFailed(2)`. The coordinator requests `fallbackLiquidate`; the market unlocks; a local liquidator takes the collateral.

The winner does not receive collateral; the borrower receives bond compensation and loses the collateral to the local liquidator. The solver loses the bond. This is the intended failure path: the winner's principal is safe, the borrower is not worse off than local liquidation, and the market is made whole by the local liquidator.

### 6.5 Missed `AuctionOpened`

The open callback and the `AuctionOpened` event are separate cross-chain observations. The callback can succeed while the event is delayed or missed. If the coordinator treated "no `AuctionOpened` after two retries" as "the auction did not open" and requested `fallbackLiquidate`, it could unlock the Base market while a live auction has bids. A local liquidator could then seize the collateral, and the auction winner would be left with a refund instead of the collateral.

The implementation avoids that failure:

- `_onUnhealthy` sets `OpenRequested` and requests `openAuction`.
- CRON retries the open at most twice. If no `AuctionOpened` arrives, it **stops paying CRON and removes the item from the active set**; it does **not** request `fallbackLiquidate`.
- The record stays in `OpenRequested`. A later `AuctionSettled` or `AuctionFailed` is still accepted from that stage, because the auction is authoritative.
- If the auction is live and the log was missed, anyone can `close` after the deadline; the resulting `AuctionSettled`/`AuctionFailed` is handled.
- If the open truly failed, the market stays `Pending`; the frozen grace period expires and local liquidation is the fallback. No callback is required.

The trade-off is that an open failure waits for grace instead of falling back immediately. That is the correct trade: a delayed fallback is recoverable; a premature fallback against a live auction is a rug.

### 6.6 Reorgs and finality

A Base reorg after `PositionUnhealthy` can leave an auction open for a position that is healthy again. Base `settleAuction` then returns because the state is `Healthy`, the auction times out, and the solver is slashed. The same applies to a reorged `PositionSettled`: the confirmation may pay after the Base state is reverted.

**MVP assumption:** testnet finality is sufficient for the demo. **Production:** wait for a finality threshold before opening or confirming, or use a light client. This is a disclosed limitation, not a solved problem.

### 6.7 Race summary

| Race | Window | Consequence | Mitigation | Residual |
|---|---|---|---|---|
| Open vs local liquidation | Grace period | Liquidator takes collateral before auction | `Pending` blocks liquidation; grace > auction + timeout | Misconfigured grace; owner risk |
| Base settle vs Unichain timeout | `settlementTimeout` | Winner double-paid; solver slashed | Short confirmation; stage guard; CRON/owner retry | Real boundary race; disclosed |
| Local liquidation vs stuck settlement | Grace after timeout | Liquidator takes collateral; winner refunded | Slash before grace; `forceSlash` | If all keepers fail, anomaly |
| Confirm vs fallback | After Base failure | No double collateral; winner refunded | State guards; fallback unlock-only | None |
| Missed `AuctionOpened` | Between open callback and event | Premature local liquidation if fallback is requested | No fallback on unconfirmed open; late settle/fail accepted; permissionless close | Close callback may wait for a manual caller |
| Reorg | Finality window | Auction for a reverted position; slash | Destination validation; testnet assumption | Production needs finality proofs |
| Out-of-order events | Event delivery | Wasted callback | Stage guards; destination validation | No fund loss |
| Clock skew | Seconds | Early close returns | `CLOSE_BUFFER`; permissionless `close` | Manual close |

---

## 7. Economic security

### 7.1 Reserve proof

Let `D` be debt, `P` penalty, `f` the fee in bps, `BPS = 10_000`, and `R` the reserve:

```text
R = ceil((D + P) * BPS / (BPS - f))
```

For any bid `b >= R`, the fee is `fee = ceil(b * f / BPS)`. Then:

```text
b - fee = b - ceil(b * f / BPS)
        = floor(b * (BPS - f) / BPS)
        >= D + P
```

because `b >= ceil((D + P) * BPS / (BPS - f))` implies `b * (BPS - f) / BPS >= D + P`, and `D + P` is an integer. Therefore `surplus = b - D - P - fee >= 0`. The auction can never settle at a bid that fails to cover debt, penalty, and fee.

At the demo values:

```text
R = ceil(2,310 * 10,000 / 9,950) = 2,321.608041
fee at R = ceil(2,321.608041 * 50 / 10,000) = 11.608041
surplus at R = 2,321.608041 - 2,310 - 11.608041 = 0
```

At the winning bid `2,600`:

```text
fee = 13
surplus = 2,600 - 2,200 - 110 - 13 = 277
```

**Invariant I4:** no auction settles below `debt + penalty + solverFee`. **Invariant I9:** `bid = debt + penalty + fee + surplus`.

### 7.2 Bond sizing

The MVP serializes one active auction per solver:

```text
activeAuctionsBySolver[solver] == 0 before open
```

This is deliberate. A single `5,000 USDC` bond backs one auction, so the bond is not silently shared across multiple live auctions. The maximum borrower compensation on a timeout is `min(borrowerSurplus, bond)`. In the demo, `min(277, 5,000) = 277`; the remainder goes to the treasury.

If the registry later allows multiple concurrent auctions, the bond must become **per-auction** or be sized against the sum of maximum compensations:

```text
bond >= sum over active auctions of min(expectedSurplus_i, perAuctionCap)
```

Without that change, the same bond would back several auctions and the first slash would consume it. The registry is out of scope for the MVP, but this is a hard prerequisite.

**Solver capital at risk:** the Base vault (`debt + penalty`, `2,310`) plus the Unichain bond (`5,000`). In the worst case (Base settlement succeeds, confirmation fails), the solver loses both. The fee (`13` per auction) is not enough to compensate for a 7,310 loss; the bond is a security deposit, not the solver's business model. Production needs a fee market or a solver with inventory and operational incentives.

### 7.3 Winner and bidder economics

At the demo values:

| Outcome | Winner | Borrower | Protocol | Solver |
|---|---:|---:|---:|---:|
| Bidline auction at `2,600` | `+100` (collateral `2,700` − bid `2,600`) | `+277` surplus | `+110` penalty | `+13` fee |
| Local liquidation | `+390` (collateral `2,700` − cost `2,310`) | `0` | `+110` penalty | `0` |
| Auction at reserve | `+378.39` (collateral `2,700` − bid `2,321.61`) | `0` | `+110` penalty | `+11.61` fee |

The winner's profit is lower than local liquidation, but the winner receives the collateral on Base without bridging. The borrower is the main beneficiary: `277` instead of `0`.

**Bidder costs not in the table:** Base gas to receive/sell WETH, Unichain gas for bids/refunds, capital lockup during the auction, and cross-chain operational friction. The `100` gross profit can be thin for a professional bidder. The demo uses scripted bidders; the mechanism, not the profit, is the point.

### 7.4 Borrower protection

In the nominal path:

- **Auction succeeds:** `surplus >= 0`; the borrower receives `surplus` on Unichain.
- **Auction fails:** fallback local liquidation; the borrower receives `0`, exactly the status quo.
- **Solver timeout:** the borrower receives `min(surplus, bond)` compensation and the local liquidator takes the collateral; the borrower is not worse off than the status quo, and may be better.
- **Local liquidation after grace:** the borrower receives `0`; status quo.

The claim is **not** "the borrower always keeps the collateral" or "the borrower always gets the surplus." It is: "the borrower is never worse off than local liquidation in the nominal path, and captures the upside when the auction clears above the reserve." Under a compromised oracle or owner, that claim can fail; those are disclosed trust assumptions.

### 7.5 Griefing costs

| Grief | Cost to attacker | Impact | Mitigation |
|---|---|---|---|
| Fill `MAX_ACTIVE` with unhealthy positions | Position collateral + debt (free on testnet) | New positions fall back to local liquidation | Capacity event; local fallback; production rate limit/priority |
| Choose a reverting winner recipient | Gas; forgone profit | Base settlement fails; solver slashed | EOA-only recipient in MVP |
| Set a reverting borrower recipient | Gas; forgoes surplus | Confirmation/slash blocked | EOA-only recipient in MVP |
| Bid and never close | Gas; capital locked | Auction waits for someone to close | `close` permissionless; CRON |
| Withdraw bond mid-auction | Reverts | None | `activeAuctionsBySolver` |
| Spam refund withdrawals | Gas | None | Pull pattern; per-bidder |
| Force a slashing race | Timing + capital | Winner double-paid; solver loses | Timeout margin; monitoring; production proof |

---

## 8. Owner powers and key management

### 8.1 Power table

| Contract | Function | Worst case | Guard | Production fix |
|---|---|---|---|---|
| Market | `setRiskParams` | Set `penaltyBps = 0` or unsafe LTV for future positions | Bounds `maxLTV <= liquidationThreshold <= 9,500`, `penalty <= 2,000`; frozen terms protect live positions | Timelock + multisig; minimum penalty |
| Market | `setGracePeriod` | Shorten grace below auction + timeout | 30–3,600; existing `Pending` keeps `pendingGracePeriod` | Timelock; policy bounds |
| Market | `withdrawReserve` | Drain accrued penalties | `amount <= reserve`; cannot touch collateral or debt | Multisig; reserve accounting |
| Market | `rescueToken` | Rescue arbitrary tokens | Cannot rescue `collateral` or `debt` | Multisig; allowlist |
| Oracle | `setPrice` | Trigger or avoid liquidation; misprice collateral | Staleness check; owner-only; testnet mock | Chainlink/Pyth, deviation, multiple sources |
| Oracle | `setMaxStaleness` | Make price stale or fresh | 60s–7 days | Production oracle policy |
| Auction | `setFeeBps` | Raise future fees up to 10% | `<= 1,000`; live auction freezes `feeBps` | Timelock; fee cap |
| Auction | `setDuration` | Shorten future auctions | 30–3,600; `openAuction` requires equality with the reactive's configured duration and with `config.duration`; the MVP keeps duration fixed | Timelock; redeploy reactive if changed |
| Auction | `setSettlementTimeout` | Shorten future confirmation windows | 30–3,600; live auction freezes it | Timelock; policy minimum |
| Auction | `setMinBond` | Lock a solver's excess bond | `> 0`; applies at withdrawal | Timelock; solver notice |
| Auction | `setTreasury` | Redirect future slash remainder | Nonzero; EOA in MVP; `activeAuctions == 0` | Multisig; timelock |
| Auction | `setSolver` | Replace the solver when no auctions are active | `activeAuctions == 0`; old solver keeps bond | Timelock; registry |
| Reactive | `configure` | Set wrong addresses once | One-time; nonzero; chain IDs distinct | Deploy script + checks |
| Reactive | `pause` / `resume` | Stop or restore coordination | `Ownable`; pause only unsubscribes | Multisig; monitoring |
| Reactive | `retry` | Re-request a callback | Only the same authenticated callback; destination validates | Multisig; rate limit |
| Reactive | `withdraw` | Drain excess REACT | Owner-only; `SYSTEM.debt == 0` required; no user funds | Multisig; buffer policy |

**No owner function can directly transfer auction escrow, solver bond, or market collateral.** The owner can grief liveness and future terms, but custody is separated.

### 8.2 Key management

- **Testnet only.** Use dedicated wallets, never a personal mainnet key.
- **Separate keys:** deployer, market owner, auction owner, reactive owner, solver, treasury, bidder. Do not reuse one key for all roles.
- **`.env` is ignored.** `.env.example` contains names only. No secrets in the repo, CI logs, screenshots, or video.
- **Least privilege:** the solver key holds only test USDC; the owner keys hold gas.
- **Production:** 2-of-3 multisig for owner roles, a 48-hour timelock for parameter changes, a hardware wallet for the deployer, and a documented key rotation procedure.
- **Compromise drill:** if a key is suspected compromised, pause the reactive, move remaining test funds, rotate the solver/treasury if no active auctions, and disclose in the submission comments. Do not hide it.

### 8.3 Emergency semantics

`pause()` stops new coordination. It does **not** freeze user funds:

- `close` still works after the deadline.
- `forceSlash` still works after the settlement timeout.
- `withdrawRefund` still returns losing bids.
- `withdrawBond` still works when no auction is active.
- `liquidate` still works after grace or fallback.
- `confirmSettlement` still works if called by the proxy; pause only removes subscriptions, not the callback auth.

This is deliberate: an owner should be able to stop the automation without trapping users.

---

## 9. Known limitations and disclosures

| Limitation | Why it exists | Risk | Disclosure | Production path |
|---|---|---|---|---|
| Mock lending market | Deterministic demo; no live Morpho position | The `auctionPending` hook is not a real market feature | README first paragraph, JUDGES, video | Morpho/Aave adapter or a Bidline vault |
| One bonded solver | 48-hour scope | Semi-trusted; can refuse to settle; fee is thin | "One bonded solver in the MVP" | Permissionless registry, per-auction bond, fee competition |
| Testnet only | Hackathon rules and safety | No production assurance | Everywhere | Audit, mainnet, monitoring |
| No bridge / CCTP | Scope | Borrower surplus is paid on Unichain; winner collateral is on Base | LIMITATIONS, demo voiceover | CCTP or native settlement |
| Owner-set oracle | Demo needs a deterministic 10% drop | Owner can trigger or avoid liquidation | "Mock oracle; production uses Chainlink/Pyth" | Decentralized oracle, deviation guards |
| No audit or formal verification | Time | Unknown bugs | "Not audited; testnet MVP" | Audit + formal invariants |
| EOA-only recipients | Prevents a reverting contract from bricking confirmation/slashing | Smart accounts and multisigs are unsupported as recipients | LIMITATIONS | Pull-based claims or ERC-1271/2771 support |
| One active auction per solver | Bond is not shared | A second unhealthy position falls back locally | JUDGES, LIMITATIONS | Registry with per-auction bond |
| Capacity `MAX_ACTIVE = 8` | `react()` gas cap | A flood of positions falls back locally | LIMITATIONS | Priority queue, rate limits, higher gas budget |
| No bad-debt handling | Demo collateral covers cost | A market crash below `debt + penalty` leaves a stuck position | LIMITATIONS | Bad-debt auction or write-off |
| Callback infrastructure trust | Reactive/proxy are external | A proxy/system failure stops liveness | Architecture, LIMITATIONS | Multiple relayers, monitoring, fallback |
| Event data trust | Reactive cannot read origin state | A buggy/malicious market event can open a bad auction | The market is the only configured emitter; destination validates IDs and state | Light client / state proofs |
| Reorg sensitivity | No finality proofs | Auction for a reverted position; slash | LIMITATIONS | Finality threshold, light client |
| Latency claims are testnet | Public testnets | Not a production SLA | RESULTS methodology | Production benchmark |

**Never say:** "production-ready," "audited," "trustless," "atomic cross-chain," "live on Morpho," "risk-free," "guaranteed borrower protection."

**Do say:** "reference implementation," "testnet MVP," "bonded solver," "permissionless fallback," "measured on 13 live runs," "the borrower captures the surplus when the auction clears."

---

## 10. Incident response runbook

### 10.1 Severity

| Severity | Definition | Examples | Response |
|---|---|---|---|
| **SEV1** | Unauthorized fund movement or a credible path to it | Callback auth bypass; double settlement; escrow drain | Stop the demo; pause; preserve evidence; disclose; redeploy if possible |
| **SEV2** | Funds stuck or a core loop is down | Auction stuck `Settled`; confirmation failing; reactive debt; no bids | Use the fallback; retry; top up; record; disclose if the demo is affected |
| **SEV3** | UI, explorer, or evidence issue | Dashboard down; broken link; RPC slow | Use `/judge`, explorer tabs, or a backup RPC; fix before submission |

### 10.2 SEV1 — suspected unauthorized transfer

1. **Stop.** Do not send more funds to the affected contract.
2. **Pause** the reactive coordinator to stop new callbacks.
3. **Identify** the transaction, function, caller, and amount. Decode the revert or trace with `cast run`/Tenderly.
4. **Contain:** if the auction is `Open`, call `close` after the deadline or `forceSlash` if eligible; if the market is `Pending`, wait for grace and `liquidate`; withdraw refunds and bonds where allowed.
5. **Preserve evidence:** tx hashes, block numbers, logs, screenshots, `deployments.json`, and the exact commit.
6. **Disclose** in the submission comments and README limitations. Do not hide a fund loss.
7. **Fix and redeploy** only if there is time and the fix is tested; otherwise submit the honest post-mortem.

### 10.3 SEV2 — auction stuck `Open`

- Check `auction.state`, `deadline`, and `block.timestamp`.
- Anyone can call `close` after the deadline. If `close` reverts, read the error.
- If the auction has no bids or is below reserve, `close` emits `AuctionFailed(0/1)`. The coordinator requests `fallbackLiquidate`; if not, call it via the owner `retry` or wait for grace and `liquidate`.
- If the auction has a valid bid, `close` emits `AuctionSettled`; the coordinator requests Base settlement. If the callback is lost, owner `retry` or wait for the timeout/slash.

### 10.4 SEV2 — auction stuck `Settled`

- Read `auction.state`, `settledAt`, `settlementTimeout`, and `canSlash`.
- If Base settlement failed, top up the vault and ask the owner to `retry` the Base settlement before the timeout.
- If the timeout has passed, call `forceSlash`; it refunds the winner, compensates the borrower, and sends the remainder to the treasury.
- If `forceSlash` reverts because a recipient rejects USDC, check the EOA restriction; this should be caught in tests.
- After slash, the coordinator requests `fallbackLiquidate`; if not, the market stays `Pending` until grace, then `liquidate`.

### 10.5 SEV2 — Base settlement failing

- Decode the revert: `BadSplit`, `BadAuctionId`, `AlreadyPaid`, vault `MinBalance`/`NotMarket`, or a token transfer failure.
- Check the frozen terms against the callback payload: `bid == debt + penalty + fee + surplus`.
- Check the vault balance and `paid[positionId]`.
- Top up the vault; retry before the timeout. If the timeout passes, let the slash/fallback run and record the failure.
- Do not change the auction terms mid-flight.

### 10.6 SEV2 — reactive stopped or in debt

- Check `SYSTEM.debt(reactive)`, the REACT balance, and the proxy ETH balances.
- Call `coverDebt()`; top up via `depositTo`.
- Check `active`, `configured`, subscriptions, and the Lasna explorer for `react()` transactions.
- If the coordinator is misconfigured, redeploy it with the correct addresses; update `deployments.json`; re-run the loop. Do not edit the explorer.

### 10.7 SEV2 — oracle wrong or stale

- `checkHealth` reverts on stale/zero; update the price and retry.
- If the price is wrong but fresh, the owner can set the correct price; a live auction's frozen terms are unaffected.
- If the oracle is compromised, pause new `checkHealth` calls by policy (the market has no pause), disclose, and use a recorded run.

### 10.8 SEV2 — recipient cannot receive

- The MVP rejects contract recipients for borrower surplus, winner collateral, solver payment, and treasury.
- If a transfer still reverts, check the token, the address, and the balance. Use an EOA recipient.
- If a confirmation is stuck, `forceSlash` after the timeout; the winner's principal is refundable.
- Record the case; production needs pull-based claims.

### 10.9 SEV3 — frontend, RPC, or explorer

- Switch to `/judge` (fixture only, no wallet).
- Open the explorer tabs directly; the tx hashes are the proof.
- Use a backup RPC and record which one.
- If Vercel is down, run `npm run dev` locally.
- If the dashboard is unrecoverable, record the video from the explorer + terminal and explain that the UI is a viewer, not the protocol.

### 10.10 SEV3 — capacity exhaustion

- Check `CapacityExceeded` events and `activeIds.length`.
- Let terminal auctions resolve; `close`, `confirm`, `slash`, and `_removeActive` free slots.
- New positions fall back to local liquidation after grace; do not fake an auction.
- In production, add priority by value and a rate limit.

---

## 11. Pre-submission security checklist

Run this before G5. A checked box needs a command or a test, not an opinion.

- [ ] **Auth:** direct call to every callback reverts; wrong proxy reverts; wrong first arg reverts; correct proxy + reactive succeeds.
- [ ] **Replay:** `settleAuction`, `fallbackLiquidate`, `confirmSettlement`, and `slashSolver` are idempotent or safe no-ops after the terminal state.
- [ ] **Double settlement:** a position can reach `Settled` or `Liquidated` at most once; vault `paid[positionId]` is true at most once.
- [ ] **Bond:** cannot withdraw during an active auction; cannot set a new solver during an active auction.
- [ ] **Reserve:** fuzz `bid >= reserve`; assert `bid - fee >= debt + penalty`; assert `fee + surplus + debt + penalty == bid`.
- [ ] **Close:** before deadline reverts; at/after deadline succeeds; no bid and below reserve produce reasons `0`/`1`.
- [ ] **Slash:** before timeout returns/reverts as specified; after timeout refunds principal, compensates borrower, sends remainder to treasury; no double slash.
- [ ] **Oracle:** zero and stale prices cannot start an auction; frozen terms survive a price change.
- [ ] **Recipients:** contract borrower/winner/solver/treasury recipients revert with `InvalidRecipient`; EOA recipients succeed.
- [ ] **Reentrancy:** `ReentrantBidder` cannot double-withdraw or double-settle.
- [ ] **Capacity:** `MAX_ACTIVE` triggers `CapacityExceeded`; local liquidation still works after grace.
- [ ] **Gas:** `react()` paths stay under 600k in tests; callbacks under their limits; `openAuction` under 400k.
- [ ] **Secrets:** no `.env`, private keys, or seed phrases in the repo, CI, screenshots, or video.
- [ ] **Addresses:** `deployments.json` matches the deployed bytecode and the source commit.
- [ ] **Disclosures:** README, JUDGES, LIMITATIONS, and the DoraHacks description include the mock market, one solver, testnet, owner oracle, no audit, and the cross-chain race.
- [ ] **Freeze:** after G5, no contract changes; only docs, links, and dashboard fixes.

---

## 12. Disclosure language

Use these exact ideas; adapt the wording, not the facts.

**README, first screen:**

> Bidline is a testnet reference implementation of a cross-chain liquidation auction. A mock lending market on Base marks a position pending; Reactive Lasna opens an English auction on Unichain; a bonded solver settles on Base; the borrower receives the surplus on Unichain. It is not audited, not production-ready, and uses a mock market and a single bonded solver.

**JUDGES:**

> The mechanism is real and measured: 13 live runs, real tx hashes, a fallback run, a slash run, and a borrower surplus that reconciles. The market is a reference harness, the solver is singular and bonded, and the oracle is owner-set. The cross-chain settlement/confirmation gap is disclosed and bounded by the timeout.

**LIMITATIONS:**

> Bidline does not bridge. Base settlement and Unichain confirmation are two phases linked by events; a boundary race can double-pay a winner if Base settles and the confirmation never lands before the timeout. The demo minimizes it with a 90s timeout and a ~2s confirmation, and the production path is a light client or attestation. The MVP also requires EOA recipients for borrower surplus, winner collateral, solver payment, and treasury; smart accounts need pull-based claims.

**Video voiceover:**

> "This is a testnet prototype. The market is a mock, the solver is bonded and singular, and the oracle is owner-set. The point is the mechanism: the auction returns the surplus to the borrower instead of letting a local bot take it."

**DoraHacks:**

> "Reference implementation, testnet MVP, not audited. The mock market isolates the mechanism; a production adapter would map Morpho/Aave's liquidation rules and use a decentralized oracle."

---

## 13. Residual risk register

| Rank | Risk | Likelihood | Impact | Status | Owner |
|---:|---|---|---|---|---|
| 1 | Cross-chain settle/confirm race double-pays winner | Low (timeout >> latency) | High (solver bond + inventory) | Mitigated, disclosed | Contract lead |
| 2 | Owner/oracle key compromise | Low on testnet | High (griefing, forced auctions) | Accepted, disclosed | All |
| 3 | Reverting recipient bricks confirmation/slashing | Medium without guard | High (stuck bond/surplus) | Mitigated by EOA-only MVP | Contract lead |
| 4 | Solver refuses to settle / vault unfunded | Medium | Medium (slash; borrower compensated) | Mitigated by bond + fallback | Solver lead |
| 5 | Reactive/proxy outage or debt | Medium | Medium (liveness) | Mitigated by fallback + monitoring | Reactive lead |
| 6 | Capacity exhaustion / spam | Low on testnet | Medium (local fallback) | Mitigated, disclosed | Reactive lead |
| 7 | Mock market not Aave/Morpho | Certain | Credibility, not funds | Disclosed; adapter roadmap | Narrative lead |
| 8 | Bad debt below `debt + penalty` | Low in demo | High in production | Out of scope, disclosed | Contract lead |
| 9 | Reorg / finality | Low on testnet | Medium (slash) | Accepted, disclosed | All |
| 10 | No audit / unknown bug | Certain | High | Accepted, testnet only | All |

**Acceptance rule:** no residual risk in the top three may be unowned at G5. If one is still open, cut the affected feature (e.g., slash demo) rather than claim it works.

---

## 14. Security gate

The security gate is part of G1 and G5 in [`09_EXECUTION_PLAN.md`](09_EXECUTION_PLAN.md).

Pass only when:

- [ ] The pre-submission checklist in §11 is complete.
- [ ] The auth, replay, idempotency, bond, reserve, and slash tests are green.
- [ ] The invariant suite (I1–I4) is green; I5–I10 are covered by unit/integration assertions.
- [ ] The EOA recipient guard is tested for borrower, winner, solver, and treasury.
- [ ] The disclosures in §12 appear in README, JUDGES, LIMITATIONS, and the DoraHacks description.
- [ ] The residual risk register has an owner for every top-three item.
- [ ] No unresolved SEV1 issue exists.
- [ ] The code is frozen after G5; only docs, links, and dashboard fixes remain.

If the gate fails, the honest fallback is the Bidline Lite path in [`09_EXECUTION_PLAN.md`](09_EXECUTION_PLAN.md) §8.2. A smaller true demo is worth more than a larger false claim.
