# 01 — Architecture

**Purpose:** show every actor, chain, contract, event, callback, and state transition before writing code. If a flow is not in this document, it is not in the MVP.

---

## 1. System context

```mermaid
flowchart LR
    subgraph BASE["Base Sepolia · 84532"]
        BORROWER["Borrower"]
        LIQ["Local liquidator / bot"]
        MARKET["MockLendingMarket<br/>positions · oracle · auctionPending"]
        VAULT["SolverVault<br/>pre-funded USDC"]
        ORACLE["MockOracle"]
        WETH["MockWETH"]
        USDC_B["MockUSDC"]
    end

    subgraph LASNA["Reactive Lasna · 5318007"]
        REACTIVE["BidlineReactive<br/>subscriptions · routing · timers"]
    end

    subgraph UNI["Unichain Sepolia · 1301"]
        AUCTION["BidlineAuction<br/>escrow · reserve · bond"]
        BIDDERS["Bidders<br/>USDC on Unichain"]
        USDC_U["MockUSDC"]
        SOLVER["Solver<br/>bond + fee"]
        SURPLUS["Borrower recipient<br/>surplus"]
    end

    BORROWER -->|"open / repay"| MARKET
    LIQ -->|"liquidate after grace or fallback"| MARKET
    MARKET -->|"PositionUnhealthy"| REACTIVE
    REACTIVE -->|"openAuction"| AUCTION
    BIDDERS -->|"bid / escrow"| AUCTION
    AUCTION -->|"AuctionOpened / Settled / Failed"| REACTIVE
    REACTIVE -->|"settleAuction / fallbackLiquidate"| MARKET
    MARKET -->|"PositionSettled"| REACTIVE
    REACTIVE -->|"confirmSettlement / closeExpired / slashSolver"| AUCTION
    VAULT -->|"pay debt + penalty"| MARKET
    MARKET -->|"collateral"| BIDDERS
    AUCTION -->|"solver payment"| SOLVER
    AUCTION -->|"borrower surplus"| SURPLUS
    ORACLE -->|"price"| MARKET
    WETH -->|"collateral"| MARKET
    USDC_B -->|"debt liquidity"| MARKET
    USDC_U -->|"bids + bond"| AUCTION
```

### 1.1 Chain roles

| Chain | Role | Why this chain |
|---|---|---|
| Base Sepolia | The lending market, collateral, debt, solver inventory, fallback liquidation | Cheap, fast (200ms blocks), realistic DeFi home |
| Unichain Sepolia | The auction, bidder capital, solver bond, borrower surplus | Separate capital domain; proves cross-chain coordination; ~1s blocks |
| Reactive Lasna | Event subscriptions, routing, timers, callbacks | ~1s finality; event-driven; no keeper server |

### 1.2 Actors

| Actor | Trust level | Can do | Cannot do |
|---|---|---|---|
| Borrower | Untrusted | Open a position, repay, add/withdraw collateral while healthy, choose surplus recipient | Change terms during pending, seize collateral, call callbacks |
| Watcher | Permissionless | Call `checkHealth` on any unhealthy position | Mark a healthy position, bypass grace, move funds |
| Bidder | Untrusted | Bid USDC, withdraw refunds, receive collateral on Base | Bid below reserve, bid after deadline, call callbacks |
| Solver | Bonded, semi-trusted | Pre-fund Base vault, receive fee, unlock bond | Take payment without Base settlement, withdraw locked bond |
| Local liquidator | Permissionless | Liquidate after grace or fallback | Liquidate while `auctionPending` |
| Reactive contract | Protocol coordinator | Request authenticated callbacks | Move user funds, read origin state, bypass destination validation |
| Callback proxy | Trusted infrastructure | Deliver callbacks, overwrite the first argument's address field, bill gas | Forge a sender other than the reactive contract |
| Owner | Deployer / multisig | Configure, pause, retry, set risk params | Move auction escrow, change a live auction's terms, bypass auth |
| Judge | Observer | Replay, read, bid in live mode | Access privileged functions |

---

## 2. Contract map

