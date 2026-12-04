# 00 — Scope, Repo, and Delivery Contract

**Purpose:** freeze the MVP so the remaining hours go into a working three-chain loop, not into scope debates.

---

## 1. The product in one paragraph

Bidline is borrower-protective liquidation infrastructure. When a loan becomes unhealthy, the lending market marks it `auctionPending` and blocks local liquidation for a grace period. A Reactive contract on Lasna sees the `PositionUnhealthy` event and opens an English auction on Unichain in roughly two seconds. Bidders compete in USDC on Unichain without bridging. A bonded solver, pre-funded with the debt asset on Base, repays the market; the winner receives the collateral on Base; the borrower receives the surplus on Unichain. If the auction fails or the solver times out, the market falls back to local liquidation. The borrower is never worse off than the status quo.

**Thesis:** liquidation should be an auction, not a race.

**Track:** Every Second Counts (ECC).

---

## 2. MVP boundary

### 2.1 Must have

These are required for a competitive submission. If any is missing, the entry is materially weaker.

| # | Capability | Acceptance |
|---|---|---|
| M1 | Mock lending market with `auctionPending` and grace period | A local liquidator is blocked while pending; after grace or fallback, liquidation works |
| M2 | English auction on Unichain with escrow, reserve, min increment, anti-sniping | Three bidders, outbid refunds, reserve failure, extension all pass |
| M3 | Solver vault on Base pre-funded with debt + penalty | Market pulls exactly `debt + penalty` on settlement |
| M4 | Reactive coordinator with open, settle, fallback, confirm, and timeout | Five event subscriptions + CRON; all callbacks authenticated |
| M5 | Bonded solver with slashing | Solver bond locked during an auction; timeout slashes and compensates |
| M6 | Dashboard with three-chain timeline, auction panel, value split, judge replay | Works wallet-free in judge mode; bid works in live mode |
| M7 | 10 successful live runs + 1 fallback run | Every hop has a tx hash; latency CSV complete |
| M8 | README, JUDGES, architecture, threat model, limitations, results | Every claim linked to evidence |
| M9 | 3-minute video with captions | Embedded in README; uploaded to YouTube |
| M10 | DoraHacks submission | Confirmed before Dec 5, 12:00 UTC |

### 2.2 Should have

Do these if the must-haves are green and at least six hours remain.

- Sourcify verification on Base and Unichain.
- Manual retry functions on the reactive coordinator.
- Pause/resume that actually unsubscribes.
- A `MorphoWatcher` interface and a fork-test sketch.
- A second fallback scenario with a solver timeout and slash.
- A `/judge` route with auto-play and a shareable link.
- A GitHub Actions CI badge.

### 2.3 Won't have

Do not start these. They are roadmap, not MVP.

- Production Morpho/Aave adapter with a live position.
- Permissionless solver registry or fee competition.
- CCTP or any bridge integration.
- Dutch auction, sealed bids, or buy-now.
- NFT or RWA collateral.
- AI reserve pricing.
- Mainnet deployment.
- Backend, database, auth, or user accounts.
- Mobile app.
- Token, governance, or DAO.
- Formal verification or an external audit.

### 2.4 The one stretch item worth considering

If and only if the full loop is live by **Dec 4, 18:00 UTC**, add a **Morpho watcher skeleton**:

- `MorphoWatcher.poke(marketId, borrower)` reads a real Morpho position on Base Sepolia.
- It emits the same `PositionUnhealthy` event shape.
- It is documented as a read-only adapter path, not a live settlement.
- It is not wired into the demo loop.

This is a credibility multiplier, not a dependency. Do not let it delay the loop.

---

## 3. Non-goals and honest limits

These must appear in `docs/LIMITATIONS.md` and in the DoraHacks description.

