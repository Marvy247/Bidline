# 05 — Testing

**Purpose:** prove the mechanism locally before spending testnet gas, then prove it live. The suite is small, focused, and adversarial. It is not a test-count contest.

---

## 1. Testing philosophy

- **Invariants over counts.** A 60-test suite with three real invariants beats 150 trivial tests.
- **The full loop is one test.** The integration test executes every callback in order, with the same auth path as production.
- **Every bug found in a live run gets a regression test.** No exceptions.
- **No test depends on a live RPC.** Local tests use mocks. Live runs are separate and recorded.
- **Test the failure path first.** The fallback is the safety story; it must be as green as the happy path.
- **Measure gas.** A callback that exceeds its gas limit is a failed test, even if the logic is correct.

---

## 2. Test matrix

| Layer | Count | Scope | Command |
|---|---:|---|---|
| Market unit | 21 | Positions, health, freeze, settle, fallback, liquidate, auth | `forge test --match-contract MarketTest` |
| Auction unit | 36 | Open, bid, refund, anti-snipe, close, confirm, slash, bond, auth | `forge test --match-contract AuctionTest` |
| Reactive unit | 23 | Configure, route, decode, payload, CRON, pause, retry | `forge test --match-contract ReactiveTest` |
| Integration | 6 | Success, fallback, slash, auth, replay, idempotency | `forge test --match-contract IntegrationTest` |
| Invariants | 4 | Fund conservation, no double settlement, collateral, surplus | `forge test --match-contract InvariantsTest` |
| Fuzz | 5 | Reserve, increment, health, anti-snipe, split | Included |
| Live runs | 13 + 2 | Real three-chain loops (13 success, 1 fallback, 1 slash) | `scripts/run-success.sh` |

**Target:** 100+ assertions, 90 test functions, 4 invariants, 10 live runs. Report the real number; do not inflate. Current: 98 tests, 13 success runs, 1 fallback, 1 slash.

---

## 3. Foundry configuration

```toml
[profile.default]
src = "src"
test = "test"
out = "out"
libs = ["lib"]
solc_version = "0.8.29"
evm_version = "cancun"
optimizer = true
optimizer_runs = 200
gas_reports = ["MockLendingMarket", "SolverVault", "BidlineAuction", "BidlineReactive"]

[profile.ci]
fuzz = { runs = 1024 }
invariant = { runs = 64, depth = 64, fail_on_revert = false }
```

`fail_on_revert = false` in invariant tests is deliberate: handlers should reject invalid actions without failing the run. Every handler must document its `require` guards.

---

## 4. Test harness

### 4.1 `MockSystem`

The reactive contract hard-codes `SYSTEM = 0x8888...`. Put a mock at that address with `vm.etch`.

```solidity
contract MockSystem {
    struct Callback {
        uint256 chainId;
        address recipient;
        uint64 gasLimit;
        bytes payload;
    }

    Callback[] public callbacks;
    mapping(address => uint256) public debtOf;

    function subscribe(uint256, address, uint256, uint256, uint256, uint256) external {
        // record for assertions
    }

    function unsubscribe(uint256, address, uint256, uint256, uint256, uint256) external {
        // record
    }

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 calldata c) external {
        callbacks.push(Callback(c.chainId, c.recipient, c.gasLimit, c.payload));
    }

    function debt(address c) external view returns (uint256) {
        return debtOf[c];
    }

    function depositTo(address c) external payable {
        // credit
    }

    function executeReact(address reactive, IReactive.LogRecord calldata log) external {
        IReactive(reactive).react(log);
    }
}
```

**Setup:**

```solidity
MockSystem system = new MockSystem();
vm.etch(address(0x8888888888888888888888888888888888888888), address(system).code);
```

The mock has no constructor and no immutables, so its code works at the etched address. All storage lives at `0x8888`. If the mock needs initialization, call an `init()` function after etching.

### 4.2 `MockCallbackProxy`