| Contract | Chain | Holds funds | Upgradeable | Purpose |
|---|---|---|---|---|
| `MockWETH` | Base | No (test token) | No | 18-decimal collateral |
| `MockUSDC` | Base | No (test token) | No | 6-decimal debt and liquidity |
| `MockOracle` | Base | No | No | Owner-set price with staleness |
| `MockLendingMarket` | Base | Yes: collateral + USDC liquidity + reserve | No | Position state machine, health, settlement, fallback |
| `SolverVault` | Base | Yes: solver USDC | No | Pre-funded settlement inventory |
| `BidlineAuction` | Unichain | Yes: bid escrow + solver bond | No | English auction, payout, slashing |
| `BidlineReactive` | Lasna | No user funds; holds REACT for fees | No | Subscriptions, routing, timers, callbacks |
| `MockUSDC` | Unichain | No (test token) | No | Bids, bond, surplus |

**Why non-upgradeable:** a 48-hour MVP with upgradeable proxies adds admin risk, storage-layout risk, and verification complexity. Immutable contracts with one-time `configure` functions are easier to audit, verify, and explain.

---

## 3. End-to-end sequence: success

```mermaid
sequenceDiagram
    autonumber
    participant B as Borrower
    participant M as MockLendingMarket (Base)
    participant R as BidlineReactive (Lasna)
    participant A as BidlineAuction (Unichain)
    participant D1 as Bidder 1
    participant D2 as Bidder 2
    participant D3 as Bidder 3
    participant V as SolverVault (Base)
    participant S as Solver

    B->>M: openPosition(1 WETH, 2200 USDC, recipient)
    Note over M: price 3000; health 1.09
    M-->>M: oracle drops to 2700; health 0.9818
    M->>M: checkHealth(positionId)
    M-->>R: PositionUnhealthy(positionId, debt, penalty, collateral, value)
    Note over M: state = Pending; local liquidation blocked
    R->>A: callback openAuction(...)
    A-->>R: AuctionOpened(auctionId, reserve, deadline)
    D1->>A: bid(2400, recipient1)
    D2->>A: bid(2500, recipient2)
    D3->>A: bid(2600, recipient3)
    Note over A: highest 2600 >= reserve 2321.608041
    A->>A: close(auctionId)
    A-->>R: AuctionSettled(auctionId, 2600, winner3)
    R->>M: callback settleAuction(positionId, winner3, 2600, fee, surplus)
    M->>V: pay(positionId, 2200 + 110)
    V-->>M: 2310 USDC
    M->>D3: 1 WETH collateral
    M-->>R: PositionSettled(positionId, bid, repaidAmount, fee, surplus)
    R->>A: callback confirmSettlement(auctionId)
    A->>S: 2323 USDC (debt + penalty + fee)
    A->>B: 277 USDC surplus
    A-->>R: SettlementConfirmed(auctionId, 2323, 277)
    Note over A: bond unlocked; state Confirmed
```

### 3.1 Transaction-by-transaction

| Step | Chain | Caller | Function | Event | Why it matters |
|---:|---|---|---|---|---|
| 1 | Base | Borrower | `openPosition` | `PositionOpened` | Creates the loan |
| 2 | Base | Owner | `MockOracle.setPrice(2700e6)` | `PriceUpdated` | Creates the unhealthy state |
| 3 | Base | Watcher | `checkHealth(positionId)` | `PositionUnhealthy` | Starts the clock; blocks local liquidation |
| 4 | Lasna | System | `BidlineReactive.react(log)` | `CallbackRequested` | Routes the event |
| 5 | Unichain | Callback proxy | `BidlineAuction.openAuction(...)` | `AuctionOpened` | Opens global bidding |
| 6 | Unichain | Bidders | `bid(auctionId, amount, recipient)` | `BidPlaced` | Price discovery and escrow |
| 7 | Unichain | Anyone | `close(auctionId)` | `AuctionSettled` | Chooses the winner |
| 8 | Lasna | System | `BidlineReactive.react(log)` | `CallbackRequested` | Routes the outcome |
| 9 | Base | Callback proxy | `MockLendingMarket.settleAuction(...)` | `PositionSettled` | Clears debt; moves collateral |
| 10 | Lasna | System | `BidlineReactive.react(log)` | `CallbackRequested` | Routes the confirmation |
| 11 | Unichain | Callback proxy | `BidlineAuction.confirmSettlement(...)` | `SettlementConfirmed` | Pays solver and borrower; unlocks bond |

**Seven transactions define the economic loop** (3, 5, 6, 7, 9, 11, plus the oracle/position setup). The demo video shows all of them.