| Limit | Why it exists | What the judge should conclude |
|---|---|---|
| Mock lending market | Deterministic demo; no dependency on a live Morpho position | The mechanism is real; the market is a reference harness |
| One solver | 48-hour scope | The bond and fallback are real; the registry is roadmap |
| Testnet only | Hackathon rules and safety | The loop is real; no production funds at risk |
| Borrower surplus paid on Unichain | No CCTP in MVP | The borrower chooses a recipient; CCTP is phase 2 |
| EOA-only recipients | A reverting contract could brick confirmation or slashing | Smart accounts need pull-based claims; disclosed (borrower, winner, solver, treasury) |
| Two-phase cross-chain settlement | No bridge or light client | The settle/confirm race is bounded by the timeout and disclosed |
| `auctionPending` hook is market-native | Morpho/Aave do not expose it | A Bidline vault or protocol hook is the adoption path |
| No audit | Time | Testnet, disclosed, bounded TVL |
| Owner-set oracle | Deterministic demo price | Production needs Chainlink/Pyth |
| Owner powers | Deployment and demo operations | Multisig/timelock is a production requirement |

**Never say:** "production-ready," "audited," "trustless," "atomic cross-chain," or "live on Morpho."

**Do say:** "reference implementation," "testnet MVP," "bonded solver," "permissionless fallback," "measured on 13 live runs."

---

## 4. Repository layout

Create a public repo named `bidline`. Use the following layout. Do not add top-level directories without updating this document.

```text
bidline/
├── foundry.toml
├── remappings.txt
├── .gitignore
├── .env.example
├── LICENSE                         # MIT
├── README.md                       # story + judge path
├── JUDGES.md                       # one-page evidence map
├── deployments.json                # every address, chain ID, explorer link
├── src/
│   ├── base/
│   │   ├── MockERC20.sol
│   │   ├── MockWETH.sol
│   │   ├── MockUSDC.sol
│   │   ├── MockOracle.sol
│   │   ├── MockLendingMarket.sol
│   │   └── SolverVault.sol
│   ├── unichain/
│   │   └── BidlineAuction.sol
│   ├── reactive/
│   │   └── BidlineReactive.sol
│   ├── interfaces/
│   │   ├── IBidlineAuction.sol
│   │   ├── IMockLendingMarket.sol
│   │   ├── ISolverVault.sol
│   │   └── IBidlineReactive.sol
│   └── libraries/
│       └── BidlineMath.sol
├── test/
│   ├── Base.t.sol
│   ├── Market.t.sol
│   ├── Auction.t.sol
│   ├── Reactive.t.sol
│   ├── Integration.t.sol
│   ├── Invariants.t.sol
│   └── mocks/
│       ├── MockSystem.sol
│       ├── MockCallbackProxy.sol
│       └── ReentrantBidder.sol
├── script/
│   ├── DeployReactive.s.sol
│   ├── DeployAuction.s.sol
│   ├── DeployBase.s.sol
│   ├── Configure.s.sol
│   ├── Fund.s.sol
│   └── Seed.s.sol
├── scripts/                        # TypeScript live orchestration
│   ├── lib/
│   │   ├── chains.ts
│   │   ├── contracts.ts
│   │   ├── events.ts
│   │   └── io.ts
│   ├── setup.ts
│   ├── run.ts
│   ├── failure.ts
│   ├── verify.ts
│   └── export.ts
├── web/
│   ├── package.json
│   ├── vite.config.ts
│   ├── tailwind.config.ts
│   ├── index.html
│   ├── src/
│   │   ├── main.tsx
│   │   ├── App.tsx
│   │   ├── config.ts
│   │   ├── lib/
│   │   │   ├── abi.ts
│   │   │   ├── reads.ts
│   │   │   ├── wallet.ts
│   │   │   └── format.ts
│   │   ├── components/
│   │   │   ├── PositionCard.tsx
│   │   │   ├── ChainTimeline.tsx
│   │   │   ├── AuctionPanel.tsx
│   │   │   ├── ValueSplitBar.tsx
│   │   │   ├── LatencyTable.tsx
│   │   │   ├── TxProofList.tsx
│   │   │   ├── SurplusCounter.tsx
│   │   │   ├── WalletButton.tsx
│   │   │   ├── BidModal.tsx
│   │   │   ├── JudgeBanner.tsx
│   │   │   └── StatusPill.tsx
│   │   ├── fixtures/
│   │   │   └── latest.json
│   │   └── styles.css
│   └── public/
│       └── bidline-og.png
├── results/
│   ├── latency.csv
│   └── runs/
│       ├── 001.json
│       └── ...
└── docs/
    ├── ARCHITECTURE.md
    ├── CONTRACTS.md
    ├── REACTIVE.md
    ├── TESTING.md
    ├── DEPLOYMENT.md
    ├── DEMO.md
    ├── RESULTS.md
    ├── THREAT_MODEL.md
    ├── LIMITATIONS.md
    └── SUBMISSION.md
```