```solidity
contract MockCallbackProxy {
    address public immutable reactive;
    mapping(address => uint256) public debtOf;

    constructor(address reactive_) {
        reactive = reactive_;
    }

    function debt(address c) external view returns (uint256) {
        return debtOf[c];
    }

    function depositTo(address) external payable {}

    function execute(address target, bytes calldata payload) external {
        bytes memory patched = payload;
        address sender = reactive;
        // payload = 4-byte selector + first ABI word. The 160-bit address field lives
        // in the first word, at memory offset 36 from the start of the bytes buffer.
        assembly {
            mstore(add(patched, 36), sender)
        }
        (bool ok, bytes memory ret) = target.call(patched);
        if (!ok) {
            assembly { revert(add(ret, 32), mload(ret)) }
        }
    }
}
```

**Why offset 36:** `patched` points at the length word; `patched + 32` is byte 0 of the payload (the selector). The first ABI argument is bytes 4–35, so its 32-byte word starts at `patched + 32 + 4 = patched + 36`. The mock writes a full word there. The high 96 bits are zero and the low 160 bits are the reactive address, matching the ABI address layout.

### 4.3 Chain ID simulation

- Call `vm.chainId(5318007)` before deploying the reactive, so its immutable `lasnaChainId` is `5318007`. Then switch to `84532` for the market and auction.
- The reactive's CRON log uses `chainId: 5318007` and `contractAddress: CRON`. The reactive compares it to `lasnaChainId`, not to `block.chainid` at react time, so the test can stay on `84532` for contract math.
- The reactive's `uniChainId` is `1301`. Logs are constructed with `chainId: 1301`; the mock system ignores the destination chain ID when executing locally. This simulates the cross-chain hop without a second EVM.
- The mock callback proxy executes the payload locally. Tests assert the requested destination chain ID and recipient before executing.

### 4.4 Log builders

```solidity
function _log(
    uint256 chainId,
    address contractAddress,
    uint256 topic0,
    uint256 topic1,
    uint256 topic2,
    uint256 topic3,
    bytes memory data
) internal pure returns (IReactive.LogRecord memory) {
    return IReactive.LogRecord({
        chainId: chainId,
        contractAddress: contractAddress,
        topic0: topic0,
        topic1: topic1,
        topic2: topic2,
        topic3: topic3,
        data: data,
        blockNumber: 0,
        opCode: 0,
        blockHash: 0,
        txHash: 0,
        logIndex: 0
    });
}
```

Use `abi.encode` for the data fields exactly as the event would.

---

## 5. Market tests

| # | Test | Setup | Expected |
|---:|---|---|---|
| M1 | `test_openPosition_transfers` | Borrower has 1 WETH; market has USDC | Collateral in market; debt to borrower; event |
| M2 | `test_openPosition_aboveLTV_reverts` | Debt above 75% LTV | Revert `AboveMaxLTV` |
| M3 | `test_openPosition_zeroRecipient_reverts` | `address(0)` | Revert `ZeroAddress` |
| M3b | `test_openPosition_contractRecipient_reverts` | Recipient has code | Revert `InvalidRecipient` |
| M4 | `test_repay_reducesDebt` | Healthy position | Debt down; USDC in market |
| M5 | `test_repay_pending_reverts` | After `checkHealth` | Revert `InvalidState` |
| M6 | `test_addCollateral` | Healthy | Collateral up |
| M7 | `test_withdrawCollateral_healthCheck` | Withdraw would breach HF | Revert |
| M8 | `test_checkHealth_healthy_reverts` | Price 3,000 | Revert `HealthyPosition` |
| M9 | `test_checkHealth_freezesTerms` | Price 2,700 | Frozen debt/penalty/collateral/value/`pendingGracePeriod`; state Pending |
| M10 | `test_checkHealth_staleOracle_reverts` | Warp past staleness | Revert `StalePrice` |
| M11 | `test_settleAuction_pullsVault` | Funded vault | Vault pays debt+penalty; collateral to winner; reserve up |
| M12 | `test_settleAuction_badSplit_reverts` | Bid != sum | Revert `BadSplit` |
| M13 | `test_settleAuction_badAuctionId_reverts` | Wrong ID | Revert `BadAuctionId` |
| M14 | `test_settleAuction_idempotent` | Call twice | Second returns; no transfer |
| M15 | `test_fallbackLiquidate_unlocksOnly` | Pending | State Fallback; no token movement |
| M16 | `test_liquidate_duringGrace_reverts` | Pending, before grace | Revert `GraceNotExpired` |
| M17 | `test_liquidate_afterGrace` | Pending, after grace | Pulls debt+penalty; collateral to liquidator; reserve up |
| M18 | `test_liquidate_afterFallback` | Fallback | Same as M17 |
| M19 | `test_liquidate_twice_reverts` | Liquidated | Revert `InvalidState` |
| M20 | `test_callback_unauthorized_reverts` | Direct call or wrong sender | `NotAuthorized` / `CallbackNotAuthorized` |

