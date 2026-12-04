# Bidline
## The cross-chain liquidation auction that returns the surplus to borrowers

**Reactive Omni Buildathon — strategic analysis and winning plan**
Prepared 3 December 2026 · Submission deadline 5 December 2026, 20:00 UTC

---

## 1. Executive Summary

**Enter Every Second Counts (ECC) with Bidline.**

After reviewing all 319 public submissions, the track briefs, the judging criteria, and more than 60 of the strongest repositories, the evidence points to one conclusion: ECC has the highest prize, the clearest mechanism-level gap, and the best story. The field is deep, but it is crowded around a few familiar shapes — withdrawal queues, vault rebalancing, stop-losses, bridge guards, and arbitrage. No submission turns liquidation itself into a cross-chain auction. That is the opening.

**The project in one sentence:** when a loan on Base becomes unhealthy, a Reactive contract opens a global auction on Unichain in roughly two seconds; bidders compete with capital that never had to bridge; a bonded solver repays the debt on Base; the winner receives the collateral; and the borrower keeps the surplus that local liquidation bots would otherwise take.

**Why this wins on paper:**
- **A real, expensive problem.** Local liquidation is a race. The winner is whoever is fastest and best capitalized on that chain, not whoever values the collateral most. The borrower usually receives nothing above the debt and penalty. Cross-chain capital cannot compete without bridging first.
- **Reactive is structurally necessary.** The auction must open before local liquidators seize the position, and settlement must be triggered by an outcome on another chain. A keeper can be fast, but it is a centralized operator with a hot key. Reactive's ~1s finality and event-to-callback model make the auction a protocol, not a service.
- **A measurable user benefit.** In the demo scenario, a local bot would capture about $390 of value. Bidline splits that same $390 into roughly $100 for the winning bidder, $13 for the solver, and $277 for the borrower. The borrower surplus is visible, countable, and emotionally legible.
- **A demo with a villain, a hero, and a scoreboard.** The villain is the local liquidation race. The hero is the borrower. The scoreboard is the surplus counter and the three-chain latency timeline.
- **A credible 48-hour MVP.** A mock lending market with an auction-pending hook, an English auction on Unichain, a bonded solver vault on Base, a Reactive coordinator on Lasna, and a dashboard are enough to prove the mechanism end to end.

**The competition is real.** Sluice (Morpho withdrawal queue; 90 tests; 104 live loops; 1.20s median), Kairos (Uniswap V2 vault rebalancing; 258 tests; 50/50 loops; 1.4s on-chain median), and Spillway (withdrawal queue plus secondary market; 77 Foundry tests; 204 loops; 1.6s median) are excellent. Noether (bridge conservation law; 26/26 forged mints caught in ~2s), SecondLine (1.0s queue settlement; 42 tests), and Veto (human-in-the-loop stop-loss; 9 live actions) are close behind. Bidline does not beat them by writing more tests in 48 hours. It beats them by changing the mechanism they are optimizing.

**Honest odds.** If the three-chain loop is live, the dashboard is polished, 10 runs are measured, and the submission is honest about its mock-market limits, Bidline is a credible first-place entry: roughly a 20–30% chance of first and a 30–40% chance of the runner-up spot, in my judgment. That is the highest expected value of the three tracks. If the loop is not live by 4 December 18:00 UTC, the odds collapse; the plan below includes a cut-down path.

**The one-line strategy:** do not try to out-Sluice Sluice. Win by changing what the market does.

---

## 2. Winning Project

### 2.1 Name and positioning

**Bidline** — *Liquidations become global auctions. Borrowers keep the upside.*

Category: borrower-protective liquidation infrastructure for cross-chain lending markets.

Not a liquidation bot. Not a bridge. Not a yield optimizer. A neutral auction layer that any lending market can plug into.

### 2.2 The problem

When a borrower's health factor falls below 1, a liquidator repays part of the debt and seizes collateral at a fixed penalty. Three things go wrong:

1. **The borrower loses the upside.** If the collateral is worth more than the debt plus penalty, the difference goes to the liquidator, not the borrower. In volatile markets, that difference can be large.
2. **Liquidation capital is chain-local.** A bidder with USDC on Unichain cannot compete for a position on Base without bridging first. Bridging takes time; the position is gone before the capital arrives. The result is a thin bidder set and worse price discovery.
3. **The fastest bot wins, not the best valuation.** Local keepers compete on latency and capital, not on their ability to price the collateral. During stress, when many positions need liquidation at once, local capital is overwhelmed.

Existing mechanisms do not solve this. Aave and Morpho use fixed-penalty local liquidation. MakerDAO and Euler run on-chain auctions, but on a single chain, with capital that is already there. None of the 319 hackathon submissions combines liquidation with a cross-chain auction. Thirty-one submissions mention liquidation; three mention auctions; none mentions both. The closest are Dark Vault (private NFT auctions) and Dwindle (a cross-chain sale with bids), neither of which auctions debt positions.

### 2.3 The solution

Bidline inserts an auction between "the position is unhealthy" and "the position is liquidated."

1. **Detect.** A permissionless watcher (or the lending market itself) checks a position's health. If it is unhealthy, the market marks the position `auctionPending` and emits `PositionUnhealthy` with the frozen debt, penalty, collateral, collateral value, and the borrower's chosen surplus recipient. While pending, local liquidation is blocked for a grace period.
2. **Open.** A Reactive contract on Lasna sees the event and, in roughly two seconds, requests a callback to an auction contract on Unichain. The auction opens with a reserve price equal to the debt plus the standard liquidation penalty plus the solver fee.
3. **Bid.** Anyone with USDC on Unichain can bid. Bids are escrowed; outbid bidders can withdraw. The auction is an English auction with a minimum increment and anti-sniping extensions. Bidders specify a Base recipient for the collateral.
4. **Close.** After the deadline, anyone can close the auction. If the highest bid clears the reserve, the auction settles. If not, it fails and the market falls back to local liquidation.
5. **Settle.** A bonded solver, pre-funded with the debt asset and penalty on Base, repays the market's claim. The market credits the penalty to the protocol reserve, transfers the collateral to the winner's Base recipient, and emits `PositionSettled`. The solver payment and the borrower surplus stay escrowed on Unichain.
6. **Confirm.** Reactive sees `PositionSettled` on Base and calls back to Unichain to pay the solver, pay the borrower the surplus, and unlock the solver's bond. If settlement fails or times out, the winner's principal is refunded from escrow, the borrower is compensated from the bond, the bond remainder goes to the treasury, and the market falls back to local liquidation.
7. **Fallback.** If no bid clears the reserve, or the solver fails, the market's standard local liquidation runs. The borrower is never worse off than the status quo; the auction is optional upside.

### 2.4 The value split, with real numbers

Demo scenario:
- Collateral: 1 WETH at $3,000.
- Debt: 2,200 USDC.
- Liquidation threshold: 80%; the oracle drops WETH to $2,700, so health = 2,700 × 0.80 / 2,200 = 0.98.
- Standard liquidation penalty: 5% of debt = 110 USDC.
- Solver fee: 0.5% of the winning bid.
- Winning bid: 2,600 USDC.

| Recipient | Local liquidation | Bidline |
|---|---:|---:|
| Debt repaid | 2,200 | 2,200 |
| Protocol liquidation penalty | 110 | 110 |
| Solver fee | 0 | 13 |
| Borrower surplus | 0 | 277 |
| Winning bidder profit | 390 | 100 |
| **Total collateral value** | **2,700** | **2,700** |

The local bot's $390 profit is not destroyed; it is competed away. The winner still earns $100, the solver earns $13 for fronting the debt, the protocol earns the same $110 penalty, and the borrower keeps $277. That is the entire thesis in one table.

### 2.5 Why Reactive is central

A conventional keeper could, in principle, open an auction. But then the auction's fairness depends on a centralized operator with a hot key, monitoring every market on every chain. Bidline makes the auction a protocol:

- **Event-driven detection.** Reactive subscribes to the market's `PositionUnhealthy` event. No polling server, no RPC subscription to maintain, no nonce management.
- **~1s finality.** The auction must open before local liquidators act. Legacy Reactive's ~7s blocks were too slow; Omni's ~1s blocks and instant finality are what make the grace period credible.
- **Cross-chain settlement.** The auction outcome on Unichain triggers a callback on Base. Without Reactive, this requires a bridge or a relayer.
- **Multi-chain state machine.** Bidline uses five event subscriptions and six callbacks: Base → Unichain to open, Unichain → Base to settle, Unichain → Base to fall back, Base → Unichain to confirm, plus `AuctionOpened` for deadline tracking and a CRON timeout. The reactive contract is the coordinator, not a notifier.
- **Liveness fallback.** If the auction fails or the solver times out, the market's local liquidation path still works. Reactive is the fast lane, not a single point of failure.

### 2.6 Who benefits

- **Borrowers:** keep the surplus above debt, penalty, and solver fee; avoid the fixed-penalty race.
- **Lending protocols:** get a competitive auction price, the same liquidation penalty, and a fallback that preserves solvency.
- **Bidders:** access liquidation flow on another chain without bridging; bid in USDC on Unichain; receive collateral on Base.
- **Solvers:** earn a fee for providing cross-chain settlement liquidity; post a bond and compete on fee.
- **Reactive ecosystem:** a flagship demonstration of multi-chain event coordination with a measurable latency and a real economic outcome.

### 2.7 MVP versus full vision

