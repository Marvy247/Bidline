# 06 — Deployment and Operations

**Purpose:** deploy the same contracts the tests exercise, wire them in the only order that avoids constructor cycles, fund both sides, and run the first real three-chain loop.

---

## 1. Prerequisites

| Item | Requirement |
|---|---|
| Foundry | Latest stable; `forge`, `cast`, `anvil` on PATH |
| Node | 20+ and `pnpm` or `npm` |
| Base Sepolia ETH | ≥ 0.2 ETH on the deployer |
| Unichain Sepolia ETH | ≥ 0.2 ETH on the deployer |
| Lasna REACT | ≥ 3 REACT on the deployer |
| Solver USDC (Base) | 10,000 test USDC |
| Solver USDC (Unichain) | 5,000 test USDC for the bond |
| Bidder USDC (Unichain) | 10,000 test USDC per bidder |
| Borrower WETH (Base) | 1 test WETH |
| Market USDC liquidity | 100,000 test USDC |

### 1.1 Faucets and bridges

- Base Sepolia ETH: Coinbase/Alchemy/QuickNode faucets.
- Unichain Sepolia ETH: Unichain faucet and bridge.
- Lasna REACT: Reactive faucet/portal; use the official docs link.
- Test USDC/WETH: mint from the deployed `MockUSDC`/`MockWETH`; no external faucet needed.

Do not use mainnet keys. Generate three fresh wallets:

```bash
cast wallet new
cast wallet new
cast wallet new
```

Store them in `.env` only. Add `.env` to `.gitignore`.

---

## 2. Environment

`.env.example`:

```bash
# Deployer
DEPLOYER_PRIVATE_KEY=0x...
BASE_SEPOLIA_RPC_URL=https://sepolia.base.org
UNICHAIN_SEPOLIA_RPC_URL=https://sepolia.unichain.org
LASNA_RPC_URL=https://lasna-rpc.rnk.dev/

# Actors
SOLVER_PRIVATE_KEY=0x...
SOLVER_ADDRESS=0x...
TREASURY_ADDRESS=0x...
BORROWER_PRIVATE_KEY=0x...
BORROWER_ADDRESS=0x...
BIDDER1_PRIVATE_KEY=0x...
BIDDER1_ADDRESS=0x...
BIDDER2_PRIVATE_KEY=0x...
BIDDER2_ADDRESS=0x...
BIDDER3_PRIVATE_KEY=0x...
BIDDER3_ADDRESS=0x...

# Verification (optional)
BASESCAN_API_KEY=
UNISCAN_API_KEY=

# Frontend
VITE_BASE_RPC=https://sepolia.base.org
VITE_UNI_RPC=https://sepolia.unichain.org
VITE_LASNA_RPC=https://lasna-rpc.rnk.dev/
```

`.gitignore` must include:

```text
.env
.env.*
!.env.example
broadcast/
cache/
out/
node_modules/
web/dist/
```

---

## 3. Address book

Keep a single `deployments.json` at the repo root. Every script and the frontend read it.

```json
{
  "network": "testnet",
  "chainIds": { "base": 84532, "lasna": 5318007, "unichain": 1301 },
  "system": {
    "baseCallbackProxy": "0x476F44b11F5C942c58f4c8E3d0300E5710743585",
    "uniCallbackProxy": "0x775c9B990ADe401060B78D0e98684eEf8d2466C1",
    "reactiveSystem": "0x8888888888888888888888888888888888888888",
    "cron": "0x0000000000000000000000000000000000fffFfF"
  },
  "base": {
    "weth": "{{BASE_WETH}}",
    "usdc": "{{BASE_USDC}}",
    "oracle": "{{BASE_ORACLE}}",
    "vault": "{{BASE_VAULT}}",
    "market": "{{BASE_MARKET}}",
    "deploymentBlock": 0
  },
  "unichain": {
    "usdc": "{{UNI_USDC}}",
    "auction": "{{UNI_AUCTION}}",
    "deploymentBlock": 0
  },
  "reactive": {
    "coordinator": "{{REACTIVE}}",
    "deploymentBlock": 0
  },
  "actors": {
    "solver": "{{SOLVER}}",
    "treasury": "{{TREASURY}}",
    "borrower": "{{BORROWER}}",
    "bidders": ["{{BIDDER_1}}", "{{BIDDER_2}}", "{{BIDDER_3}}"]
  },
  "explorers": {
    "base": "https://sepolia.basescan.org",
    "unichain": "https://sepolia.uniscan.xyz",
    "lasna": "https://lasna.reactscan.net"
  }
}
```