### 5.1 Market assertions

```solidity
assertEq(weth.balanceOf(winner), 1e18);
assertEq(usdc.balanceOf(address(vault)), 10_000e6 - 2_310e6);
assertEq(market.reserve(), 110e6);
assertEq(uint(market.positions(1).state), uint(PositionState.Settled));
```

---

## 6. Auction tests

| # | Test | Expected |
|---:|---|---|
| A1 | `test_configure_once` | Second call reverts `AlreadyConfigured` |
| A2 | `test_open_badAuctionId_reverts` | `BadAuctionId` |
| A3 | `test_open_unbondedSolver_reverts` | `SolverNotBonded` |
| A4 | `test_open_storesAndEmits` | All fields exact; `AuctionOpened` |
| A5 | `test_bid_atReserve` | Accepted; highest = reserve |
| A6 | `test_bid_belowReserve_reverts` | `BidTooLow` |
| A7 | `test_bid_minIncrement` | 1% or 1 USDC, whichever is larger |
| A8 | `test_outbid_refund` | Previous bidder refundable |
| A9 | `test_sameBidder_refund` | Previous amount refundable |
| A10 | `test_antiSnipe_extends` | Deadline +30, extensions 1 |
| A11 | `test_antiSnipe_maxThree` | Fourth bid does not extend |
| A12 | `test_bid_afterDeadline_reverts` | `AuctionExpired` |
| A13 | `test_close_beforeDeadline_reverts` | `AuctionNotExpired` |
| A14 | `test_close_success` | State Settled; fee/surplus exact |
| A15 | `test_close_noBids_fails` | State Failed; reason 0 |
| A16 | `test_close_belowReserve_fails` | State Failed; reason 1; bid refundable |
| A17 | `test_withdrawRefund` | USDC transferred; balance zero |
| A18 | `test_confirm_paysBoth` | Solver + borrower exact; state Confirmed |
| A19 | `test_confirm_wrongPosition_reverts` | `BadAuctionId` |
| A20 | `test_forceSlash_beforeTimeout_reverts` | `NotExpired`; the authenticated callback returns |
| A21 | `test_slash_refundsAndCompensates` | Winner refundable; borrower bond compensation; treasury remainder |
| A22 | `test_forceSlash` | Same as A21 without a callback |
| A23 | `test_withdrawBond_active_reverts` | `ActiveAuctions` |
| A24 | `test_withdrawBond_afterConfirm` | Allowed above minBond |
| A25 | `test_setSolver_active_reverts` | `ActiveAuctions` |
| A26 | `test_reentrantBidder` | `nonReentrant` blocks |
| A27 | `test_reserveMath` | Exact `2_321_608_041` |
| A28 | `test_previewSplit` | Exact fee/surplus |
| A29 | `test_bid_contractRecipient_reverts` | `InvalidRecipient` |
| A30 | `test_open_contractBorrowerRecipient_reverts` | `InvalidRecipient` |
| A31 | `test_setTreasury_contract_reverts` | `InvalidRecipient` |
| A32 | `test_configure_contractSolver_reverts` | `InvalidRecipient` |
| A33 | `test_setSolver_contract_reverts` | `InvalidRecipient` |
| A34 | `test_open_durationMismatch_reverts` | `BadDuration` |
| A35 | `test_setTreasury_activeAuction_reverts` | `ActiveAuctions` |
| A36 | `test_registerSolver_belowMin_reverts` | `BondTooLow` |

### 6.1 Fuzz tests

```solidity
function testFuzz_reserveCoversFee(uint256 debt, uint256 penalty, uint256 feeBps) public {
    debt = bound(debt, 1e6, 1_000_000e6);
    penalty = bound(penalty, 0, debt);
    feeBps = bound(feeBps, 0, 1_000);
    uint256 reserve = auction._reserve(debt + penalty, feeBps);
    uint256 fee = Math.mulDiv(reserve, feeBps, 10_000, Math.Rounding.Ceil);
    assertGe(reserve, debt + penalty + fee);
}
```

