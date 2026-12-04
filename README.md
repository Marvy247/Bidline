# Bidline

**Liquidations become global auctions. Borrowers keep the upside.**

Bidline is a Reactive Omni protocol that turns a liquidation on Base into an English auction on
Unichain. A coordinator on Reactive Lasna watches the lending market and opens the auction before
anyone can seize the collateral; capital on another chain can bid without bridging; a bonded solver
settles on Base; the borrower keeps the surplus that a local bot would have taken.

Testnet MVP: Base Sepolia (market), Unichain Sepolia (auction), Reactive Lasna (coordinator).
The lending market, oracle and USDC are mocks, and the solver is a single bonded EOA. Nothing here is
audited and no real funds are involved.

![Judge dashboard replaying the live success run](docs/screenshots/judge-success.png)

## The claim

A local liquidator pays the borrower **$0** and keeps everything above the debt.
Bidline's auction returned **$277** to the borrower on the reference position (1 WETH, 2,200 USDC debt,
oracle dropped to $2,700), while the winner still made $100, the solver earned $13, and the protocol
took the same $110 penalty. A bid placed from the dashboard later raised that surplus to $376.50.

## Judge in 2 minutes

| Step | Link | What to look at |
|---|---|---|
| 1 | `/judge` | Replay the recorded run: no wallet, no RPC. Toggle **Success**, **Fallback** and **Slash**. |
| 2 | `dashboard/data/latency-summary.json` | Percentiles over 13 confirmed runs, generated from `results/latency.csv`. |
| 3 | `results/runs/016.json` | A 2,700 USDC bid placed from the dashboard, with every tx hash. |
| 4 | `docs/RESULTS.md` | Every number, the fallback, the slash, and the reliability notes. |

The dashboard ships the recorded runs as JSON, so the judge path never depends on a live chain or a
wallet. The live bid panel below it does read the public RPCs directly, and will send a real bid if a
wallet is connected while an auction is open.

## Screenshots

| Success run | Settlement-timeout slash |
|---|---|
| ![Success](docs/screenshots/judge-success.png) | ![Slash](docs/screenshots/judge-slash.png) |

| Fallback (no bid) | Latency percentiles |
|---|---|
| ![Fallback](docs/screenshots/judge-fallback.png) | ![Percentiles](docs/screenshots/judge-latency.png) |

![Live bid panel with a real 2,700 USDC bid on the open auction](docs/screenshots/live-bid.png)

## How a run works

```text
Base Sepolia                    Reactive Lasna                Unichain Sepolia
─────────────────               ────────────────              ─────────────────────
checkHealth() ──PositionUnhealthy──► react() ──callback──►      openAuction()
pendingSince = now                                              reserve = (debt+penalty)/(1-fee)

                                      ◄──── AuctionSettled ──  bids, then close()
settleAuction()  (solver vault pays debt+penalty)
collateral ────────────────────────────────────────────────►    winner receives 1 WETH
PositionSettled ──────────────────► react() ──callback──►      confirmSettlement()
                                                                borrower surplus paid
```

If the book is empty the auction fails and the market falls back to local liquidation. If the solver
does not settle inside the timeout, the bond is slashed: the winner is refunded from escrow, the
borrower is compensated from the bond, and the remainder goes to the treasury.

## Measured results

Fifteen recorded runs across the three chains: thirteen success (one of them settled by a bid placed
from the dashboard), one fallback and one slash. Latency excludes the 60-second bidding window, which
is policy.

| Segment | on-chain p50 | on-chain p95 | client p50 | client p95 |
|---|---:|---:|---:|---:|
| Auction open (Base → Unichain) | 2.0s | 3.0s | 5.3s | 11.0s |
| Close → settled (Unichain → Base) | 1.0s | 2.0s | 8.4s | 14.0s |
| Confirmation (Base → Unichain) | 2.0s | 4.0s | 0.0s | 6.5s |
| Coordination total | 5.0s | 8.0s | 14.8s | 21.7s |

Nearest rank, n = 13, so the on-chain p95 is the maximum observed value; the client columns use the
12 runs that stamped client timings. On-chain numbers come from block timestamps (Base's 2s blocks
are the floor), client numbers from the run script's first observation. Raw data:
[`results/latency.csv`](results/latency.csv).