Fill the placeholders after deployment. `deploymentBlock` is the block at deployment, used by the frontend to limit log scans.

> **Explorer URLs:** verify the current Unichain and Lasna explorer domains before publishing. If a domain changes, update `deployments.json` only. Do not hard-code explorer URLs in components.

---

## 4. Deployment order

```mermaid
flowchart TD
    R["1. BidlineReactive<br/>Lasna"] --> A["2. BidlineAuction<br/>Unichain"]
    R --> M["4. MockLendingMarket<br/>Base"]
    T["3a. MockWETH / MockUSDC / MockOracle<br/>Base"] --> M
    V["3b. SolverVault<br/>Base"] --> M
    U["2a. MockUSDC<br/>Unichain"] --> A
    M --> VM["5. Vault.setMarket(market)"]
    A --> AC["6. Auction.configure(market, ...)"]
    R --> RC["7. Reactive.configure(market, auction, ...)"]
    AC --> B["8. Auction.registerSolver(bond)"]
    RC --> F["9. Fund + seed"]
```

**Why this order:**

- The market and auction constructors need the reactive address, so the reactive is deployed first.
- The market constructor needs the vault address, so the vault is deployed before the market.
- The vault needs the market address to authorize `pay`; deploy the vault first, then call `setMarket` after the market exists.
- The auction needs the market address only for `configure`, so the market can be deployed after the auction.
- The reactive needs both addresses, so `configure` is last. This breaks the constructor cycle.

---

## 5. Constructor arguments

### 5.1 `BidlineReactive` (Lasna)

```solidity
constructor(address owner_)
```

- `owner_` = deployer.
- No addresses in the constructor; `configure` sets them after the other contracts exist.

### 5.2 `BidlineAuction` (Unichain)

```solidity
constructor(
    address owner_,
    address callbackProxy_,
    address reactive_,
    address usdc_
)
```

- `owner_` = deployer.
- `callbackProxy_` = `0x775c9B990ADe401060B78D0e98684eEf8d2466C1`.
- `reactive_` = deployed `BidlineReactive`.
- `usdc_` = Unichain `MockUSDC`.

### 5.3 `MockLendingMarket` (Base)

```solidity
constructor(
    address owner_,
    address collateral_,
    address debt_,
    address oracle_,
    address vault_,
    address callbackProxy_,
    address reactive_,
    uint256 gracePeriod_,
    uint256 maxLTVBps_,
    uint256 liquidationThresholdBps_,
    uint256 penaltyBps_
)
```

Demo values:

| Argument | Value |
|---|---|
| `owner_` | Deployer |
| `collateral_` | Base `MockWETH` |
| `debt_` | Base `MockUSDC` |
| `oracle_` | `MockOracle` |
| `vault_` | `SolverVault` |
| `callbackProxy_` | `0x476F44b11F5C942c58f4c8E3d0300E5710743585` |
| `reactive_` | `BidlineReactive` |
| `gracePeriod_` | `300` (demo) / `1_800` (production) |
| `maxLTVBps_` | `7_500` |
| `liquidationThresholdBps_` | `8_000` |
| `penaltyBps_` | `500` |

### 5.4 `SolverVault` (Base)

```solidity
constructor(address usdc_, address owner_)
```

- `usdc_` = Base `MockUSDC`.
- `owner_` = solver address (or deployer, then transfer ownership to the solver).

### 5.5 `MockOracle` (Base)

```solidity
constructor(address owner_, uint256 initialPrice_, uint256 maxStaleness_)
```

- `initialPrice_` = `3_000e6`.
- `maxStaleness_` = `3_600`.

### 5.6 Tokens

`MockWETH(owner_)`, `MockUSDC(owner_)` on both chains. The owner is the deployer; mint is open.

---

## 6. Configure calls

### 6.1 `SolverVault.setMarket`

From the vault owner:

```solidity
vault.setMarket(address(market));
```