```solidity
function testFuzz_minNextBid(uint256 highest, uint256 next) public {
    highest = bound(highest, 1e6, 1_000_000e6);
    uint256 min = auction.minNextBid(highest);
    assertGt(min, highest);
}
```

```solidity
function testFuzz_healthFactor(uint256 collateral, uint256 price, uint256 debt) public {
    // bound; assert hf < 1 exactly when liquidatable
}
```

```solidity
function testFuzz_antiSnipe(uint64 elapsed, uint8 bids) public {
    // bound; assert extensions <= 3 and deadline <= original + 90
}
```

```solidity
function testFuzz_splitReconciles(uint256 bid) public {
    // bid >= reserve; fee + surplus + debt + penalty == bid
}
```

---

## 7. Reactive tests

See [`03_REACTIVE.md`](03_REACTIVE.md) §14 for the 23 cases. Highlights:

- `test_configure_subscribesAll`
- `test_react_onlySystem`
- `test_react_unknownTopic_returns`
- `test_positionUnhealthy_requestsOpen`
- `test_positionUnhealthy_idempotent`
- `test_auctionOpened_tracksDeadline`
- `test_auctionSettled_requestsSettle`
- `test_auctionFailed_requestsFallback`
- `test_positionSettled_requestsConfirm`
- `test_cron_retriesOpen`
- `test_cron_fallsBack`
- `test_cron_closesExpired`
- `test_cron_slashes`
- `test_cron_stops`
- `test_pause_unsubscribes`
- `test_resume_resubscribes`
- `test_retry_routes`
- `test_payloadFirstArgZero`
- `test_coverDebt`
- `test_withdraw_debtOutstanding_reverts`
- `test_topicConstants`

### 7.1 Payload assertion helper

```solidity
function _assertOpenPayload(bytes memory payload, uint256 auctionId, uint256 positionId) internal {
    (address first, uint256 aId, uint256 pId, address borrower, uint256 debt, uint256 penalty,
     uint256 coll, uint256 value, address collAsset, address debtAsset, address recipient, uint64 duration)
        = abi.decode(payload, (address, uint256, uint256, address, uint256, uint256, uint256, uint256, address, address, address, uint64));
    assertEq(first, address(0));
    assertEq(aId, auctionId);
    assertEq(pId, positionId);
    // ...
}
```

---

## 8. Integration test

### 8.1 Success loop

```text
1. vm.chainId(84532); deploy tokens, oracle, vault, market, auction.
2. Deploy reactive with vm.chainId(5318007); then vm.chainId(84532).
3. Configure auction (market, 84532, solver, treasury, 50, 5_000e6, 60, 90).
4. Configure reactive (market, auction, 84532, 1301, 60, 90, 30).
5. Register solver bond; fund vault.
6. Borrower opens 1 WETH / 2,200 USDC; oracle 3,000.
7. Oracle set 2,700; market.checkHealth(1).
8. Read the mock system's callback; assert chainId 1301, recipient auction, gas 400k.
9. proxy.execute(auction, payload); assert AuctionOpened.
10. Build the AuctionOpened log; system.executeReact(reactive, log).
11. Bidders bid 2,400 / 2,500 / 2,600.
12. Warp 61s; auction.close(auctionId).
13. Build the AuctionSettled log; system.executeReact(reactive, log).
14. proxy.execute(market, settlePayload); assert PositionSettled.
15. Build the PositionSettled log; system.executeReact(reactive, log).
16. proxy.execute(auction, confirmPayload); assert SettlementConfirmed.
17. Assert balances, reserve, bond, and events.
```

### 8.2 Fallback loop

Same through step 11, then:

- No bids; warp; close; `AuctionFailed(0)`.
- Execute the `fallbackLiquidate` callback; assert `FallbackEnabled`.
- Local liquidator approves 2,310 USDC; `liquidate`; assert collateral and reserve.
- Assert borrower surplus zero.

### 8.3 Slash loop