| Scenario | What happened |
|---|---|
| Fallback (run 002) | Empty book → `AuctionFailed(reason 0)` → `FallbackEnabled` → local liquidation. Borrower $0, liquidator $390. |
| Slash (run 003) | Vault emptied → Base settlement reverts → 99s later `SolverSlashed`: treasury 4,723 / winner refund 2,600 / borrower 277 → fallback → liquidated in 14s. |
| Dashboard bid (run 016) | 2,700 USDC bid sent from the dashboard panel, tx [`0x1013…8d6a`](https://sepolia.uniscan.xyz/tx/0x101352604c07f78e591e254b26eb7807c988194402fa92e54605a42a67218d6a). Winner paid 2,700; borrower got 376.50. |

## Contracts

| Chain | Contract | Address |
|---|---|---|
| Base Sepolia (84532) | `MockLendingMarket` | [`0xde2d3175…2eae08`](https://sepolia.basescan.org/address/0xde2d3175a01c70a7b28c856b64467bf0022eae08) |
| Base Sepolia | `SolverVault` | [`0xd54094c2…40f2ce`](https://sepolia.basescan.org/address/0xd54094c2431968e7171dcb4f78015e86dc40f2ce) |
| Base Sepolia | `MockOracle` | [`0xc760cdb8…340db4`](https://sepolia.basescan.org/address/0xc760cdb837e9fb8cc72133dcf22f7ed665340db4) |
| Base Sepolia | `MockWETH` / `MockUSDC` | [`0xa9563eb4…805ae`](https://sepolia.basescan.org/address/0xa9563eb426368e0618289a2331534ab1c8e805ae) / [`0x1d19bfcb…b93e8`](https://sepolia.basescan.org/address/0x1d19bfcbd32792fd7a4dcee05c7cc086c0db93e8) |
| Unichain Sepolia (1301) | `BidlineAuction` | [`0xea3582ec…edc25e`](https://sepolia.uniscan.xyz/address/0xea3582ec1b7f43daf91d4850bb33d56b50edc25e) |
| Unichain Sepolia | `MockUSDC` | [`0x95c033e8…39fd24`](https://sepolia.uniscan.xyz/address/0x95c033e817023e2b1c4e6e55f70d488fec39fd24) |
| Reactive Lasna (5318007) | `BidlineReactive` | [`0xc6dFd5ad…608021a`](https://lasna.reactscan.net/address/0xc6dFd5ad02d877582A4c81840Ab4E944c608021a) |

Full addresses, callback proxies and actors: [`deployments.json`](deployments.json).

## Tests

98 Foundry tests, 0 failures: market, auction, reactive decoder, integration paths for success,
fallback and slash, plus fund-conservation and double-settlement invariants.

```bash
forge test
```

## Run it yourself

```bash
cp .env.example .env            # RPCs, keys, deployed addresses
set -a; source .env; set +a
forge test
bash scripts/new-position.sh    # opens the next position, tops up bidders and the coordinator
POSITION_ID=<id> RUN_ID=017 bash scripts/run-success.sh
python3 scripts/record-run.py results/timings/017.json
```

`scripts/run-fallback.sh` records the empty-book path and `scripts/run-slash.sh` records the
settlement timeout. `scripts/demo-video.sh` walks the demo-video beat sheet beat by beat, with
the narration and the measured numbers, for recording. The React dashboard lives in `dashboard/`:

```bash
cd dashboard && npm install && npm run dev
```

## Limitations

- The lending market, oracle and both USDC tokens are mocks; Morpho/Aave adapters and a Bidline vault
  hook are the next step. Nothing is live on Morpho.
- One bonded solver EOA. A permissionless solver registry is roadmap.
- Testnet only, no audit, owner-set oracle.
- Base settlement and Unichain confirmation are two phases, not one atomic transaction. The
  settle/slash boundary race is disclosed and bounded by the 90s demo timeout
  (`docs/10_RISK_AND_SECURITY.md`).
- EOA-only recipients for borrower surplus, winner collateral, solver payment and treasury; smart
  accounts need pull-based claims.
- Percentiles are a sample of 13 runs, not a latency guarantee. Public testnet RPCs occasionally drop
  requests; the scripts and the dashboard retry reads.

## Docs

`docs/` holds the full design: scope, architecture, contracts, Reactive wiring, frontend, testing,
deployment, demo/evidence, submission, execution plan and risk register. Start with
[`docs/RESULTS.md`](docs/RESULTS.md) for the evidence and [`docs/01_ARCHITECTURE.md`](docs/01_ARCHITECTURE.md)
for the design.

MIT licensed — see [`LICENSE`](LICENSE).