---

## 4. End-to-end sequence: failed auction and fallback

```mermaid
sequenceDiagram
    autonumber
    participant M as MockLendingMarket (Base)
    participant R as BidlineReactive (Lasna)
    participant A as BidlineAuction (Unichain)
    participant L as Local liquidator

    M-->>R: PositionUnhealthy
    R->>A: openAuction(...)
    A-->>R: AuctionOpened(deadline)
    Note over A: no bid, or highest bid < reserve
    A->>A: close(auctionId)
    A-->>R: AuctionFailed(auctionId, reason)
    Note over A: all bids refundable
    R->>M: callback fallbackLiquidate(positionId, auctionId)
    M->>M: state = Fallback; auctionPending = false
    M-->>R: FallbackEnabled(positionId, auctionId)
    L->>M: liquidate(positionId)
    M->>M: pull debt + penalty; transfer collateral
    M-->>L: Liquidated(positionId, debt, penalty, collateral)
```

### 4.1 Failure reasons

| `reason` | Meaning | Bid treatment | Base treatment |
|---:|---|---|---|
| `0` | No bid | Nothing escrowed | `fallbackLiquidate` → local liquidation |
| `1` | Highest bid below reserve | Highest bid added to refundable | `fallbackLiquidate` → local liquidation |
| `2` | Solver timeout after a settled auction | Winner principal refundable; bond compensates borrower | `fallbackLiquidate` → local liquidation |

### 4.2 Why `fallbackLiquidate` is unlock-only

The callback cannot safely pull USDC from an arbitrary liquidator: the liquidator may not have approved the market, and a failing transfer would block the callback. Instead:

1. Reactive unlocks the position.
2. Anyone can call `liquidate`.
3. The demo bot calls it immediately; the fallback is visible as two transactions.

This keeps the callback cheap, permissionless, and impossible to grief.

---

## 5. End-to-end sequence: solver timeout and slashing

```mermaid
sequenceDiagram
    autonumber
    participant R as BidlineReactive (Lasna)
    participant A as BidlineAuction (Unichain)
    participant M as MockLendingMarket (Base)
    participant W as Winner
    participant B as Borrower recipient
    participant T as Treasury

    Note over A: AuctionSettled; solver payment escrowed
    R->>M: settleAuction(...)
    Note over M: solver vault unfunded or callback fails
    M--xA: no PositionSettled
    Note over R: CRON sees settlement timeout
    R->>A: callback slashSolver(auctionId)
    A->>W: refund principal (refundable)
    A->>B: compensation from bond (up to surplus)
    A->>T: remainder of bond
    A-->>R: AuctionFailed(reason=2)
    R->>M: fallbackLiquidate(...)
    M->>M: state = Fallback
    Note over M: local liquidation proceeds
```

**Race note:** if Base settlement succeeds just as the timeout fires, the winner could receive both collateral and a refund. The design minimizes this with a 90s demo / 600s production timeout, a confirmation hop that normally lands in ~2s, and a reactive stage that moves to `ConfirmRequested` when `PositionSettled` is observed so a late failure event does not trigger a fallback. The remaining boundary race — including a direct `forceSlash` — is disclosed in [`10_RISK_AND_SECURITY.md`](10_RISK_AND_SECURITY.md). It is not solved with a bridge in the MVP.

---

## 6. State machines

### 6.1 Market position

```mermaid
stateDiagram-v2
    [*] --> Healthy: openPosition
    Healthy --> Healthy: repay / add collateral / withdraw collateral
    Healthy --> Pending: checkHealth (HF < 1)
    Pending --> Settled: settleAuction callback
    Pending --> Fallback: fallbackLiquidate callback
    Pending --> Liquidated: liquidate after grace
    Fallback --> Liquidated: liquidate
    Settled --> [*]
    Liquidated --> [*]
```

| State | Local liquidation | Repay | Collateral changes | Settlement callback |
|---|---|---|---|---|
| `Healthy` | No (requires pending) | Yes | Yes, health-checked | No |
| `Pending` | Only after grace | No | No | Yes |
| `Fallback` | Yes | No | No | No (returns) |
| `Settled` | No | No | No | No (returns) |
| `Liquidated` | No | No | No | No (returns) |