Same through settlement, but do not fund the vault (or make `pay` revert). Execute `settleAuction`; expect revert. Warp 91s; execute `slashSolver`; assert winner refundable, borrower compensation, treasury remainder, state Slashed. Execute `fallbackLiquidate`; assert fallback.

### 8.4 Auth tests

- Call `settleAuction` directly from the test → `NotAuthorized`.
- Call through the proxy with a wrong first arg → `CallbackNotAuthorized`.
- Replay the same callback → no second transfer.

### 8.5 Idempotency tests

- Call `settleAuction` twice → second returns; balances unchanged.
- Call `fallbackLiquidate` after settle → returns; no state change.
- Call `confirmSettlement` twice → second returns; balances unchanged.
- Call `slashSolver` twice → second returns; balances unchanged.

---

## 9. Invariant tests

### 9.1 Handler

```solidity
contract AuctionHandler is Test {
    BidlineAuction auction;
    MockUSDC usdc;
    address[] bidders;
    uint256[] ids;

    // ghost variables
    uint256 public ghostDeposits;
    uint256 public ghostRefunds;
    uint256 public ghostPayouts;

    function bid(uint256 idSeed, uint256 amount, uint256 bidderSeed) public {
        // bound; try/catch; update ghosts
    }

    function close(uint256 idSeed) public { ... }
    function confirm(uint256 idSeed) public { ... }
    function slash(uint256 idSeed) public { ... }
    function withdraw(uint256 bidderSeed) public { ... }
}
```

### 9.2 I1 — Fund conservation

```solidity
function invariant_fundConservation() public {
    uint256 liabilities = handler.ghostRefunds()
        + handler.ghostEscrow()
        + handler.ghostBonds();
    assertGe(usdc.balanceOf(address(auction)), liabilities);
}
```

The handler tracks:
- `ghostRefunds`: sum of `refundable`.
- `ghostEscrow`: sum of active highest bids.
- `ghostBonds`: sum of solver bonds.

### 9.3 I2 — No double settlement

```solidity
function invariant_noDoubleSettlement() public {
    for (uint256 i; i < ids.length; i++) {
        assertLe(handler.settlementCount(ids[i]), 1);
    }
}
```

The handler increments a counter in `settle`/`liquidate`; the invariant checks it never exceeds one.

### 9.4 I3 — Collateral conservation

```solidity
function invariant_collateralConservation() public {
    assertEq(
        weth.balanceOf(address(market)) + handler.ghostCollateralOut(),
        handler.ghostCollateralIn()
    );
}
```

### 9.5 I9 — Surplus conservation

```solidity
function invariant_surplusConservation() public {
    for each settled auction:
        assertEq(bid, debt + penalty + fee + surplus);
}
```

`I4` reserve safety is covered by `testFuzz_reserveCoversFee` in §6.1; it does not need a separate stateful handler. The stateful suite covers I1, I2, I3, and I9. I5–I8 and I10 are unit/integration assertions in the auth, oracle, bond, and open tests.

### 9.6 Handler rules

- Every handler action is wrapped in `try/catch`; invalid actions are ignored.
- The handler never calls a callback directly; it uses the mock proxy.
- The handler bounds all inputs to realistic ranges.
- The handler's ghost variables are updated only after a successful call.
- `fail_on_revert = false`; the handler itself must not revert on invalid input.

---

## 10. Gas tests

```solidity
function test_gas_openAuction() public {
    uint256 gasBefore = gasleft();
    proxy.execute(auction, payload);
    uint256 used = gasBefore - gasleft();
    assertLt(used, 300_000);
}
```

Targets:

| Function | Max |
|---|---:|
| `openAuction` | 300,000 |
| `bid` | 180,000 |
| `close` | 130,000 |
| `confirmSettlement` | 160,000 |
| `slashSolver` | 180,000 |
| `react` (worst path) | 600,000 |

If a target is exceeded, optimize before adding features.

---

## 11. Coverage

```bash
forge coverage --report summary --report lcov
```

Targets:

| Area | Line | Branch |
|---|---:|---:|
| Market | ≥ 95% | ≥ 85% |
| Vault | ≥ 95% | ≥ 85% |
| Auction | ≥ 95% | ≥ 85% |
| Reactive | ≥ 90% | ≥ 80% |