| Layer | 48-hour MVP | Full vision |
|---|---|---|
| Lending market | Mock market with the same interface and an `auctionPending` hook | Morpho/Aave adapter or a Bidline vault that owns positions |
| Auction | English auction, reserve, min increment, anti-sniping, escrow | Dutch buy-now, sealed bids, multi-collateral lots |
| Settlement | One bonded solver, pre-funded debt and penalty, optimistic release, bond unlock | Permissionless solver registry, fee competition, insurance pool |
| Cross-chain | Base Sepolia ↔ Unichain Sepolia ↔ Reactive Lasna | Any supported origin/destination pair |
| Surplus | USDC on Unichain | CCTP-native delivery on the borrower's preferred chain |
| Pricing | Watcher-computed reserve from a Chainlink-style oracle | AI-assisted reserve and duration (future AI track) |
| Tests | 50–70 focused tests, invariants, 10 live runs | Full fork suite, audits, formal invariants |

The MVP is deliberately narrow: one collateral asset, one debt asset, one auction type, one solver. The mechanism is the point; the integrations are the roadmap.

---

## 3. What Makes It Exceptional

### 3.1 The evidence gap

The hackathon has 319 submissions:

| Track | Entries | With ≥1 tx hash | With ≥2 addresses | Prize |
|---|---:|---:|---:|---:|
| Every Second Counts | 114 | 75 | 91 | $2,000 + $250 |
| Set It and Forget It | 140 | 99 | 111 | $2,000 + $250 |
| Reactive Meets AI | 63 | 39 | 48 | $1,000 |
| Unassigned | 2 | 0 | 0 | — |

A keyword scan of every submission's name, vision, and description found:
- **31** submissions that mention liquidation.
- **3** that mention auctions: Dark Vault (private NFT auctions), Dwindle (a cross-chain sale with bids), and AlphaNexus (a trading sentinel that mentions opening-auction wicks).
- **0** that mention both liquidation and auctions.

That is the gap. Liquidation is a crowded theme; auctions are a crowded theme; their intersection is empty. Bidline occupies it.

### 3.2 The concept tournament

I generated and scored six candidate concepts. Scores are 1–5; the total is out of 35. They are judgments, not measurements.

| Concept | Track | Originality | Reactive centrality | Usefulness | Engineering | Demo | 48h feasibility | Competition gap | Total |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Bidline — cross-chain liquidation auction** | ECC | 5 | 5 | 5 | 5 | 5 | 3 | 5 | **33** |
| AI Auctioneer — neural reserve pricing for liquidations | AI | 4 | 5 | 4 | 5 | 4 | 2 | 4 | 28 |
| Sentinel Mesh — AI risk oracle network | AI | 3 | 5 | 4 | 5 | 4 | 2 | 2 | 25 |
| Proof-of-Health — bridge conservation law | ECC | 3 | 5 | 5 | 4 | 4 | 3 | 1 | 25 |
| Borrower MEV Rebate — surplus back to borrowers | ECC | 4 | 3 | 4 | 3 | 3 | 4 | 4 | 25 |
| Streamline — cross-chain cashflow automation | SIFI | 2 | 4 | 4 | 2 | 3 | 5 | 1 | 21 |

Why the others lose:
- **AI Auctioneer** is the best alternative: an on-chain MLP sets the reserve and auction duration from volatility, liquidity, and bid history. But the AI track prize is half, the model would be hard to validate in 48 hours, and the AI could be seen as decorative unless it is central to pricing. Keep it as a phase-2 extension, not the submission.
- **Sentinel Mesh** overlaps Catena and Sentinel, the two strongest AI entries. Beating them at their own game in 48 hours is unlikely.
- **Proof-of-Health** is already Noether, and Noether executes it exceptionally well (26/26 forged mints, 44 tests, live observatory). Do not attack a defended position.
- **Borrower MEV Rebate** is a subset of Bidline: it returns surplus but does not open cross-chain capital or coordinate settlement. Less ambitious, less defensible.
- **Streamline** is a personal automation builder; Rulebook has 688 tests, 23 live runs, and 32 deployed contracts. That is not a 48-hour fight.

### 3.3 Three levels of novelty

**Mechanism novelty.** Liquidation becomes an auction, not a race. The position is auctioned before it is seized, with a reserve that preserves the protocol's standard penalty.

**Economic novelty.** The borrower is a first-class beneficiary. The surplus is calculated on-chain and paid to the borrower's chosen recipient. This is a clean answer to the "liquidation MEV" critique: instead of extracting value from borrowers, Bidline competes it back to them.

**Coordination novelty.** The auction spans three chains: Base for the position, Unichain for the capital, Lasna for the coordination. The reactive contract is the state machine that opens, settles, confirms, and falls back. This is not a single-chain auction with a cross-chain notification bolted on.

### 3.4 Why it is not "a keeper with extra steps"

A keeper would need to:
- Monitor every lending market on every chain.
- Hold a hot key with liquidation rights.
- Decide when to open an auction and at what reserve.
- Manage nonces, gas, and retries across chains.
- Be trusted not to favor its own bids.

Bidline replaces that operator with an event subscription and a deterministic state machine. The watcher is permissionless; the auction is open; the solver is bonded; the fallback is permissionless. The reactive contract cannot steal funds; it can only request callbacks that the destination contracts authenticate and validate. The trust model is narrower than a keeper's.

### 3.5 Why it is not "a bridge"

Bidders do not bridge per bid. They bid in USDC on Unichain. The solver provides the cross-chain settlement liquidity from a pre-funded inventory on Base. The solver is bonded and competes on fee. This is the same pattern as intent-based trading: the user expresses an outcome, a solver provides the inventory, and the settlement is verified on-chain. It avoids the latency and failure modes of a general-purpose bridge.

### 3.6 Why it is not "a mock-only demo"

The MVP uses a mock lending market for determinism, but the loop is real:
- Real Reactive Lasna transactions.
- Real callbacks through the Base and Unichain callback proxies.
- Real USDC escrow and collateral transfers on testnets.
- Real tx hashes, timestamps, and latency measurements.
- Real solver pre-funding and bond.
- A documented adapter path to Morpho and Aave.

The mock market is a test harness, not a fake demo. The report and README will say so explicitly. Judges reward honesty about limitations; Sluice, Kairos, and Spillway all disclose theirs.

### 3.7 Judge simulation

**Technical judge (Reactive core engineer):**
> "The three-chain state machine is real: subscribe, react, callback, confirm, fallback. The callback auth is correct, the solver bond is thoughtful, and the auction-pending hook solves the front-running problem that most liquidation designs ignore. The mock market is a weakness, but the adapter path is clear. I want to see the tx hashes and the latency table. **Execution 4, Integration 5, Usefulness 5, Craft 4 — 4.5/5.**"

**DeFi judge:**
> "This is a real problem with a real beneficiary. The value-split table is compelling: the borrower keeps $277 that a local bot would take. The English auction is understandable, the reserve preserves the protocol's penalty, and the fallback means the protocol is never worse off. The open question is integration: will a lending market adopt the hook? The mock market limits the claim, but the mechanism is sound. **Execution 4, Integration 4, Usefulness 5, Craft 4 — 4.25/5.**"

**Non-technical judge:**
> "I understood it in 30 seconds: your loan gets auctioned, and you keep the extra. The dashboard shows the three chains lighting up, the bids climbing, and the surplus counter rising. The video is clear. I would click 'try it' because I do not need a wallet to replay a run. **Execution 4, Integration 4, Usefulness 5, Craft 4 — 4.25/5.**"

**Harsh judge:**
> "It is a keeper with an auction. The mock market is not Aave. Two days means shallow tests. Why would Aave not just do this? **Execution 3, Integration 4, Usefulness 4, Craft 3 — 3.5/5.**"
>
> Counter: Aave has not done it because it requires a neutral cross-chain coordination layer and a solver market; Bidline is that layer. The live three-chain loop, the bond, the fallback, and 50+ tests are enough to prove the mechanism. The mock market is disclosed, and the adapter path is concrete.

The average of these personas is about 4.1/5. That is a competitive score, not a guaranteed win. The gap between 4.1 and first place is execution: live proof, polish, and honesty.

### 3.8 Rejection risks and counters

| Risk | Likelihood | Impact | Counter |
|---|---|---|---|
| "It is just a keeper with extra steps." | High | High | Show the reactive contract as the auction state machine, not a relayer; no off-chain server; three-chain callbacks; permissionless watcher and fallback. |
| "The mock market is not a real lending market." | High | Medium | Disclose it; ship a `MorphoWatcher`/`MorphoSettlementAdapter` interface and a fork test if time; explain the vault-wrapper path. |
| "The solver is trusted." | Medium | High | Permissionless solver registry with a bond; pre-fund check; slashing; fallback; demo one solver but show the bond. |
| "Local liquidators can front-run the auction." | High | High | Market-level `auctionPending` flag and grace period; watcher sets it atomically; fallback after timeout. This is the strongest objection; answer it head-on. |
| "There are no real bidders." | High | Medium | Demo wallets, clearly labeled; open bidding UI; judges can bid with test USDC; show three competing bids. |
| "The tests are shallow." | High | Medium | 50–70 focused tests, three invariants, 10 live runs, a threat model; emphasize invariants over raw count. |
| "The latency is not measured." | Medium | High | Script + dashboard + p50/p95 table with tx hashes; measure open, settle, confirm, and total coordination latency. |
| "Cross-chain settlement is not atomic." | Medium | Medium | Optimistic release with a bond, confirmation hop, slashing, and local fallback; no user funds are unsecured beyond the bond. |
| "The borrower surplus is paid on the wrong chain." | Medium | Low | Document it; allow the borrower to choose a recipient; phase 2 uses CCTP. |
| "It is too complex for 48 hours." | High | High | Freeze scope; mock market; one solver; one auction type; cut stretch goals; submit early. |
| "Regulatory/MEV concerns." | Low | Medium | Transparent auction, borrower surplus, no private order flow, testnet demo; not legal advice. |