**Frozen terms:** on `Healthy → Pending`, the market stores `auctionDebt`, `auctionPenalty`, `auctionCollateral`, `auctionCollateralValue`, and `pendingGracePeriod`. All later settlement, fallback, and liquidation math uses these values. This prevents governance or oracle changes from altering a live auction. The auction separately freezes `feeBps`, `solver`, and `settlementTimeout` at open.

### 6.2 Auction

```mermaid
stateDiagram-v2
    [*] --> None
    None --> Open: openAuction callback
    Open --> Open: bid / anti-snipe extension
    Open --> Settled: close with bid >= reserve
    Open --> Failed: close with no bid or bid < reserve
    Settled --> Confirmed: confirmSettlement callback
    Settled --> Slashed: slashSolver after timeout
    Slashed --> [*]
    Confirmed --> [*]
    Failed --> [*]

    state Settled {
        [*] --> Escrowed
        Escrowed --> Escrowed: winner principal + payout held
    }
```

| State | Bids | Refunds | Payouts | Bond |
|---|---|---|---|---|
| `Open` | Accepted | Outbid amounts withdrawable | None | Locked |
| `Settled` | Closed | Losing bids withdrawable | Escrowed | Locked |
| `Confirmed` | Closed | Losing bids withdrawable | Solver + borrower paid | Unlocked |
| `Failed` | Closed | All bids withdrawable | None | Unlocked |
| `Slashed` | Closed | Winner principal + losing bids withdrawable | Borrower compensation | Slashed |

### 6.3 Reactive coordinator

```mermaid
stateDiagram-v2
    [*] --> None
    None --> OpenRequested: PositionUnhealthy
    OpenRequested --> Open: AuctionOpened
    OpenRequested --> Failed: open retries exhausted
    Open --> Settled: AuctionSettled
    Open --> Failed: AuctionFailed
    Settled --> Confirmed: PositionSettled
    Settled --> Failed: AuctionFailed(reason=2)
    Confirmed --> [*]
    Failed --> [*]
```

The coordinator's stage is a **cache of observed events**, not an authority. Every destination contract re-validates its own state. If the cache is wrong, the worst case is a wasted callback, not a lost fund.

---

## 7. Event and callback topology

```mermaid
flowchart LR
    subgraph BASE["Base Sepolia"]
        M["MockLendingMarket"]
        M1["PositionUnhealthy"]
        M2["PositionSettled"]
        M --> M1
        M --> M2
    end

    subgraph LASNA["Reactive Lasna"]
        R["BidlineReactive"]
        R1["react() routes topic0"]
        R2["tracked[auctionId]"]
        R --> R1 --> R2
    end

    subgraph UNI["Unichain Sepolia"]
        A["BidlineAuction"]
        A1["AuctionOpened"]
        A2["AuctionSettled"]
        A3["AuctionFailed"]
        A --> A1
        A --> A2
        A --> A3
    end

    M1 -->|"1 · openAuction"| A
    A1 -->|"2 · track deadline"| R
    A2 -->|"3 · settleAuction"| M
    A3 -->|"4 · fallbackLiquidate"| M
    M2 -->|"5 · confirmSettlement"| A
    R -.->|"CRON · closeExpired / slashSolver"| A
```

### 7.1 Subscription table

| # | Origin chain | Contract | Topic0 | Purpose | Callback |
|---:|---|---|---|---|---|
| 1 | Base `84532` | Market | `PositionUnhealthy` | Open the auction | `openAuction` on Unichain |
| 2 | Unichain `1301` | Auction | `AuctionOpened` | Track deadline | None |
| 3 | Unichain `1301` | Auction | `AuctionSettled` | Settle on Base | `settleAuction` on Base |
| 4 | Unichain `1301` | Auction | `AuctionFailed` | Fall back | `fallbackLiquidate` on Base |
| 5 | Base `84532` | Market | `PositionSettled` | Confirm and pay | `confirmSettlement` on Unichain |
| 6 | Lasna `5318007` | CRON | `CRON_TOPIC0` | Timeout checks | `closeExpired` / `slashSolver` on Unichain |

All subscriptions use equality filters. Topics 1–3 are `REACTIVE_IGNORE` in the MVP; the contract re-checks `chainId`, `contractAddress`, and `topic0` in `react()`. The MVP uses one market and one auction, so per-position topic filtering would add configuration surface without reducing work.

---

## 8. Trust boundaries