Do not chase 100% by testing getters. Cover every branch that moves funds or changes state.

---

## 12. Live smoke tests

### 12.1 Setup script

`scripts/setup.ts`:

- Load `.env` and `deployments.json`.
- Check balances on all three chains.
- Mint test USDC/WETH if needed.
- Approve the market, vault, and auction.
- Deposit solver inventory and bond.
- Fund the callback proxies and the reactive contract.
- Print a table of balances and debts.
- Abort if any buffer is below threshold.

### 12.2 Success run

`scripts/run.ts`:

1. Create a position (or reset the existing one).
2. Set the oracle to 3,000; wait.
3. Set the oracle to 2,700.
4. Call `checkHealth(1)`; record `t0` and the tx hash.
5. Poll for `AuctionOpened`; record `t2`.
6. Place three bids from three wallets; record each tx.
7. Wait for the deadline; call `close`; record `t3`.
8. Poll for `PositionSettled`; record `t4`.
9. Poll for `SettlementConfirmed`; record `t5`.
10. Read all receipts and block timestamps.
11. Write `results/runs/<id>.json` and append `results/latency.csv`.

### 12.3 Fallback run

- Same, but no bids.
- Close; poll for `AuctionFailed`.
- Wait for `FallbackEnabled`.
- Local liquidator calls `liquidate`.
- Record `Liquidated`.
- Write the JSON with `scenario: "fallback"`.

### 12.4 Slash run (optional)

- Settle an auction, but make the vault payment fail (empty vault).
- Wait for the timeout; call `forceSlash` or let CRON call it.
- Record `SolverSlashed` and `FallbackEnabled`.
- Restore the vault for the next run.

### 12.5 Verification script

`scripts/verify.ts`:

- For each run JSON:
  - Every tx hash has a successful receipt.
  - Every event is present in the receipt logs.
  - The auction ID matches the hash.
  - The value split sums to the collateral value.
  - The latencies match the block timestamps.
  - The explorer URLs return 200 (optional; rate-limited).
- Fail loudly on a missing hop.

### 12.6 Acceptance

- 13/13 success runs.
- 1/1 fallback run.
- 1/1 slash run (`scripts/run-slash.sh`).
- Every run has seven economic hops.
- No run has a manual fund transfer outside the scripts.
- p50/p95 computed from the CSV, not hand-typed.

---

## 13. CI

`.github/workflows/ci.yml`:

```yaml
name: ci
on: [push, pull_request]
jobs:
  contracts:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with: { submodules: recursive }
      - uses: foundry-rs/foundry-toolchain@v1
      - run: forge fmt --check
      - run: forge build --sizes
      - run: forge test -vvv
      - run: forge test --profile ci
  web:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with: { node-version: 20 }
      - run: cd web && npm ci && npm run build
```

- No secrets in CI.
- The live scripts are not run in CI.
- The fixture build must not require a live RPC.

---

## 14. Bug triage

| Severity | Definition | Action |
|---|---|---|
| S0 | Funds can be stolen or double-spent | Stop everything; fix; add regression; re-run all tests |
| S1 | The loop cannot complete | Stop feature work; fix before the next live run |
| S2 | A wrong number or broken link | Fix before submission |
| S3 | Cosmetic | Fix only if time remains |

Every S0/S1 gets a test named after the bug and a line in `docs/LIMITATIONS.md` if it remains.

---

## 15. Testing gate

Before the first live run:

- [ ] `forge build` passes.
- [ ] `forge test` passes.
- [ ] Integration success, fallback, and slash tests pass.
- [ ] Four invariants pass with the CI profile.
- [ ] Fuzz tests pass with 1,024 runs.
- [ ] Gas targets are met.
- [ ] Coverage targets are met.
- [ ] The topic regression test passes.
- [ ] The callback auth regression passes.
- [ ] The web build passes.

Before submission:

- [ ] 13 success runs verified.
- [ ] 1 fallback run verified.
- [ ] 1 slash run verified.
- [ ] Every run JSON matches the CSV.
- [ ] `docs/RESULTS.md` is generated from the CSV.
- [ ] No test is skipped or `vm.assume`-ed into irrelevance.

Proceed to [`06_DEPLOYMENT.md`](06_DEPLOYMENT.md).