One-time. After this, only the market can call `pay`.

### 6.2 `BidlineAuction.configure`

From the auction owner:

```solidity
auction.configure(
    address(market),      // Base market
    84532,                // Base chain ID
    solver,               // active solver
    treasury,             // slashed-bond remainder
    50,                   // 0.5% solver fee
    5_000e6,              // minimum bond
    60,                   // demo duration
    90                    // demo settlement timeout
);
```

Production values: `duration = 300`, `settlementTimeout = 600`, `minBond = 5_000e6` or higher. The market's production grace period is `1_800` seconds: it must exceed `duration + settlementTimeout` plus a buffer. Keep `BidlineReactive.auctionDuration` and `settlementTimeout` equal to the auction's values; `scripts/setup.ts` asserts both.

`treasury` must be an EOA in the MVP. The slash remainder is transferred directly, and a reverting contract would brick `_slash`; `setTreasury` rejects contract addresses with `InvalidRecipient`. The solver must also be an EOA: `configure`/`setSolver` reject a contract because the solver payment at confirmation would revert. The winner's collateral recipient is checked at `bid`. Production should use pull-based claims or a multisig-aware payout.

### 6.3 `BidlineReactive.configure`

From the reactive owner:

```solidity
reactive.configure(
    address(market),
    address(auction),
    84532,                // Base
    1301,                 // Unichain
    60,                   // auction duration
    90,                   // settlement timeout
    30                    // open retry delay
);
```

This subscribes to the five events. CRON subscribes lazily on the first `PositionUnhealthy`.

### 6.4 `BidlineAuction.registerSolver`

From the solver:

```solidity
usdcUni.approve(address(auction), 5_000e6);
auction.registerSolver(5_000e6);
```

The solver's bond must be at least `minBond`. The bond is locked while `activeAuctionsBySolver[solver] > 0`.

### 6.5 Verify the wiring

```solidity
assert(market._CALLBACK_SENDER() == address(reactive));
assert(auction._CALLBACK_SENDER() == address(reactive));
assert(vault.market() == address(market));
assert(auction.config().market == address(market));
assert(reactive.market() == address(market));
assert(reactive.auction() == address(auction));
assert(reactive.baseChainId() == 84532);
assert(reactive.uniChainId() == 1301);
```

`_CALLBACK_SENDER` is public in `AbstractCallback`. If the getter is not exposed, add a view or read the immutable via the ABI.

---

## 7. Funding

### 7.1 Funding table

| Recipient | Chain | Asset | Amount | Method |
|---|---|---|---:|---|
| Market | Base | USDC | 100,000 | `MockUSDC.mint(market, 100_000e6)` |
| Market | Base | ETH (callback gas) | 0.1 | `BaseProxy.depositTo{value: 0.1 ether}(market)` |
| Auction | Unichain | ETH (callback gas) | 0.1 | `UniProxy.depositTo{value: 0.1 ether}(auction)` |
| Reactive | Lasna | REACT | 2 | `SYSTEM.depositTo{value: 2 ether}(reactive)` |
| Solver vault | Base | USDC | 10,000 | `MockUSDC.mint(solver, 10_000e6)`; approve; `vault.deposit` |
| Solver bond | Unichain | USDC | 5,000 | `MockUSDC.mint(solver, 5_000e6)`; approve; `registerSolver` |
| Borrower | Base | WETH | 1 | `MockWETH.mint(borrower, 1e18)` |
| Bidder 1–3 | Unichain | USDC | 10,000 each | `MockUSDC.mint(bidder, 10_000e6)` |
| Local liquidator | Base | USDC | 5,000 | `MockUSDC.mint(liquidator, 5_000e6)`; approve market |

### 7.2 Funding commands

Foundry:

```bash
# Base
cast send $BASE_USDC "mint(address,uint256)" $MARKET 100000000000 \
  --rpc-url $BASE_SEPOLIA_RPC_URL --private-key $DEPLOYER_PRIVATE_KEY

cast send $BASE_PROXY "depositTo(address)" $MARKET \
  --value 0.1ether --rpc-url $BASE_SEPOLIA_RPC_URL --private-key $DEPLOYER_PRIVATE_KEY

# Unichain
# The auction itself needs only ETH for callback gas. Test USDC is minted to the
# solver for the bond (§6.4) and to bidders for bids (§8.4).
cast send $UNI_PROXY "depositTo(address)" $AUCTION \
  --value 0.1ether --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --private-key $DEPLOYER_PRIVATE_KEY

# Lasna (native REACT)
cast send $SYSTEM "depositTo(address)" $REACTIVE \
  --value 2ether --rpc-url $LASNA_RPC_URL --private-key $DEPLOYER_PRIVATE_KEY
```