```mermaid
flowchart TB
    subgraph UNTRUSTED["Untrusted"]
        B["Borrower"]
        L["Liquidator"]
        D["Bidder"]
        W["Watcher"]
    end

    subgraph BONDED["Bonded / semi-trusted"]
        S["Solver"]
    end

    subgraph PROTOCOL["Protocol"]
        M["Market"]
        A["Auction"]
        R["Reactive"]
    end

    subgraph INFRA["Trusted infrastructure"]
        P1["Base callback proxy"]
        P2["Unichain callback proxy"]
        SY["Reactive system"]
    end

    B --> M
    L --> M
    D --> A
    W --> M
    S --> A
    S --> M
    R --> P1
    R --> P2
    SY --> R
    P1 --> M
    P2 --> A
```

### 8.1 Authorization matrix

| Function | Caller | Check |
|---|---|---|
| `MockLendingMarket.checkHealth` | Anyone | Position unhealthy; oracle fresh |
| `MockLendingMarket.settleAuction` | Base callback proxy | `onlyServiceProvider` + `onlyCallbackSender(reactive)` + auctionId match + state Pending |
| `MockLendingMarket.fallbackLiquidate` | Base callback proxy | Same auth; state Pending |
| `MockLendingMarket.liquidate` | Anyone | Pending past grace, or Fallback |
| `SolverVault.pay` | Market only | `msg.sender == market`; `!paid[positionId]` |
| `BidlineAuction.openAuction` | Unichain callback proxy | Auth + auctionId hash + state None + solver bonded |
| `BidlineAuction.confirmSettlement` | Unichain callback proxy | Auth + state Settled + positionId match |
| `BidlineAuction.slashSolver` callback | Unichain callback proxy | Auth + state Settled + timeout |
| `BidlineAuction.close` | Anyone | State Open + deadline passed |
| `BidlineAuction.forceSlash` | Anyone | State Settled + timeout |
| `BidlineReactive.react` | Reactive system | `onlySystem` |
| `BidlineReactive.configure` | Owner | One-time; nonzero addresses; chain IDs |
| `BidlineReactive.pause` | Owner | Unsubscribes all; no fund movement |

### 8.2 What each contract can and cannot do

| Contract | Can | Cannot |
|---|---|---|
| Market | Move its own collateral and liquidity; call vault; emit events | Call the auction; mint tokens; change a live auction's terms |
| Vault | Pay the market for a specific position | Pay anyone else; pay twice for the same position |
| Auction | Hold escrow and bond; pay solver, borrower, refunds, treasury | Move Base collateral; mark a position settled; call the market except through Reactive |
| Reactive | Request callbacks; track events; retry | Move user funds; forge a callback sender; read Base or Unichain state |
| Owner | Configure, set risk params, pause, retry | Bypass callback auth; move escrow; change a live auction's frozen terms |

**Recipient safety:** the MVP rejects contract addresses for the borrower surplus recipient, the winner collateral recipient, the solver payment recipient, and the treasury (`InvalidRecipient`). A reverting contract at one of those addresses could otherwise brick confirmation or slashing. Smart accounts and multisigs are a production requirement, implemented with pull-based claims rather than direct transfers. See [`10_RISK_AND_SECURITY.md`](10_RISK_AND_SECURITY.md) §9.

---

## 9. Data model

### 9.1 Market position

```solidity
struct Position {
    address borrower;
    address borrowerRecipient;   // Unichain recipient of surplus
    uint256 collateralAmount;    // WETH, 18 decimals
    uint256 debtAmount;          // USDC, 6 decimals
    uint256 auctionDebt;         // frozen at checkHealth
    uint256 auctionPenalty;      // frozen at checkHealth
    uint256 auctionCollateral;   // frozen at checkHealth
    uint256 auctionCollateralValue; // frozen USD value at checkHealth
    uint256 pendingSince;
    uint256 pendingGracePeriod;     // frozen at checkHealth
    PositionState state;
}
```

### 9.2 Auction

```solidity
struct Auction {
    uint256 auctionId;
    uint256 positionId;
    address market;
    address borrower;
    address collateralAsset;
    address debtAsset;
    address borrowerRecipient;
    address solver;
    uint256 debtAmount;
    uint256 penaltyAmount;
    uint256 feeBps;              // frozen at open
    uint256 collateralAmount;
    uint256 collateralValue;
    uint256 reservePrice;
    uint256 highestBid;
    address highestBidder;
    address winnerRecipient;
    uint256 solverFee;
    uint256 borrowerSurplus;
    uint64 deadline;
    uint64 settledAt;
    uint8 extensions;
    AuctionState state;
}
```