The `docs/` files in the product repo can be shorter public-facing versions of these internal docs. Copy the relevant sections; do not publish internal TODOs or wallet secrets.

---

## 5. Tech stack

### Contracts

- Solidity `0.8.29`, `evm_version = "cancun"`.
- Foundry (`forge`, `cast`, `anvil`).
- OpenZeppelin Contracts `5.x`: `ERC20`, `SafeERC20`, `Ownable`, `ReentrancyGuard`, `Math`.
- `reactive-lib-omni` as a git submodule or vendored dependency.

`foundry.toml` baseline:

```toml
[profile.default]
src = "src"
out = "out"
libs = ["lib"]
solc_version = "0.8.29"
evm_version = "cancun"
optimizer = true
optimizer_runs = 200
via_ir = false
fs_permissions = [{ access = "read-write", path = "./" }]

[profile.ci]
fuzz = { runs = 1024 }
invariant = { runs = 64, depth = 64 }

[fmt]
line_length = 120
tab_width = 4
bracket_spacing = true
```

`remappings.txt`:

```text
@openzeppelin/=lib/openzeppelin-contracts/
@reactive/=lib/reactive-lib-omni/
forge-std/=lib/forge-std/src/
```

### Frontend

- Vite + React + TypeScript.
- Tailwind CSS.
- `viem` for reads, writes, and event decoding.
- `recharts` for the latency chart.
- No backend. Poll public RPCs every second.
- Deploy on Vercel.

### Scripts

- TypeScript + `viem` + `tsx`.
- `dotenv` for secrets.
- CSV and JSON output under `results/`.

### Tooling

- GitHub public repo, MIT license.
- GitHub Actions: `forge fmt --check`, `forge build`, `forge test`, `web npm run build`.
- Sourcify for verification where supported.
- OBS or QuickTime for the video; YouTube for hosting.

---

## 6. Roles

### Solo builder

Order of work:

1. Contracts and tests.
2. Reactive coordinator and integration test.
3. Deployment and first live loop.
4. Dashboard.
5. Evidence runs.
6. Docs and video.
7. Submission.

Do not start the dashboard before the live loop. A beautiful dashboard with no loop is a losing entry.

### Three-person team

| Role | Owns | Does not own |
|---|---|---|
| Contract lead | Market, vault, auction, invariants, deployment scripts | Dashboard, video |
| Reactive/frontend lead | Coordinator, live scripts, dashboard, judge replay | Contract economics |
| Narrative lead | README, JUDGES, threat model, video, submission, social | Contract code |

The contract lead and reactive lead pair on the integration test. The narrative lead starts drafting from these docs on day one; do not wait for the loop to write.

---

## 7. Constraints and assumptions