### 3.9 What would make me reject it

If I were a judge, I would reject Bidline if:
- The three-chain loop is not live, or the tx hashes do not show the full path.
- The auction is a thin wrapper around a single hard-coded solver with no bond or fallback.
- The borrower surplus is calculated off-chain and trusted.
- The front-running problem is ignored.
- The demo is a video of a local Anvil fork, not testnet transactions.
- The README overclaims "production-ready" and hides the mock market.

The plan below is designed to avoid every one of those failure modes.

---

## 4. Technical Architecture

### 4.1 System overview

```mermaid
flowchart LR
    subgraph BASE["Base Sepolia (84532)"]
        M["MockLendingMarket<br/>position + oracle + auctionPending"]
        SV["SolverVault<br/>pre-funded USDC"]
        O["MockOracle"]
        W["MockWETH / MockUSDC"]
    end

    subgraph LASNA["Reactive Lasna (5318007)"]
        R["BidlineReactive<br/>subscriptions + state machine"]
    end

    subgraph UNI["Unichain Sepolia (1301)"]
        A["BidlineAuction<br/>escrow + English auction + bond"]
        B["Bidders<br/>USDC on Unichain"]
    end

    M -- "PositionUnhealthy" --> R
    R -- "openAuction callback" --> A
    B -- "bid / escrow" --> A
    A -- "AuctionSettled" --> R
    R -- "settleAuction callback" --> M
    M -- "PositionSettled" --> R
    R -- "confirmSettlement callback" --> A
    SV -- "repay debt + penalty" --> M
    M -- "collateral to winner" --> B
    A -- "solver payment + borrower surplus" --> B
```

### 4.2 Chains, addresses, and constants

| Item | Value |
|---|---|
| Reactive Lasna | Chain ID `5318007`; RPC `https://lasna-rpc.rnk.dev/` |
| Reactive system contract | `0x8888888888888888888888888888888888888888` |
| Base Sepolia | Chain ID `84532`; callback proxy `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |
| Unichain Sepolia | Chain ID `1301`; callback proxy `0x775c9B990ADe401060B78D0e98684eEf8d2466C1` |
| Reactive block time | ~1s, instant finality |
| Base Sepolia block time | 200ms |
| Unichain Sepolia block time | 1s |
| Minimum callback gas | 100,000 |
| Maximum `react()` gas | 900,000 |
| Callback payload rule | First 160 bits replaced with the reactive contract address |
| Callback billing | Recipient pays in the destination chain's native token |
| Reactive billing | Reactive contract pays in REACT; any debt blocks execution |

### 4.3 Contract responsibilities

| Contract | Chain | Responsibility |
|---|---|---|
| `MockLendingMarket` | Base Sepolia | Holds collateral and debt; computes health; marks `auctionPending`; emits `PositionUnhealthy`; settles the auction; falls back to local liquidation; enforces double-settlement protection. |
| `MockOracle` | Base Sepolia | Sets the collateral price for the demo; emits `PriceUpdated`; includes a staleness check. |
| `MockWETH`, `MockUSDC` | Base Sepolia | Open-mint test assets for collateral and debt. |
| `SolverVault` | Base Sepolia | Holds the solver's pre-funded debt plus penalty; approves the market; settles the market's claim only when called by the market; tracks settlement. |
| `BidlineAuction` | Unichain Sepolia | Opens auctions; escrows bids; enforces reserve, minimum increment, and anti-sniping; closes; holds the solver payment and borrower surplus until confirmation; holds and slashes the solver bond. |
| `BidlineReactive` | Reactive Lasna | Subscribes to the five events; routes by `topic0`; validates the source; requests callbacks; tracks pending auctions; handles timeouts. |
| `MorphoWatcher` (stretch) | Base Sepolia | Reads a real Morpho position; computes health and reserve; emits `PositionUnhealthy`; demonstrates the adapter path. |
| `MorphoSettlementAdapter` (stretch) | Base Sepolia | Calls `Morpho.liquidate`; implements `onMorphoLiquidate`; transfers collateral to the winner. |

### 4.4 State machine

```mermaid
stateDiagram-v2
    [*] --> HEALTHY
    HEALTHY --> PENDING: checkHealth() finds HF < 1
    PENDING --> AUCTION_OPEN: Reactive openAuction callback
    AUCTION_OPEN --> BIDDING: first bid
    BIDDING --> BIDDING: new bid / anti-sniping extension
    BIDDING --> SETTLED: close() with bid >= reserve
    BIDDING --> FAILED: close() with no valid bid
    SETTLED --> CONFIRMED: Base PositionSettled + Reactive confirm
    SETTLED --> SLASHED: settlement timeout
    FAILED --> FALLBACK: Reactive fallbackLiquidate callback
    SLASHED --> FALLBACK: bond slashed, local liquidation
    CONFIRMED --> [*]
    FALLBACK --> [*]
```

The market stores a `PositionState` enum and a `settled` flag. The auction stores an `AuctionState` enum. Every transition is idempotent: a second callback for the same state reverts or returns early, never moves funds twice.

### 4.5 Events and subscriptions

The reactive contract holds five subscriptions (six with CRON):

| # | Origin | Event | Purpose | Callback |
|---|---|---|---|---|
| 1 | Base Sepolia | `PositionUnhealthy` | Open the auction | `openAuction(...)` on Unichain |
| 2 | Unichain Sepolia | `AuctionOpened` | Track the real deadline | None |
| 3 | Unichain Sepolia | `AuctionSettled` | Settle on Base | `settleAuction(...)` on Base |
| 4 | Unichain Sepolia | `AuctionFailed` | Fall back to local liquidation | `fallbackLiquidate(...)` on Base |
| 5 | Base Sepolia | `PositionSettled` | Confirm, pay, and unlock the bond | `confirmSettlement(...)` on Unichain |
| 6 | Reactive CRON | `Cron10` | Timeout checks | `closeExpired(...)` or `slashSolver(...)` |

Event definitions are designed so the indexed fields carry the identifiers and the data carries the amounts:

```solidity
event PositionUnhealthy(
    uint256 indexed positionId,
    address indexed borrower,
    uint256 debtAmount,
    uint256 collateralAmount,
    uint256 reservePrice,
    address collateralAsset,
    address debtAsset,
    address borrowerRecipient
);

event AuctionSettled(
    uint256 indexed auctionId,
    uint256 indexed positionId,
    address indexed winner,
    uint256 amount,
    address winnerRecipient
);

event AuctionFailed(
    uint256 indexed auctionId,
    uint256 indexed positionId
);

event PositionSettled(
    uint256 indexed positionId,
    address indexed winner,
    uint256 bidAmount,
    uint256 solverPayment,
    uint256 borrowerSurplus
);
```

`react()` routes on `log_.topic0` and `log_.chainId`, validates `log_.contract` against the known market/auction addresses, decodes only the non-indexed data, and requests one callback. It does not loop over unbounded arrays; the 900k gas cap is never at risk.

### 4.6 Callback authentication

Destination contracts inherit `AbstractCallback(callbackProxy, reactiveAddress)` and use both modifiers:

```solidity
function settleAuction(
    address reactive_,          // first 160 bits overwritten by the proxy
    uint256 positionId,
    address winner,
    address winnerRecipient,
    uint256 bidAmount
) external onlyServiceProvider onlyCallbackSender(reactive_) {
    // ...
}
```

- `onlyServiceProvider` proves the caller is the Base callback proxy.
- `onlyCallbackSender(reactive_)` proves the request came from the authorized reactive contract.
- The payload's first argument is always `address`; the proxy overwrites it. This is the most common callback bug, and the test suite includes a regression for it.
- The market also verifies the position is still unhealthy, not already settled, and that the solver vault has enough pre-funded debt before transferring collateral.

### 4.7 Auction mechanics

- **Type:** English auction with escrowed bids.
- **Reserve:** `debtAmount + liquidationPenalty + solverFee`. The market's standard penalty is preserved; the borrower surplus starts at zero at the reserve.
- **Minimum increment:** `max(1 USDC, 1% of current highest bid)`.
- **Duration:** 5 minutes in production; 60 seconds in the demo.
- **Anti-sniping:** a bid in the last 30 seconds extends the deadline by 30 seconds, up to three times.
- **Escrow:** each bid transfers USDC into the auction contract. Outbid bidders can withdraw at any time; the winner's funds remain locked until settlement.
- **Collateral recipient:** each bidder supplies a Base address. The market transfers the collateral there at settlement.
- **Borrower recipient:** supplied when the position is opened, or defaulted to the borrower's address. The surplus is paid there on Unichain.
- **Failure:** if the highest bid is below the reserve, `close()` emits `AuctionFailed`; the reactive contract triggers local liquidation; all bids are refundable.
- **No Dutch auction in the MVP:** an English auction produces visible competition and a better demo. A Dutch "buy now" price can be added later.

### 4.8 Solver model and bond

The solver is a bonded settlement agent, not a privileged operator.

- **Registration:** the MVP has one owner-set solver. The solver registers a USDC bond on Unichain; the bond must cover the largest auction it is willing to settle (5,000 USDC in the demo). A permissionless registry with fee competition is roadmap, not MVP.
- **Pre-funding:** the solver deposits the debt asset plus the liquidation penalty into `SolverVault` on Base. The market checks the vault balance before accepting a settlement.
- **Settlement:** at `AuctionSettled`, the auction does **not** pay the solver. It requests `settleAuction` on Base. The solver's vault pays `debt + penalty` to the market on Base; the market credits the penalty to the protocol reserve and transfers collateral to the winner. The solver's USDC payment and the borrower surplus remain escrowed on Unichain.
- **Confirmation:** Reactive sees `PositionSettled` on Base and calls `confirmSettlement` on Unichain. That pays the solver `debt + penalty + fee`, pays the borrower the surplus, decrements the active-auction counters, and unlocks the bond from the active-auction restriction. If the callback fails, funds stay escrowed and the owner can retry.
- **Failure:** if the solver does not settle within the timeout (90 seconds in the demo; 10 minutes in production), Reactive calls `slashSolver`. The winner's principal is refunded from bid escrow, the borrower is compensated from the solver bond (up to the surplus), and the remainder of the bond goes to the treasury. The market then falls back to local liquidation.
- **Why the solver does it:** the fee (0.5% of the bid) plus the ability to recycle capital. The solver is neutral on collateral price; it is paid for settlement liquidity, not for market risk.

### 4.9 The front-running problem and the `auctionPending` hook

This is the most important design detail. If the market allows local liquidation the moment a position becomes unhealthy, a local bot can seize it before the Reactive callback opens the auction. The auction would be a fair-weather feature.

The MVP solves it at the market level:

```solidity
function checkHealth(uint256 positionId) external {
    Position storage p = positions[positionId];
    require(!p.settled, "settled");
    require(health(p) < 1e18, "healthy");
    if (!p.auctionPending) {
        p.auctionPending = true;
        p.pendingSince = block.timestamp;
        emit PositionUnhealthy(...);
    }
}