The `depositTo(address)` signature is from the Reactive docs, not from `reactive-lib-omni`'s interface. Use a small local interface or `cast` as above.

### 7.3 Buffer rules

Each callback contract has its own balance at the destination proxy. `depositTo(recipient)` credits that
recipient, and the proxy bills that balance for every callback. A contract that reaches zero (or carries
unpaid debt) silently stops receiving callbacks, including `confirmSettlement`; the reactive still sees the
authorization but the destination call never lands. Always fund the exact addresses that receive callbacks.

- Base market: at least `0.05 ETH` at the proxy.
- Unichain auction: at least `0.05 ETH` at the proxy.
- Reactive: at least `1 REACT`; check `SYSTEM.debt(reactive) == 0`.
- Solver vault: at least `5,000 USDC` after settlement.
- Bidders: at least the minimum next bid plus gas.

Run `scripts/setup.ts` before every demo. It aborts if a buffer is low. `scripts/new-position.sh` also pays
down any coordinator debt and tops the coordinator up before opening a position: in the 10-run campaign a
coordinator that fell below the cost of one `react()` stopped delivering callbacks, leaving two positions
stuck in `Pending` until they were cleared through the market grace period.

---

## 8. Seed data

### 8.1 Market liquidity

```solidity
usdcBase.mint(address(market), 100_000e6);
```

The market transfers debt USDC to borrowers from this balance. It does not need an approval.

### 8.2 Borrower position

```solidity
weth.mint(borrower, 1e18);
vm.prank(borrower);
weth.approve(address(market), 1e18);
vm.prank(borrower);
market.openPosition(1e18, 2_200e6, borrowerRecipient);
```

- `borrowerRecipient` is an address on Unichain. Use a dedicated demo wallet or the borrower's same key on Unichain.
- At price `3_000e6`, health is `1.09`; the position is healthy.
- Set the oracle to `2_700e6` to make it unhealthy.

### 8.3 Solver inventory

```solidity
usdcBase.mint(solver, 10_000e6);
vm.prank(solver);
usdcBase.approve(address(vault), 10_000e6);
vm.prank(solver);
vault.deposit(10_000e6);
```

### 8.4 Bidders

```solidity
for (address bidder : bidders) {
    usdcUni.mint(bidder, 10_000e6);
    vm.prank(bidder);
    usdcUni.approve(address(auction), type(uint256).max);
}
```

### 8.5 Local liquidator

```solidity
usdcBase.mint(liquidator, 5_000e6);
vm.prank(liquidator);
usdcBase.approve(address(market), type(uint256).max);
```

---

## 9. Deployment commands

### 9.1 Foundry scripts

```bash
# Lasna
forge script script/DeployReactive.s.sol:DeployReactive \
  --rpc-url $LASNA_RPC_URL --broadcast --private-key $DEPLOYER_PRIVATE_KEY

# Base
forge script script/DeployBase.s.sol:DeployBase \
  --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_PRIVATE_KEY

# Unichain
forge script script/DeployAuction.s.sol:DeployAuction \
  --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_PRIVATE_KEY

# Configure (run after both are deployed; use the chain-specific script)
forge script script/Configure.s.sol:Configure \
  --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --broadcast --private-key $DEPLOYER_PRIVATE_KEY
```

The scripts read addresses from environment variables or `deployments.json`. Prefer `deployments.json` so the same file is the source of truth. Foundry can read JSON with `vm.parseJsonAddress` and `vm.readFile`.

### 9.2 Script output

Each script must print:

```text
chain=base
contract=MockLendingMarket
address=0x...
tx=0x...
block=12345678
```

Copy the values into `deployments.json` immediately. Do not rely on `broadcast/` artifacts alone; they are gitignored.

### 9.3 Verify wiring after each deployment