| Constraint | Implication |
|---|---|
| Deadline Dec 5, 20:00 UTC; submit by 12:00 UTC | Feature freeze at Dec 5, 03:00 UTC |
| Reactive Lasna ~1s blocks, instant finality | Auction opens inside a 300s demo grace period comfortably |
| Base Sepolia 200ms blocks, 1s timestamp granularity | On-chain latency is measured in seconds; report client ms separately |
| Unichain Sepolia ~1s blocks | Auction open and confirm hops are ~1–2s |
| Callback payload replaces the first argument's address field | First callback argument is always `address` |
| 100k minimum callback gas | Use 250k–500k |
| 900k `react()` gas cap | No unbounded loops; max 8 tracked auctions, max 3 callbacks per react |
| Debt blocks execution | Fund both callback contracts and the reactive contract; monitor before every run |
| Testnets only | No mainnet mixing; chain IDs fixed |
| No atomic cross-chain settlement | Bonded solver + confirmation + fallback |

---

## 8. Feature freeze and change control

### Freeze points

- **Scope freeze:** end of Phase 0. No new must-haves.
- **Contract freeze:** after the first live loop. No economic changes; only bug fixes.
- **Submission freeze:** Dec 5, 12:00 UTC. Only broken links and typos after that.

### Change request template

Any change after contract freeze must answer:

1. What breaks without it?
2. Which acceptance criterion does it improve?
3. What is the rollback?
4. Does it change an address, event, payload, or number already in the submission?
5. Who reviewed the funds flow?

If the answer to 4 is yes, do not make the change unless the submission has not been sent.

### Decision log

Record decisions here so the team does not relitigate them.

| Date | Decision | Reason |
|---|---|---|
| Dec 3 | Build the full three-chain loop, not Bidline Lite | The loop is the differentiator; Lite is the fallback only |
| Dec 3 | Payouts at confirmation | Makes the confirm hop load-bearing; protects the solver payment |
| Dec 3 | Five event subscriptions + CRON | `AuctionOpened` gives the coordinator a real deadline |
| Dec 3 | `AuctionFailed` carries a reason | One event drives fallback for no-bid, below-reserve, and timeout |
| Dec 3 | Full-seizure local liquidation | Clean baseline: borrower gets zero, liquidator gets all upside |
| Dec 3 | Reserve grossed up for fee | Any bid at reserve covers debt, penalty, and fee |
| Dec 3 | Freeze auction terms at `checkHealth` | Governance cannot change terms mid-auction |
| Dec 3 | Fallback is unlock-only | No trusted fallback liquidator; permissionless liquidation |
| Dec 3 | Winner principal refunded from escrow on slash | Winner never depends on the bond for principal |
| Dec 3 | Grace period raised to 300s demo / 1,800s production | Grace must exceed auction duration + settlement timeout + buffer so a stuck settlement cannot be raced by local liquidation. Earlier drafts used 120s/600s; those values are superseded. |
| Dec 3 | Fee, solver, timeout, grace frozen per position/auction | Governance changes cannot alter a live auction's economics |

---

## 9. Definition of done (scope view)

The build is done when a judge can do all of the following in under three minutes without asking a question:

1. Open the dashboard.
2. Click **Replay latest auction**.
3. Watch Base → Lasna → Unichain → Base → Unichain animate.
4. See the borrower surplus land at **$277**.
5. See the winner profit **$100**, solver fee **$13**, protocol penalty **$110**.
6. Click any hop and land on a real explorer transaction.
7. Read the latency table: auction open p50 ~2s, full coordination p50 ~6s excluding the bidding window.
8. See the fallback run and understand why the borrower is never worse off.

If any step requires a wallet, a explanation, or a broken link, the build is not done.

---

## 10. Scope gate

Before writing code, confirm:

- [ ] The repo exists and is public.
- [ ] MIT license is present.
- [ ] `foundry.toml` and `remappings.txt` match this document.
- [ ] `reactive-lib-omni` is installed.
- [ ] Three wallets are generated: deployer, solver, bidder.
- [ ] Base Sepolia ETH, Unichain Sepolia ETH, and Lasna REACT are funded.
- [ ] `.env.example` lists every variable.
- [ ] `SCOPE.md` (this document) is committed.
- [ ] The team agrees to the won't-have list.

Proceed to [`01_ARCHITECTURE.md`](01_ARCHITECTURE.md).