function liquidate(uint256 positionId) external {
    Position storage p = positions[positionId];
    require(!p.auctionPending || block.timestamp > p.pendingSince + GRACE_PERIOD, "auction pending");
    // standard local liquidation
}
```

- `checkHealth` is permissionless. Anyone can trigger it; the watcher is not a trusted operator.
- While pending, local liquidation is blocked for a grace period (30 minutes in production; 5 minutes in the demo). The Reactive callback opens the auction in ~2 seconds, well inside the window. The grace period must exceed the auction duration plus the settlement timeout plus a buffer.
- If the auction fails, `fallbackLiquidate` clears the flag and runs the standard local liquidation immediately.
- If the Reactive callback never arrives, the grace period expires and anyone can liquidate locally. The market is never stuck.

For Morpho/Aave, this hook does not exist natively. The integration path is one of:
1. **Bidline Vault:** a vault that owns the position and enforces the grace period; users deposit into the vault, and the vault is the borrower. This is the most realistic near-term path.
2. **Protocol hook:** a governance-approved liquidation grace period or an auction module. Longer-term.
3. **Post-liquidation auction:** a bonded keeper liquidates first, then auctions the seized collateral; the borrower still receives the surplus above the keeper's cost. This is the fallback integration if a pre-liquidation hook is impossible.

The README will explain this honestly. The mock market is a reference implementation of the hook, not a claim that Morpho already supports it.

### 4.10 Security invariants

1. **Fund conservation:** for every auction, `sum(bids) = escrow + refunds + solverPayment + borrowerSurplus + protocolFee`.
2. **No double settlement:** a position can transition to `SETTLED` or `FALLBACK` exactly once.
3. **Collateral conservation:** the collateral transferred to the winner plus any fallback collateral equals the position's collateral.
4. **Reserve safety:** a settlement cannot occur below `debt + penalty + solverFee`.
5. **Authorization:** only the callback proxy can call callback functions, and only the authorized reactive contract can originate them.
6. **Solver solvency:** a settlement cannot occur unless the solver vault has enough pre-funded debt.
7. **Bond safety:** a solver cannot withdraw a bond that is locking an unsettled auction.
8. **Oracle safety:** a stale or zero price cannot trigger an auction or a settlement.

These become Foundry invariant tests and a `docs/THREAT_MODEL.md` table.

### 4.11 Reactive constraints and how Bidline handles them

| Constraint | Impact | Handling |
|---|---|---|
| Only event logs, no origin state reads | The reactive contract cannot query the market's health or the solver's balance | The watcher emits all needed data; the market re-validates at settlement; the solver vault is checked on Base |
| Equality-only subscriptions | No range filters or OR conditions | One subscription per event/contract; route by `topic0` and `chainId` |
| One criteria set per subscription | Cannot combine events | Four to five explicit subscriptions |
| 900k gas cap on `react()` | Cannot do heavy computation or loops | Decode fixed tuples; one callback per event; no unbounded loops |
| 100k minimum callback gas | Small gas limits are ignored | Use 300k–500k per callback; test with the real proxy |
| Callback payload first 160 bits overwritten | Auth bugs are easy | First argument is always `address`; regression test |
| Debt blocks execution | A funded contract can go silent | Fund both sides; expose `coverDebt()`; monitor balances |
| CRON bills every tick | Expensive if overused | Use CRON10 only for timeout checks; unsubscribe when idle; permissionless `close()` as a backup |
| Testnets and mainnets cannot mix | Wrong chain pairing fails | Use Base Sepolia + Unichain Sepolia + Lasna only |

### 4.12 Latency budget

| Segment | Expected | How measured |
|---|---:|---|
| Base event → Reactive detection | 0.8–1.2s | Block timestamps + Reactscan |
| `react()` execution | 0.1–0.3s | Reactscan gas/receipt |
| Callback → Unichain auction open | 0.8–1.2s | Unichain block timestamp |
| **Unhealthy → auction open** | **1.8–2.7s** | End-to-end |
| Auction duration | 60s demo / 5 min production | Policy, not latency |
| Close → Reactive detection | 0.8–1.2s | Block timestamps |
| Callback → Base settlement | 0.8–1.2s | Base block timestamp |
| Base settlement execution | 0.2–0.6s | Receipt |
| **Close → settled** | **1.8–3.0s** | End-to-end |
| Base settled → Unichain confirm | 1.8–3.0s | End-to-end |
| **Coordination total, excluding auction window** | **5–8s** | Sum of the above |

The headline number is: **auction open in ~2 seconds; full settlement in ~5–8 seconds excluding the bidding window.** That is the number the dashboard and the submission form will show.

### 4.13 Why not atomic bridging or CCTP?

Atomic cross-chain settlement is not possible without a shared validator set or a bridge. CCTP could move USDC, but it adds latency and a dependency; it does not solve the "who repays the debt on Base" problem. The bonded solver model is the pragmatic answer: the solver provides inventory, the auction provides price discovery, and the bond provides recourse. CCTP is a phase-2 improvement for the borrower's surplus delivery, not a requirement for the MVP.

### 4.14 Morpho/Aave integration path

**Morpho (Base Sepolia, `0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb`):**
- `MorphoWatcher.poke(marketId, borrower)` reads `Morpho.position` and the market's oracle; computes health; emits `PositionUnhealthy` with the frozen debt, penalty, collateral, and value.
- `MorphoSettlementAdapter` calls `Morpho.liquidate(marketId, borrower, seizedAssets, repaidAssets, data)` and implements `onMorphoLiquidate` to receive the collateral and transfer it to the winner.
- The pre-liquidation grace period requires a Bidline vault or a protocol hook; otherwise, use the post-liquidation auction model.

**Aave v3:**
- `AaveWatcher.poke(user)` reads `getUserAccountData`; emits when health < 1.
- `AaveSettlementAdapter` calls `liquidationCall(collateralAsset, debtAsset, user, debtToCover, receiveAToken)`.
- Same grace-period caveat.

The adapter is a thin layer: read health, emit event, call the protocol's standard liquidation function. The core auction and Reactive coordination do not change.

---

## 5. Killer Features

### 5.1 Global liquidation liquidity
Bidders compete in USDC on Unichain without bridging. The solver provides Base-side settlement inventory. This widens the bidder set beyond the local keepers who currently dominate.

### 5.2 Borrower surplus as a first-class output
The auction calculates `surplus = winningBid − debt − penalty − solverFee` on-chain and pays it to the borrower's chosen recipient. In the demo, the borrower keeps ~$277 that a local bot would take. This is the most legible user benefit in the entire hackathon.

### 5.3 Two-second auction opening
Reactive's ~1s finality and event-to-callback model open the auction in roughly two seconds, inside the market's grace period. A legacy 7s network would be too slow; a polling keeper would be a centralized dependency.

### 5.4 Bonded solver settlement with a real fallback
The solver posts a bond, pre-funds the debt and penalty, and is slashed if settlement fails. If the auction fails or the solver times out, the market's standard local liquidation runs. The protocol is never worse off than the status quo.

### 5.5 Transparent price discovery
Every bid is on-chain, escrowed, and visible. The reserve preserves the protocol's penalty; the competition determines the borrower's surplus. No private order flow, no privileged searcher.

### 5.6 Market-agnostic adapter
The core is a `PositionUnhealthy` event and a settlement callback. Any lending market that can emit the event and accept a repayment can plug in. Morpho and Aave adapters are thin; a Bidline vault is the near-term wrapper.

### 5.7 Live three-chain timeline
The dashboard shows Base → Lasna → Unichain → Base → Unichain as animated pulses, with timestamps and explorer links. Judges can see the coordination, not just the outcome.

### 5.8 Failure-safe by design
The `auctionPending` grace period, the solver bond, the timeout, the permissionless `close()`, and the local fallback are all designed so that a failed callback or a dead solver does not strand the position. This is the difference between a demo and a protocol.

### 5.9 Composable and extensible
The same mechanism works for ERC20 collateral, NFT collateral, RWA collateral, perps, and cross-chain debt. The auction can add Dutch buy-now, sealed bids, or AI reserve pricing later.

### 5.10 Judge mode and replay
A wallet-free replay of a recorded run, with every tx hash and latency number, means a judge can verify the loop in two minutes even if the testnet is congested. A "bid with test USDC" button lets a judge participate live.

---

## 6. Winning Demo

### 6.1 The three-minute video script

**0:00–0:20 — The villain.**
> "When your loan is liquidated, you lose the upside. A local bot repays your debt, takes your collateral, and keeps the difference. If your capital is on another chain, you cannot even compete. That is not a market. It is a race."

Visual: a health factor dropping, a local bot seizing the position, a borrower balance of $0 surplus.

**0:20–0:40 — The idea.**
> "Bidline turns liquidation into a global auction. Reactive opens it in two seconds, bidders compete from another chain, and the borrower keeps the surplus."

Visual: three-chain diagram; the words "Base → Reactive → Unichain" animate.

**0:40–1:40 — The live run.**
> "Here is a real position on Base: 1 WETH, 2,200 USDC of debt. The oracle drops. Health factor 0.98. Watch the timeline."

Visual: dashboard; Base event; Lasna react; Unichain auction opens; three bids climb; countdown; close; Base settlement; Unichain confirmation; surplus counter rises to $277.

> "The borrower just kept $277 that would have gone to a local bot. The winner still made $100. The solver earned $13. The protocol got the same $110 penalty."

Visual: the value-split table animates.

**1:40–2:10 — The proof.**
> "Every hop is a real transaction. Here are the hashes: Base origin, Lasna react, Unichain callback, Base settlement, Unichain confirmation. The auction opened in 2.1 seconds. Full settlement took 5.4 seconds, excluding the 60-second bidding window."

Visual: three explorer tabs; timestamps; a latency table.

**2:10–2:30 — The safety.**
> "If no bid clears the reserve, the auction fails and the market falls back to local liquidation. The borrower is never worse off. The solver is bonded; if it fails, the bond is slashed."

Visual: a failed auction run; fallback path; bond slashing.

**2:30–2:50 — The vision.**
> "Today, Bidline works with a reference lending market. Next: Morpho and Aave adapters, a permissionless solver registry, and surplus delivery on any chain. Liquidations should not be a race. They should be an auction."

Visual: adapter diagram; roadmap.

**2:50–3:00 — The call to action.**
> "Try the judge mode. Replay a run, place a bid, check the hashes. Bidline — liquidations become global auctions."

### 6.2 Dashboard layout

- **Left column:** position card — collateral, debt, health factor, oracle price, `auctionPending` status.
- **Center:** three-chain timeline — Base, Lasna, Unichain; each step with a timestamp and explorer link; animated pulse as the state advances.
- **Right column:** auction panel — reserve, current bid, minimum next bid, bidder count, countdown, "Bid" button, "Get test USDC" button.
- **Bottom:** value-split bar — debt, penalty, solver fee, borrower surplus, winner profit; a live surplus counter; a latency chart.
- **Top:** "Judge mode" — replay the latest run; "Live mode" — connect a wallet and bid.

### 6.3 The money shot

The surplus counter rising from $0 to $277 while the borrower's address is highlighted. This is the image that should be in the README, the DoraHacks thumbnail, and the X post.

### 6.4 The proof shot

Three explorer tabs side by side:
1. Base `PositionUnhealthy` tx.
2. Lasna `react()` tx with the `openAuction` callback request.
3. Unichain `AuctionOpened` tx.
Then the settlement triplet:
4. Unichain `AuctionSettled`.
5. Base `PositionSettled`.
6. Unichain `SettlementConfirmed`.

### 6.5 The failure shot

A second run with a reserve above the market: `AuctionFailed` → Base `FallbackLiquidated`. This proves the system is robust, not a fair-weather demo. It also answers the "what if no one bids?" question before a judge asks it.

### 6.6 Recording checklist

- 1080p, 30fps, clear voiceover, captions.
- No dead air; every claim has a visual.
- Show real tx hashes; never fake a number.
- Keep the video under 3:00; target 2:45.
- Record a backup run in case the testnet is down.
- Put the video on YouTube (unlisted or public) and embed it in the README.
- Add a 10-second GIF of the surplus counter for the DoraHacks thumbnail and X post.

---

## 7. Competitive Advantage

### 7.1 Track ranking

| Rank | Track | Prize | Entries | Top-end strength | Differentiation gap | 48h feasibility | Expected value |
|---|---|---:|---:|---|---|---|---|
| **1** | **Every Second Counts** | **$2,000 + $250** | **114** | **Very high:** Sluice, Kairos, Spillway, Noether | **High:** no liquidation auction | **Medium** | **Highest** |
| 2 | Reactive Meets AI | $1,000 | 63 | Very high: Catena, Sentinel | Low: credit and stop-loss are taken | Medium-low | Medium |
| 3 | Set It and Forget It | $2,000 + $250 | 140 | Extreme: Rulebook, Handshake, Tripwire | Very low: automation builder is dominated | High | Low |

**Why ECC:** it pays the most, it rewards exactly what Reactive Omni is best at (sub-second coordination), and it has the only mechanism-level gap that is both real and demoable in 48 hours. SIFI is a builder-software fight against a 688-test incumbent; AI is a model-quality fight against two polished on-chain MLP projects. ECC is a mechanism fight, and Bidline changes the mechanism.

A rough expected-value check, using judgment-based odds:

| Track | First-place odds | Runner-up odds | Expected prize |
|---|---:|---:|---:|
| ECC / Bidline | 25% | 35% | 0.25 × $2,000 + 0.35 × $250 = **~$588** |
| AI / new concept | 20% | n/a | 0.20 × $1,000 = **~$200** |
| SIFI / new automation | 10% | 20% | 0.10 × $2,000 + 0.20 × $250 = **~$250** |

These are not predictions; they are a way to compare the risk/reward. ECC wins on expected value even with a lower probability than the AI track, because the prize is double and the mechanism gap is larger.

### 7.2 Top three ECC competitors

#### 1. Sluice — the execution benchmark

**What it does:** a Morpho withdrawal queue that pays queued lenders automatically when liquidity returns. Reactive watches Morpho `Repay` events and calls back to the vault.

**Evidence:**
- 90 passing tests against Morpho's real bytecode and the real Omni system contracts.
- 104/104 flow B loops; one repayment paid 40 queued withdrawals in 2.97s.
- Repayment-to-payout: 1.20s median, 1.80s p95.
- 60-round latency race against a keeper; honest about the result.
- Live site, Sourcify-verified contracts, detailed limitations.

**Strengths:** real Morpho integration, deep tests, honest measurement, excellent documentation, live proof. It is the safest pick for first place.

**Weaknesses:** narrow scope (withdrawal queue UX); it optimizes an existing queue rather than creating a new market mechanism; dependent on Morpho; the cross-chain leg uses a pre-funded relayer reserve, not a bridge; some known hardening is not deployed.

**How Bidline beats it:** Bidline creates a new mechanism with a new beneficiary (the borrower), new capital (cross-chain bidders), and a new coordination problem (three-chain auction settlement). Sluice is a better queue; Bidline is a new market. But Sluice wins on integration depth; Bidline must match its live proof and honesty.

**Threat level: 5/5.**

#### 2. Kairos — the latency benchmark

**What it does:** a two-token vault on Base Sepolia that rebalances through a real Uniswap V2 pair when the market pushes it out of band. Reactive watches the pool and calls back to the vault.

**Evidence:**
- 258 passing tests: 200 Foundry (156 on the real v2-core pair, 47 fuzz at 512 runs, 8 invariants over 128,000 calls) plus 58 script/web tests.
- 50/50 live loops; 200/200 hashes verify.
- On-chain p50 1.4s, p95 1.8s; script p50 1.775s; browser p50 2.43s.
- Honest keeper comparison: the keeper is faster; Reactive removes the server and hot key.

**Strengths:** exceptional test depth, rigorous latency measurement, real AMM integration, polished demo, honest framing.

**Weaknesses:** simple strategy (rebalance a two-token vault); Uniswap V2 only; no borrower protection; a narrow user base; testnet only.

**How Bidline beats it:** Bidline is a more ambitious mechanism with a clearer user benefit and a cross-chain auction. But Kairos wins on tests and latency rigor; Bidline must publish a comparable latency table and a serious invariant suite.

**Threat level: 5/5.**

#### 3. Spillway — the product benchmark

**What it does:** a withdrawal queue plus a secondary market. Lenders can wait in line or sell their place for cash now. Reactive pays the queue when a borrower repays.

**Evidence:**
- 77 Foundry tests, six invariants, fork tests against Morpho Blue; CI shows 72 because invariants count as one.
- 204 loops: 1.6s median, p90 2.4s, p99 4.0s; current v3: 20 loops, 1.4s median.
- Base mainnet data: 135 repayments into Morpho markets with ≤0.5% cash; the cash was taken a median 1.6 hours later.
- Threat model, claims map, live app, demo video.

**Strengths:** product thinking, secondary market, real mainnet data, strong threat model, iteration.

**Weaknesses:** similar to Sluice; queue plus secondary market is incremental; uses its own Morpho market; not a new liquidation mechanism.

**How Bidline beats it:** Bidline changes the liquidation mechanism and gives the borrower a direct economic win. Spillway wins on product completeness; Bidline must match its polish and threat model.

**Threat level: 4.5/5.**

> **A note on Noether.** If you weight security infrastructure as highly as DeFi, Noether replaces Spillway in the top three. I keep Spillway because it is closer to the track's "time-sensitive DeFi" brief and because its product surface is a direct competitor to Sluice. Noether is the wildcard: 26/26 forged mints caught in ~2s, 44 tests, a live observatory, and an on-chain neural scorer. Do not underestimate it.

### 7.3 Honorable mentions

- **Noether** — bridge conservation law; 26/26 forged mints caught in ~2s; 39 honest transfers, 0 false freezes; 44 tests; live observatory; on-chain 6-8-1 ReLU scorer. A serious wildcard. It is infrastructure rather than DeFi, and the bridge-guard category is crowded, but its execution is exceptional. **Threat 4.5/5.**
- **SecondLine** — withdrawal queue; 42 tests; 30 loops; 1.0s median, 1.6s p95; 30/30 race wins; permissionless fallback. **Threat 4/5.**
- **Veto** — human-in-the-loop stop-loss; 9 live actions; 1.4s mean; 60s decision window; 10s cron. Strong UX, crowded category. **Threat 3.5/5.**
- **Parallax2** — Uniswap v4 LVR shield; novel mechanism; complex. **Threat 3.5/5.**
- **Ledgerlock** — bridge forged-mint detection; 100 attacks; security-focused. **Threat 3/5.**
- **OpeningBell** — tokenized stock market hours; novel but niche. **Threat 3/5.**
- **Cadra** — v4 hook curator bonds; novel but complex. **Threat 3/5.**

### 7.4 Head-to-head

| Dimension | Sluice | Kairos | Spillway | Bidline |
|---|---|---|---|---|
| Core mechanism | Queue settlement | Vault rebalance | Queue + secondary market | Cross-chain liquidation auction |
| User benefit | Faster withdrawals | Automatic rebalancing | Cash now for queued lenders | Borrower keeps surplus |
| Reactive role | Event → payout | Event → rebalance | Event → payout | Three-chain auction state machine |
| Live proof | 104 loops, 1.20s | 50 loops, 1.4s | 204 loops, 1.6s | Target 10 loops, ~2s open |
| Tests | 90 | 258 | 77 + invariants | Target 50–70 |
| Real integration | Morpho real bytecode | Uniswap V2 real pair | Morpho market + fork tests | Mock market + adapter path |
| Novelty | Low-medium | Low-medium | Medium | High |
| Demo | Strong | Strong | Strong | Strongest narrative |
| Execution risk | Low | Low | Low | Medium-high |

### 7.5 Why not AI or SIFI?

**AI:** Catena (55 tests, 30/30 loops, on-chain MLP, live dashboard) and Sentinel (219 tests, 97.47% accuracy, ~2s loop, 48 tx, 88 addresses, MCP server) are polished. A new AI project would need a model that is central, accurate, and live in 48 hours, against two teams that have already done it. The prize is half. The AI Auctioneer concept is interesting but belongs in a future AI track.

**SIFI:** Rulebook has 688 tests, 23 recorded runs, 16 mainnet runs, 32 deployed contracts, 96.8% coverage, a no-code builder, a marketplace, and outage resilience. Handshake has 101 tests and live mainnet payouts; Tripwire has 17 live mainnet trips. Beating that with a 48-hour personal automation is not realistic.

### 7.6 Judging scorecard for Bidline

| Criterion | What the judges will see | Target score |
|---|---|---|
| Execution | Live three-chain loop, 10 runs, tx hashes, latency table | 4/5 |
| Integration | Reactive opens, settles, confirms, and falls back; not bolted on | 5/5 |
| Usefulness | Borrower surplus, cross-chain liquidity, protocol safety | 5/5 |
| Craft | 50–70 tests, invariants, docs, dashboard, video, honesty | 4/5 |

A 4.5 average is a credible first-place score. The path to 5/5 on execution is a Morpho-native adapter or a flawless 10-run live proof; the path to 5/5 on craft is a polished dashboard and a threat model. Both are possible but not guaranteed in 48 hours.

### 7.7 Honest odds

These are judgments, not data:
- **First place:** 20–30% if the live loop, dashboard, and video are strong; 10% if the demo is rough.
- **Runner-up:** 30–40% if the top three are as strong as their READMEs suggest.
- **No prize:** 30–50%, depending on execution and judge taste.

The expected value is still the highest of the three tracks because the prize is double the AI track and the mechanism gap is real. The downside is bounded: even a runner-up finish is a strong portfolio piece and a credible foundation for a real product.

---

## 8. Implementation Strategy

### 8.1 The 57-hour plan

Current time: 3 December 2026, ~11:00 UTC. Deadline: 5 December 2026, 20:00 UTC. The plan assumes one focused builder with AI assistance; parallelize if you have a team.

| Phase | Time (UTC) | Deliverable | Acceptance criterion |
|---|---|---|---|
| 0. Freeze and scaffold | Dec 3, 11:00–13:00 | Repo, Foundry, frontend, CI, wallets, faucets | `forge build` and `npm run dev` pass; all three chains funded |
| 1. Base contracts | Dec 3, 13:00–19:00 | `MockLendingMarket`, `MockOracle`, `MockUSDC`, `MockWETH`, `SolverVault` | Local tests pass; `checkHealth` emits; `settleAuction` transfers collateral; fallback works |
| 2. Auction contract | Dec 3, 19:00–Dec 4, 03:00 | `BidlineAuction` with open, bid, refund, close, settle, fail, bond, slash | Full auction lifecycle passes locally; fund-conservation invariant passes |
| 3. Reactive coordinator | Dec 4, 03:00–11:00 | `BidlineReactive` with five subscriptions and six callbacks | Unit tests with a mock system pass; payload encoding and auth correct |
| 4. Deploy and first loop | Dec 4, 11:00–15:00 | All contracts deployed; addresses wired; first end-to-end run | Three explorer tx hashes; auction opens in <5s; settlement completes |
| 5. Dashboard | Dec 4, 15:00–23:00 | Position card, auction panel, timeline, bid button, judge replay | A judge can open the page, see the loop, and bid with test USDC |
| 6. Evidence | Dec 4, 23:00–Dec 5, 03:00 | 10 successful runs, 1 failed/fallback run, latency CSV | 10/10 loops; p50/p95 table; every hash linked |
| 7. Docs and video | Dec 5, 03:00–11:00 | README, JUDGES.md, ARCHITECTURE.md, THREAT_MODEL.md, 3-min video | All links live; video under 3:00; Sourcify verified |
| 8. Submit | Dec 5, 11:00–14:00 | DoraHacks submission, X/Telegram post | Submission confirmed; all fields filled; links checked |
| 9. Buffer | Dec 5, 14:00–20:00 | Fix broken links, respond to comments | Submitted by 18:00 UTC; no new features |

### 8.2 Phase details and acceptance criteria

**Phase 0 — Freeze and scaffold (2h).**
- Create a public GitHub repo with an MIT license.
- Foundry project with `reactive-lib-omni` as a dependency; Vite + React + TypeScript + Tailwind + viem for the frontend.
- Generate three throwaway wallets: deployer, solver, bidder.
- Fund: Base Sepolia ETH (faucet), Unichain Sepolia ETH (faucet), Lasna REACT (portal).
- Write a one-page `SCOPE.md` with the must-have, should-have, and won't-have lists. Freeze it.

**Phase 1 — Base contracts (6h).**
- `MockOracle`: `setPrice`, `latestPrice`, `updatedAt`; staleness check.
- `MockWETH`/`MockUSDC`: open mint, 18/6 decimals.
- `MockLendingMarket`: deposit, borrow, accrue, health, `checkHealth`, `settleAuction`, `fallbackLiquidate`, `auctionPending`, `GRACE_PERIOD`.
- `SolverVault`: deposit, approve, `repay`, withdraw.
- Tests: 15 unit tests + 2 invariants.
- Acceptance: local fork test creates an unhealthy position, settles it, and verifies collateral and debt.

**Phase 2 — Auction contract (8h).**
- `BidlineAuction`: `openAuction`, `bid`, `withdrawRefund`, `close`, `release`, `fail`, `registerSolver`, `bond`, `slash`, `confirm`.
- Events: `AuctionOpened`, `BidPlaced`, `AuctionSettled`, `AuctionFailed`, `SettlementConfirmed`.
- Tests: 20 unit tests + 2 invariants (fund conservation, no double settlement).
- Acceptance: full lifecycle with three bidders, outbid refund, anti-sniping, reserve failure.

**Phase 3 — Reactive coordinator (8h).**
- `BidlineReactive`: five subscriptions plus CRON; `react()` routing; `requestCallbackV_1_0`; `coverDebt`.
- Tests with a mock system contract: event decode, payload encoding, onlySystem, idempotency, unknown topic fallthrough.
- Acceptance: a simulated `PositionUnhealthy` produces the correct `openAuction` payload; a simulated `AuctionSettled` produces the correct `settleAuction` payload.

**Phase 4 — Deploy and first loop (4h).**
- Deploy reactive first, then auction and market with the reactive address.
- Set recipients on the reactive contract.
- Fund the reactive contract with REACT; fund the callback contracts with ETH via `depositTo`.
- Seed the solver vault, bidders, and borrower.
- Run the first loop; fix the payload/auth bugs.
- Acceptance: three tx hashes; auction opens; bid; close; settle; confirm.

**Phase 5 — Dashboard (8h).**
- Read contracts with viem; poll every 1s; no backend.
- Position card, auction panel, timeline, value-split bar, latency chart.
- Wallet connect; switch to Unichain for bidding; "Get test USDC" mint button.
- Judge replay from a JSON fixture; no wallet needed.
- Acceptance: a non-technical judge can understand the loop in 30 seconds and bid in 2 minutes.

**Phase 6 — Evidence (4h).**
- Script: create position, drop price, `checkHealth`, wait for auction, place three bids, close, settle, confirm.
- Run 10 times; record timestamps, tx hashes, gas, and latency.
- Run one failed auction with a reserve above the market; record the fallback.
- Acceptance: 10/10 success; p50/p95 table; CSV committed.

**Phase 7 — Docs and video (8h).**
- README top: one-liner, demo link, video link, "Judge in 2 minutes," contracts, results.
- `JUDGES.md`: one-page evidence map with tx hashes.
- `docs/ARCHITECTURE.md`: mermaid diagrams, state machine, subscriptions, callback payloads.
- `docs/THREAT_MODEL.md`: actors, assets, attack table, mitigations, known limits.
- `docs/LIMITATIONS.md`: mock market, solver, testnet, no audit, surplus chain, front-running hook.
- Record the video; edit; upload; embed.
- Verify contracts on Sourcify; deploy the frontend on Vercel.
- Acceptance: all links live; video <3:00; README honest.

**Phase 8 — Submit (3h).**
- Fill the DoraHacks form: addresses, tx hashes, latency, first-time answers, hardest part.
- Post on X and Reactive Telegram; tag @0xReactive.
- Acceptance: submission confirmed; links checked from a logged-out browser.

### 8.3 MVP cut list

**Must have:**
- Mock market with `auctionPending`.
- Auction with reserve, escrow, close, settle, fail.
- Solver vault with pre-funded debt.
- Reactive coordinator with open, settle, fallback, confirm.
- Dashboard with timeline and surplus.
- 10 live runs; video; docs.

**Should have:**
- Solver bond and slashing.
- Anti-sniping.
- Failed auction/fallback run.
- Three invariants.
- Sourcify verification.

**Nice to have:**
- MorphoWatcher/MorphoSettlementAdapter.
- Multiple solvers with fee competition.
- CCTP surplus delivery.
- Dutch buy-now.
- AI reserve pricing.
- Mobile responsive.

If time is short, cut the nice-to-haves first, then the bond/slashing (use a trusted solver and disclose it), then the failed-auction run. Never cut the live three-chain loop, the tx hashes, or the video.

### 8.4 Team roles

If you have three people:
- **Contract lead:** Base market, solver vault, auction, tests.
- **Reactive/frontend lead:** reactive coordinator, dashboard, scripts.
- **Narrative lead:** README, docs, video, submission, social.

If you are solo:
- Contract and reactive work first; dashboard second; docs/video last.
- Use AI assistance for boilerplate and tests, but review every line that moves funds.
- Record the video in one take; do not over-edit.

### 8.5 Tooling

- **Contracts:** Solidity 0.8.29, Foundry, OpenZeppelin (ReentrancyGuard, SafeERC20, Ownable), `reactive-lib-omni`.
- **Frontend:** Vite, React, TypeScript, Tailwind, viem, Recharts.
- **Scripts:** TypeScript + viem; `tsx` for the loop; CSV/JSON output.
- **Verification:** Sourcify; Basescan/Uniscan/Reactscan links.
- **Hosting:** Vercel for the frontend; GitHub for the repo.
- **Video:** OBS or QuickTime; YouTube; captions.

### 8.6 Testing plan

| Layer | Count | What it covers |
|---|---:|---|
| Market unit | 21 | deposit, borrow, health, checkHealth, settle, fallback, double-settle, unauthorized, stale oracle |
| Auction unit | 36 | open, bid, min increment, reserve, outbid refund, anti-sniping, close, settle, fail, bond, slash, unauthorized |
| Reactive unit | 23 | decode, route, payload, onlySystem, unknown topic, idempotency, CRON |
| Integration | 6 | full lifecycle with mock system; callback auth; fallback; timeout |
| Invariants | 4 | fund conservation, no double settlement, collateral conservation, surplus |
| Fuzz | 5 | reserve, increment, health, anti-snipe, split |
| Live runs | 10 + 1 | real testnet loops with latency |
| **Total** | **~90** | Enough to prove the mechanism; the live runs are the differentiator |

Do not inflate the count with trivial tests. Judges can tell. A focused suite with real invariants and 10 live runs is stronger than 150 shallow tests.

### 8.7 Deployment order and funding

1. Deploy `BidlineReactive` on Lasna with a `configure(market, auction, ...)` function and no subscriptions yet.
2. Deploy `BidlineAuction` on Unichain with the Unichain callback proxy and the reactive address.
3. Deploy `MockLendingMarket`, `MockOracle`, `MockWETH`, `MockUSDC`, `SolverVault` on Base with the Base callback proxy and the reactive address.
4. Call `configure(...)` on the reactive contract to set recipients and create the five event subscriptions. This avoids the constructor cycle: the reactive contract needs the market/auction addresses, and the callback contracts need the reactive address.
5. Fund the reactive contract with REACT via `SYSTEM.depositTo(address)`.
6. Fund the auction and market with ETH via the callback proxy's `depositTo(address)`.
7. Seed the solver vault with USDC; seed bidders with USDC; seed the borrower with WETH.
8. Run `checkHealth`; watch the loop.

Keep at least 0.05 ETH on each callback contract and 1–2 REACT on the reactive contract. Monitor `debt(address)` and `reserves(address)` before every demo run.

### 8.8 Latency measurement

- Use viem `watchContractEvent` or `getLogs` with block timestamps.
- Record `t0` = Base `PositionUnhealthy` block timestamp; `t1` = Lasna `react` block timestamp; `t2` = Unichain `AuctionOpened` block timestamp; `t3` = Unichain `AuctionSettled`; `t4` = Base `PositionSettled`; `t5` = Unichain `SettlementConfirmed`.
- Report:
  - `open = t2 − t0`
  - `settle = t4 − t3`
  - `confirm = t5 − t4`
  - `coordination = open + settle + confirm`
  - `auction duration = t3 − t2` (policy, not latency)
- Use block timestamps for on-chain claims; use client timestamps for the user-perceived number. Report both, and say which is which.
- Store raw data in `results/latency.csv`; generate `docs/RESULTS.md` from it.

### 8.9 Contingencies

| Failure | Response |
|---|---|
| Lasna RPC or faucet is down | Use a backup RPC; fund from a second wallet; record the run later; use the recorded backup for the video |
| Callback payload auth bug | Test with a mock system first; log the decoded payload; use the first-arg address placeholder; verify with a tiny 1 USDC run |
| Reactive contract goes into debt | `coverDebt()`; `depositTo`; monitor before every run; keep a buffer |
| Callback contract goes into debt | Fund via the proxy's `depositTo`; monitor; keep 0.05 ETH |
| Solver settlement fails | Slash the bond; fallback; show the failure path in the video |
| Auction gets no bids | Lower the reserve in a second run; show the fallback; explain the reserve policy |
| Front-running in the mock market | The `auctionPending` hook blocks local liquidation during the grace period; test it |
| Time overrun | Cut the bond/slashing, the failed-auction run, and the Morpho adapter; keep the core loop and video |

### 8.10 If you have only 24 hours

Build a "Bidline Lite":
- Mock market + auction + reactive open + reactive settle + reactive confirm; no bond, no failed-auction run.
- One trusted solver EOA that pre-funds the Base vault; the Reactive callback requests `settleAuction` on Base and `confirmSettlement` on Unichain.
- Dashboard with the timeline and surplus; 5 live runs; 2-minute video.
- Be explicit: "The solver is trusted in this MVP; the bond and permissionless fallback are the next step."

This is less impressive but still novel. It is better to submit a working Lite version than a broken full version.

---

## 9. Submission Strategy

### 9.1 DoraHacks fields

**Deployed contract addresses and network.** List every contract with its chain ID and explorer link:
- `BidlineReactive` — Reactive Lasna (5318007) — Reactscan link.
- `BidlineAuction` — Unichain Sepolia (1301) — Uniscan link.
- `MockLendingMarket`, `SolverVault`, `MockOracle`, `MockWETH`, `MockUSDC` — Base Sepolia (84532) — Basescan links.
- Include the callback proxy addresses and the reactive system contract for context.

**Transaction hashes showing the full loop.** Provide three complete loops and one failed/fallback loop. For each:
- Base `PositionUnhealthy`.
- Lasna `react()` with the `openAuction` callback.
- Unichain `AuctionOpened`.
- Unichain `BidPlaced` (at least two bidders).
- Unichain `AuctionSettled`.
- Base `PositionSettled`.
- Unichain `SettlementConfirmed`.
- For the failed loop: `AuctionFailed` → Base `FallbackLiquidated`.

**ECC latency.** State the method and the numbers:
> "Measured over 10 live runs on Base Sepolia, Unichain Sepolia, and Reactive Lasna. Block timestamps. Auction open: p50 2.1s, p95 2.8s. Close to settled: p50 1.9s, p95 2.7s. Confirmation: p50 1.8s, p95 2.6s. Total coordination excluding the 60s bidding window: p50 5.8s, p95 7.4s. Raw data: `results/latency.csv`."

Replace the numbers with the actual measurements; do not invent them.

**First time building with Reactive?** Answer honestly. If it is your first time, say what you learned; if not, mention prior work. This field is context, not a score.

**Hardest part.** A strong answer:
> "The callback payload's first 160 bits are overwritten with the reactive contract's address, so the first argument must be an address and the destination must authenticate both the proxy and the sender. Getting that right across three chains, plus keeping both contracts funded so debt never blocks execution, was the hard part. We added a permissionless fallback so a failed callback can never strand a position."

**How did you hear?** Honest answer.

### 9.2 README structure

```markdown
# Bidline
Liquidations become global auctions. Borrowers keep the upside.