```bash
cast call $MARKET "_CALLBACK_SENDER()(address)" --rpc-url $BASE_SEPOLIA_RPC_URL
cast call $AUCTION "_CALLBACK_SENDER()(address)" --rpc-url $UNICHAIN_SEPOLIA_RPC_URL
cast call $VAULT "market()(address)" --rpc-url $BASE_SEPOLIA_RPC_URL
cast call $REACTIVE "configured()(bool)" --rpc-url $LASNA_RPC_URL
```

---

## 10. Verification

### 10.1 Sourcify

```bash
forge verify-contract $ADDRESS src/base/MockLendingMarket.sol:MockLendingMarket \
  --chain-id 84532 \
  --verifier sourcify \
  --constructor-args $(cast abi-encode "constructor(address,address,address,address,address,address,address,uint256,uint256,uint256,uint256)" ...)
```

- Base Sepolia: Sourcify and Basescan.
- Unichain Sepolia: Sourcify if supported; otherwise Uniscan/Blockscout.
- Lasna: Reactscan indexes the contract; Sourcify support may be absent. Publish the source and address in the README.

### 10.2 If Sourcify fails

1. Check the compiler version and optimizer settings; they must match `foundry.toml`.
2. Check the constructor args.
3. Try the explorer's native verification UI.
4. If all fail, link the exact source file and commit hash in the README. Do not claim verification.

### 10.3 What to verify

- `BidlineReactive`
- `BidlineAuction`
- `MockLendingMarket`
- `SolverVault`
- `MockOracle`
- `MockWETH` / `MockUSDC` (optional)

### 10.4 Frontend deployment

```bash
cd web
npm ci
npm run build
vercel --prod
```

- Set the three `VITE_*_RPC` env vars in Vercel.
- Confirm the build does not require a live RPC for the judge fixture.
- Open the deployed URL in an incognito window; click through `/judge` and every proof link.

---

## 11. First live loop

### 11.1 Dry run on a fork

```bash
anvil --fork-url $BASE_SEPOLIA_RPC_URL
forge script script/Seed.s.sol:Seed --rpc-url http://127.0.0.1:8545 --broadcast
```

A fork cannot simulate the Reactive callback. Use it only to check the Base-side state and token balances.

### 11.2 Live sequence

1. `scripts/setup.ts` — check and fund.
2. `scripts/run.ts --run-id smoke` — create/reset the position, drop the oracle, `checkHealth`.
3. Watch the Lasna explorer for the `react()` transaction.
4. Watch Unichain for `AuctionOpened`.
5. Place a bid manually if the script's bidder fails.
6. Wait for the deadline; `close`.
7. Watch Base for `PositionSettled`.
8. Watch Unichain for `SettlementConfirmed`.
9. Run `scripts/verify.ts --run smoke`.

### 11.3 Acceptance

- `AuctionOpened` within 5 seconds of `PositionUnhealthy`.
- `PositionSettled` within 5 seconds of `AuctionSettled`.
- `SettlementConfirmed` within 5 seconds of `PositionSettled`.
- The value split matches the canonical numbers.
- No manual token transfer outside the scripts.

If the first loop fails, debug in this order:

1. Did the reactive `react()` fire? Check Reactscan and the subscription.
2. Did the callback reach Unichain? Check the proxy and the auction's auth.
3. Did the auction open? Check the solver bond and auction ID.
4. Did the bid land? Check USDC balance, allowance, min next bid.
5. Did `close` settle? Check the reserve and deadline.
6. Did Base settle? Check the vault balance and `paid[positionId]`.
7. Did confirm pay? Check the auction state and the borrower recipient.

---

## 12. Demo-day runbook

### 12.1 T-30 minutes

- [ ] `scripts/setup.ts` green.
- [ ] Oracle price set and fresh.
- [ ] Position healthy and funded.
- [ ] Solver vault ≥ 5,000 USDC.
- [ ] Solver bond ≥ 5,000 USDC.
- [ ] Three bidders ≥ 3,000 USDC each.
- [ ] Base market ETH ≥ 0.05.
- [ ] Unichain auction ETH ≥ 0.05.
- [ ] Reactive REACT ≥ 1, debt 0.
- [ ] Dashboard `/judge` loads with the latest fixture.
- [ ] Dashboard `/` reads all three chains.
- [ ] Explorer links open.