### 9.3 Reactive tracking

```solidity
struct Tracked {
    uint256 positionId;
    address borrower;
    uint256 debtAmount;
    uint256 penaltyAmount;
    uint256 collateralAmount;
    uint256 collateralValue;
    address collateralAsset;
    address debtAsset;
    address borrowerRecipient;
    address winner;
    address winnerRecipient;
    uint256 winningBid;
    uint256 solverFee;
    uint256 borrowerSurplus;
    uint256 reservePrice;
    uint64 openRequestedAt;
    uint64 deadline;
    uint64 settledAt;
    uint64 lastRequestAt;
    uint8 openAttempts;
    uint8 confirmAttempts;
    Stage stage;
}
```

### 9.4 Identifier derivation

```solidity
auctionId = uint256(keccak256(abi.encode(baseChainId, market, positionId)));
```

- Deterministic across chains.
- No counter synchronization.
- The auction validates the hash on open.
- The market validates the hash on settlement.
- The reactive computes it from the event and its configured market/chain.

---

## 10. Latency budget

| Segment | Expected | Measurement |
|---|---:|---|
| Base event → Reactive detection | 0.8–1.2s | Base and Lasna block timestamps |
| `react()` execution | 0.1–0.3s | Reactscan receipt |
| Callback → Unichain auction open | 0.8–1.2s | Unichain block timestamp |
| **Unhealthy → auction open** | **1.8–2.7s** | `t2 − t0` |
| Auction duration | 60s demo / 300s production | Policy, not latency |
| Close → Reactive detection | 0.8–1.2s | Unichain and Lasna timestamps |
| Callback → Base settlement | 0.8–1.2s | Base block timestamp |
| Base settlement execution | 0.2–0.6s | Receipt |
| **Close → settled** | **1.8–3.0s** | `t4 − t3` |
| Base settled → Unichain confirm | 1.8–3.0s | `t5 − t4` |
| **Coordination total, excluding bidding** | **5–8s** | `open + settle + confirm` |

### 10.1 Timestamp resolution

- Base Sepolia produces 200ms blocks but EVM block timestamps are in **seconds**. On-chain latency claims have 1-second granularity.
- Unichain Sepolia and Lasna are ~1s; same granularity.
- The script also records `Date.now()` when it observes each event. Report this as **client-observed latency** and label it separately.
- Never mix granularities in one number. The README table has two columns: `on-chain (block ts)` and `client (ms)`.

### 10.2 What counts as "coordination"

```text
coordination = open + settle + confirm
```

- Excludes the bidding window (policy).
- Excludes position creation and oracle update (setup).
- Includes only the three cross-chain hops and the destination execution.

---

## 11. Design decisions and alternatives

### 11.1 English auction, not Dutch

| Option | Why not |
|---|---|
| Dutch | One price, less visible competition, harder to show a bidding war in 60 seconds |
| Sealed bid | Needs a commit-reveal cycle; too slow for the demo; harder to explain |
| English | Visible bids, simple escrow, anti-sniping, compelling dashboard |

English also produces the strongest money shot: three bids climbing, the borrower surplus rising with each bid.

### 11.2 Pre-liquidation hook, not post-liquidation auction

| Option | Why not |
|---|---|
| Post-liquidation auction | The local bot already captured the upside; the borrower has nothing to recover |
| Pre-liquidation hook | The auction happens before seizure; the borrower keeps the surplus; the protocol keeps its penalty |
| Bidline Vault | The realistic adoption path when a protocol cannot add a hook |

The mock market is the reference implementation of the hook. The README is explicit that Morpho/Aave need a vault or governance change.

### 11.3 Bonded solver, not a bridge

| Option | Why not |
|---|---|
| Atomic bridge | No shared validator set; adds latency and a dependency; does not answer "who repays on Base" |
| CCTP | Moves USDC but not the debt repayment; adds latency; phase 2 for surplus delivery |
| Bonded solver | Pre-funded inventory, immediate Base settlement, bond recourse, fee competition later |