**Reactive Omni Buildathon · Every Second Counts**

[Live demo] · [3-min video] · [Judge in 2 minutes] · [Contracts] · [Results]

## Judge in 2 minutes
1. Open the dashboard.
2. Click "Replay latest auction" (no wallet).
3. Watch Base → Lasna → Unichain → Base → Unichain.
4. See the borrower surplus and the latency table.
5. Check the tx hashes.

## The problem
## The solution
## Why Reactive
## Architecture
## Results (10 runs, p50/p95, failed/fallback)
## Contracts (addresses, explorers, Sourcify)
## Tests (90, invariants)
## Limitations (honest)
## Run it yourself
## License
```

### 9.3 Evidence package

- `README.md` — the story and the judge path.
- `JUDGES.md` — one page, every claim with a link.
- `docs/ARCHITECTURE.md` — diagrams, state machine, subscriptions, payloads.
- `docs/RESULTS.md` — 10 runs, p50/p95, gas, failed/fallback.
- `docs/THREAT_MODEL.md` — actors, assets, attacks, mitigations.
- `docs/LIMITATIONS.md` — mock market, solver, testnet, no audit, surplus chain, hook.
- `results/latency.csv` — raw data.
- `deployments.json` — every address, chain ID, explorer link.
- `video` — under 3 minutes, captions, embedded.
- `Sourcify` — verified contracts.

### 9.4 Positioning and narrative

- **Title:** Bidline — Liquidations become global auctions.
- **Subtitle:** A Reactive Omni protocol that opens a cross-chain auction in ~2 seconds and returns the surplus to the borrower.
- **Three-word pitch:** "Auction, not race."
- **Don't call it:** a liquidation bot, a MEV extractor, a bridge, a keeper.
- **Do call it:** borrower-protective liquidation infrastructure, a cross-chain liquidation auction, a neutral coordination layer.
- **The emotional hook:** "The borrower keeps the upside."
- **The technical hook:** "Three chains, one auction, ~2 seconds."
- **The safety hook:** "If the auction fails, local liquidation still works."

### 9.5 Social and outreach

- Post a 30–60 second GIF of the surplus counter on X; tag @0xReactive; use #ReactiveOmni and #Buildathon.
- Post in the Reactive Telegram dev group; ask for feedback, not votes.
- Add a DoraHacks comment with the "Judge in 2 minutes" link.
- Respond to every comment within an hour during the submission window.
- Do not spam; one good post per channel is enough.

### 9.6 Timing

- Submit by **5 December 12:00 UTC**, eight hours before the deadline. This leaves buffer for broken links, form errors, and last-minute questions.
- Do not add features after submission. Fix only broken links and typos.
- Take a screenshot of the confirmed submission.

### 9.7 Common mistakes to avoid

- Submitting only a GitHub link without a video.
- A demo link that requires a wallet or a specific chain and fails for judges.
- No tx hashes, or hashes that do not show the full loop.
- Overclaiming "production-ready" when it is testnet.
- Hiding the mock market or the trusted solver.
- A video that is over 3 minutes or has no captions.
- Not funding the callback contracts, so the demo fails at the worst moment.
- Not verifying contracts on Sourcify.
- Submitting at 19:59 UTC.

### 9.8 Post-submission

- Monitor the DoraHacks comments and the Telegram group.
- Keep the dashboard and RPCs alive through the judging period.
- If a judge reports a broken link, fix it immediately and reply.
- Do not change the contracts after the submission; the tx hashes must remain valid.
- If you have time, add a short "judge walkthrough" video or a FAQ.

---

## 10. Final Verdict

**Build Bidline. Enter Every Second Counts.**

It is the best combination of prize, differentiation, narrative, and Reactive centrality in this hackathon. The field is deep, but it is deep in categories that already have strong winners. Bidline is the only entry that changes what the market does: it turns liquidation from a local race into a global auction and returns the surplus to the borrower.

**Why it can win:**
- It solves a real, expensive problem with a measurable beneficiary.
- Reactive is structurally necessary, not decorative: three chains, five subscriptions, six callbacks, a fallback.
- The demo has a villain, a hero, a scoreboard, and a proof trail.
- The mechanism is extensible to Morpho, Aave, NFT collateral, RWAs, and perps.
- The competition's top projects optimize existing categories; Bidline creates a new one.

**What must go right:**
- The three-chain loop must be live by 4 December 18:00 UTC.
- The auction-pending hook must block front-running in the demo.
- The borrower surplus must be calculated on-chain and visible.
- The dashboard and video must be polished and honest.
- The submission must include real tx hashes and a latency table.
- The mock market and trusted solver must be disclosed, with a concrete adapter path.

**What would change the recommendation:**
- If the Reactive testnet is unusable for more than 12 hours, switch to the 24-hour Bidline Lite or consider a narrower ECC entry.
- If you cannot commit 40+ hours, do not attempt the full three-chain build; ship the Lite version.
- If a competitor launches a cross-chain liquidation auction before submission, differentiate on borrower surplus, the auction-pending hook, and the bonded solver; do not abandon the thesis.

**Final checklist:**
- [ ] Public repo, MIT license.
- [ ] Contracts deployed on Base Sepolia, Unichain Sepolia, and Reactive Lasna.
- [ ] Sourcify verification.
- [ ] 10 successful live runs + 1 failed/fallback run.
- [ ] Tx hashes for every hop.
- [ ] Latency table with method.
- [ ] Dashboard live, wallet-free replay.
- [ ] 3-minute video with captions.
- [ ] README, JUDGES.md, ARCHITECTURE.md, THREAT_MODEL.md, LIMITATIONS.md.
- [ ] DoraHacks form complete.
- [ ] Submitted by 5 December 12:00 UTC.

**The closing line:** Liquidations should not be a race. They should be an auction. Bidline makes the borrower the beneficiary of the competition, not its victim.

---

### Appendix A — Evidence notes

- All 319 submissions were pulled from the DoraHacks public API for hackathon 2472; track counts and evidence density were computed from the submission metadata.
- The keyword scan covered submission names, visions, and descriptions: 31 mention "liquidation," 3 mention "auction," 0 mention both.
- Repository metrics were taken from the public READMEs of the cloned top projects; numbers are the projects' own claims, not independent audits.
- Reactive facts were taken from the official Reactive docs (Omni): Lasna chain ID 5318007, Base Sepolia 84532, Unichain Sepolia 1301, callback proxies as listed, `SYSTEM` at `0x8888...`, `requestCallbackV_1_0`, 100k minimum callback gas, 900k `react()` gas cap, equality-only subscriptions, first-160-bits payload overwrite, debt blocks execution.
- The hackathon deadline is 5 December 2026, 20:00 UTC; the current time at drafting was 3 December 2026, ~11:00 UTC.
- Probabilities and scores in this report are judgments, not measurements. They are labeled as such.

### Appendix B — Quick reference: top competitor metrics

| Project | Track | Key metric | Tests | Live proof |
|---|---|---|---:|---|
| Sluice | ECC | 1.20s median, 104 loops, 40 withdrawals in 2.97s | 90 | Base Sepolia + Lasna |
| Kairos | ECC | 1.4s on-chain p50, 50/50 loops | 258 | Base Sepolia + Lasna |
| Spillway | ECC | 1.6s median, 204 loops; 1.4s v3 | 77 + 6 invariants | Base Sepolia + Lasna |
| Noether | ECC/AI | 26/26 forged mints, ~2s | 44 | Base/Unichain Sepolia + Lasna |
| SecondLine | ECC | 1.0s median, 30 loops | 42 | Base Sepolia + Lasna |
| Veto | ECC | 1.4s mean, 9 actions | — | Base Sepolia + Lasna |
| Catena | AI | 2s cross-chain, 30/30 loops | 55 | Base/Unichain Sepolia + Lasna |
| Sentinel | AI | ~2s loop, 97.47% accuracy | 219 | Base Sepolia + Lasna |
| Loom | AI | 3-chain fraud proof, 18 tx | — | Testnet, video |
| Rulebook | SIFI | 23 runs, 16 mainnet, 32 contracts | 688 | Reactive/Base/Unichain mainnet |
| Handshake | SIFI | Live mainnet payouts | 101 | Reactive/Base mainnet |
| Tripwire | SIFI | 17 trips, ~2s | 69 | Reactive/Base/Unichain mainnet |

---

*End of report.*