### 12.2 T-5 minutes

- [ ] Close the previous auction; start a fresh position ID.
- [ ] Set the oracle to `3_000e6`.
- [ ] Confirm `market.positions(newId).state == Healthy`.
- [ ] Have the fallback run fixture ready.
- [ ] Have the video backup ready.

### 12.3 During the run

- Start the screen recording.
- Drop the oracle to `2_700e6`.
- Call `checkHealth`.
- Narrate the timeline; do not read logs.
- Place three bids.
- Close at the deadline.
- Show the surplus.
- Open the three explorer tabs.
- Stop the recording.

### 12.4 If it fails

| Failure | Recovery |
|---|---|
| Reactive does not fire | Check debt/subscription; call `coverDebt`; retry `checkHealth` on a new position |
| Auction does not open | Check solver bond; check callback gas; retry via owner `retry` |
| No bids | Use the fallback run; explain the reserve |
| Base settlement fails | Check vault; if before timeout, top up and retry; otherwise slash and fallback |
| Confirm fails | Wait for CRON retry; if still stuck, owner `retry` |
| RPC down | Switch to the backup RPC; use the recorded fixture in the video |
| Dashboard down | Use the local build or the recorded video |

---

## 13. Troubleshooting

| Error | Likely cause | Fix |
|---|---|---|
| `NotAuthorized(sender, provider)` | Caller is not the callback proxy | Call through the proxy; check the address |
| `CallbackNotAuthorized(sender, expected)` | First payload arg is not the reactive | Encode `address(0)` first; check the reactive address |
| `InsufficientFunds(required, available)` | Callback contract or reactive is unfunded | `depositTo` / `coverDebt` |
| `StalePrice` | Oracle not updated | `setPrice`; retry |
| `HealthyPosition` | HF ≥ 1 | Drop the price or add debt |
| `InvalidState` | Wrong position/auction state | Read the state; use a new position |
| `BadAuctionId` | Market/auction config mismatch | Check chain ID and market address in `configure` |
| `SolverNotBonded` | Bond below `minBond` | `registerSolver` |
| `AuctionExists` | Reusing a position | New position ID |
| `BidTooLow` | Min next bid moved | Refresh and rebid |
| `AuctionExpired` | Deadline passed | Close and start a new run |
| `GraceNotExpired` | Local liquidation too early | Wait, or use `fallbackLiquidate` |
| `AlreadyPaid` | Vault paid twice | State is inconsistent; inspect |
| `ActiveAuctions` | Solver tries to withdraw/rotate mid-auction | Wait for confirm/slash |
| Reactive silent | Debt, paused, unsubscribed, wrong chain | Check `debt`, `active`, `configured`, subscriptions |
| Callback not landing | Proxy unfunded or gas too low | Fund; raise gas to 500k |
| Sourcify fails | Compiler/args mismatch | Recheck; use explorer UI |

---

## 14. Security operations

- Use fresh testnet wallets. Never commit a private key.
- Keep the deployer key offline after configuration.
- Transfer ownership to a multisig if one is available; otherwise document the EOA.
- Do not add a `rescue` function that can move auction escrow or market collateral.
- Do not change contracts after the submission; tx hashes must remain valid.
- If a key leaks, pause the reactive, rotate the solver, and disclose.

---

## 15. Deployment gate

Before the first live run:

- [ ] `deployments.json` has every address and chain ID.
- [ ] The market's `_CALLBACK_SENDER` is the reactive.
- [ ] The auction's `_CALLBACK_SENDER` is the reactive.
- [ ] The vault's `market` is the market.
- [ ] The auction's config market/baseChainId/solver/treasury are correct.
- [ ] The reactive's market/auction/chain IDs are correct.
- [ ] The solver bond is registered.
- [ ] The vault is funded.
- [ ] The callback contracts are funded.
- [ ] The reactive is funded and debt-free.
- [ ] The oracle is fresh.
- [ ] The seed position exists and is healthy.
- [ ] The frontend reads all three chains.
- [ ] The fixture is committed.

Proceed to [`07_DEMO_AND_EVIDENCE.md`](07_DEMO_AND_EVIDENCE.md).