The solver is neutral on collateral price. It is paid for settlement liquidity, not market risk.

### 11.4 Escrow all payouts until confirmation

| Option | Why not |
|---|---|
| Pay solver at close | Solver can take the fee and skip Base settlement |
| Pay borrower at close | Clawback is impossible if settlement fails |
| Pay at confirmation | Funds move once, after the Base event; confirmation hop is load-bearing |

This is the most important safety refinement over the strategy draft.

### 11.5 One solver, one market, one collateral type

| Option | Why not |
|---|---|
| Multi-solver registry | Fee competition is a product; 48 hours is a mechanism proof |
| Multi-market | Auction ID and adapter complexity; no demo benefit |
| Multi-collateral | Math and oracle complexity; no demo benefit |

The data model leaves room for all three. The MVP proves one path end to end.

---

## 12. Failure and recovery matrix

| Failure | Detection | Automatic response | Manual response |
|---|---|---|---|
| Reactive callback never arrives | No `AuctionOpened` after 60s | CRON retries open twice, then stops; no premature fallback | Owner `retry(auctionId)`; check Unichain for a live auction before relying on grace; otherwise liquidate after grace |
| Auction open callback reverts | No `AuctionOpened` | CRON retry twice, then stops | Owner retry; fix funding/gas; grace fallback |
| `AuctionOpened` log missed | Auction live, coordinator still `OpenRequested` | Late `AuctionSettled`/`AuctionFailed` still accepted | Anyone can `close` after the deadline; grace fallback |
| No bids | Deadline passes | Anyone `close`; `AuctionFailed(0)`; fallback | Lower reserve in a later run |
| Bid below reserve | Deadline passes | `AuctionFailed(1)`; bid refundable; fallback | Explain reserve policy |
| Base settlement callback reverts | No `PositionSettled` | CRON `slashSolver` after timeout; `AuctionFailed(2)`; fallback | Fix vault funding; retry settle if before timeout |
| Confirm callback reverts | No `SettlementConfirmed` | CRON retries `confirmSettlement` | Owner retry; funds remain safe in auction |
| Reactive debt | Reactscan shows debt; reactions stop | `coverDebt()` | Fund via `SYSTEM.depositTo` |
| Callback contract debt | Callback fails | Fund via proxy `depositTo` | Top up before every run |
| Oracle stale | `checkHealth` reverts | None | Update price; retry |
| Solver withdraws inventory | Vault balance < debt + penalty | Settlement reverts; slash | Bond covers compensation; disclose |
| Testnet RPC down | Scripts time out | Use backup RPC | Record later; use backup run |

---

## 13. Glossary

| Term | Meaning |
|---|---|
| Auction | English auction on Unichain for one unhealthy position |
| Auction ID | Deterministic hash of base chain, market, and position ID |
| Borrower recipient | Unichain address chosen by the borrower to receive surplus |
| Confirmation | Unichain payout and bond unlock after Base settlement |
| Coordination latency | Open + settle + confirm, excluding bidding |
| Frozen terms | Debt, penalty, collateral, value, and grace captured at `checkHealth`; fee, solver, and settlement timeout captured at auction open |
| Grace period | Window during which local liquidation is blocked |
| Local liquidation | Full-seizure liquidation: repay debt + penalty, receive all collateral |
| Pending | Market state after `checkHealth`; local liquidation blocked |
| Reserve | Minimum bid: debt + penalty + solver fee |
| Settlement | Base market clears debt and moves collateral to the winner |
| Solver | Bonded agent that pre-funds Base inventory and earns the fee |
| Surplus | `bid − debt − penalty − solverFee` |
| Winner profit | `collateralValue − bid` |

---

## 14. Architecture gate

Before writing contract code, confirm:

- [ ] Every contract in the map has a chain and a responsibility.
- [ ] Every state transition has a trigger, a guard, and an event.
- [ ] Every callback has a first `address` argument and both auth modifiers.
- [ ] Every cross-chain hop is represented in the subscription table.
- [ ] The success, failure, and timeout sequences are understood by the whole team.
- [ ] The latency budget is measurable with the planned timestamps.
- [ ] The trust boundary table matches the access control matrix.
- [ ] The design decisions are recorded in `00_SCOPE.md`.

Proceed to [`02_CONTRACTS.md`](02_CONTRACTS.md).
