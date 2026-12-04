# 02 — Contract Specification

**Purpose:** define every contract, storage field, function, event, error, modifier, formula, and edge case before writing Solidity. This is the document the contract lead codes against.

---

## 1. Conventions

- Solidity `0.8.29`, OpenZeppelin 5.x, `SafeERC20`, `ReentrancyGuard`, `Ownable`, `Math`.
- All token amounts are `uint256`.
- USDC: 6 decimals. WETH: 18 decimals.
- Price: USDC per whole WETH, 6 decimals (`2_700e6` = $2,700).
- Health factor: 18 decimals (`1e18` = 1.0).
- BPS: `10_000`.
- `nonReentrant` on every function that moves tokens or changes state that moves tokens.
- Checks-effects-interactions everywhere.
- Custom errors, not require strings, for new code. A few `require` strings in tests are fine.
- Events use indexed identifiers and non-indexed amounts.
- No `selfdestruct`, no `delegatecall`, no upgradeable proxies.

---

## 2. `MockERC20`, `MockWETH`, `MockUSDC`

### 2.1 Purpose

Open-mint test assets. Not production tokens. Anyone can mint on testnet so judges can bid.

### 2.2 `MockERC20`

```solidity
contract MockERC20 is ERC20, Ownable {
    uint8 private immutable _decimals;

    constructor(string memory name_, string memory symbol_, uint8 decimals_, address owner_)
        ERC20(name_, symbol_)
        Ownable(owner_)
    {
        _decimals = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function burn(uint256 amount) external {
        _burn(msg.sender, amount);
    }
}
```

- `mint` is intentionally permissionless. The README says "test tokens, open mint."
- `burn` burns only the caller's balance. No allowance is needed, and no third party can be burned. Test token, no value at risk.

### 2.3 `MockWETH`

```solidity
contract MockWETH is MockERC20 {
    constructor(address owner_) MockERC20("Mock Wrapped Ether", "mWETH", 18, owner_) {}
}
```

### 2.4 `MockUSDC`

```solidity
contract MockUSDC is MockERC20 {
    constructor(address owner_) MockERC20("Mock USD Coin", "mUSDC", 6, owner_) {}
}
```

### 2.5 Acceptance

- `decimals()` returns 18 / 6.
- `mint` increases balance.
- `burn` decreases balance.
- No transfer restrictions.

---

## 3. `MockOracle`

### 3.1 Purpose

A deterministic, owner-set price with a staleness check. The demo drops the price from $3,000 to $2,700.

### 3.2 Storage

```solidity
uint256 public price;          // USDC per WETH, 6 decimals
uint256 public updatedAt;      // Unix seconds
uint256 public maxStaleness;   // seconds
```

### 3.3 Functions

```solidity
constructor(address owner_, uint256 initialPrice_, uint256 maxStaleness_) Ownable(owner_) {
    if (initialPrice_ == 0) revert InvalidPrice();
    if (maxStaleness_ < 60 || maxStaleness_ > 7 days) revert InvalidStaleness();
    price = initialPrice_;
    updatedAt = block.timestamp;
    maxStaleness = maxStaleness_;
}

function setPrice(uint256 newPrice) external onlyOwner {
    if (newPrice == 0) revert InvalidPrice();
    price = newPrice;
    updatedAt = block.timestamp;
    emit PriceUpdated(newPrice, block.timestamp);
}

function latestPrice() external view returns (uint256 price_, uint256 updatedAt_) {
    return (price, updatedAt);
}

function isFresh() public view returns (bool) {
    return updatedAt != 0 && block.timestamp <= updatedAt + maxStaleness;
}

function setMaxStaleness(uint256 newMax) external onlyOwner {
    if (newMax < 60 || newMax > 7 days) revert InvalidStaleness();
    maxStaleness = newMax;
}
```

### 3.4 Events and errors

```solidity
event PriceUpdated(uint256 price, uint256 updatedAt);
error InvalidPrice();
error InvalidStaleness();
```

### 3.5 Notes

- The market calls `latestPrice()` and enforces freshness itself. The oracle also exposes `isFresh()` for the frontend.
- No deviation guard in the MVP. The demo needs a 10% drop. The README says "owner-set mock oracle; production uses Chainlink/Pyth with deviation and staleness checks."
- A production adapter must not use this oracle.

### 3.6 Acceptance

- Setting the price emits `PriceUpdated`.
- A zero price reverts.
- A stale price is detectable.
- Only the owner can set the price.

---

## 4. `MockLendingMarket`

### 4.1 Purpose

The reference lending market. It holds collateral and USDC liquidity, computes health, freezes auction terms, blocks local liquidation while pending, settles an auction, and falls back to local liquidation.

### 4.2 Inheritance

```solidity
contract MockLendingMarket is AbstractCallback, ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;
    ...
}
```

`AbstractCallback(IPayable(callbackProxy_), reactive_)` provides:

- `_SERVICE_PROVIDER` = Base callback proxy.
- `_CALLBACK_SENDER` = authorized reactive contract.
- `onlyServiceProvider` and `onlyCallbackSender(address)` modifiers.

### 4.3 Constructor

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
    Ownable(owner_)
    AbstractCallback(IPayable(callbackProxy_), reactive_)
{
    // nonzero checks
    // 0 < maxLTVBps_ <= liquidationThresholdBps_ <= 9_500
    // penaltyBps_ <= 2_000
    // gracePeriod_ between 30 and 3_600
}
```

### 4.4 Immutables and storage

```solidity
address public immutable collateral;
address public immutable debt;
address public immutable oracle;
address public immutable vault;

uint256 public maxLTVBps;
uint256 public liquidationThresholdBps;
uint256 public penaltyBps;
uint256 public gracePeriod;

uint256 public nextPositionId = 1;
uint256 public reserve;                 // USDC accrued penalties
mapping(uint256 => Position) public positions;

struct Position {
    address borrower;
    address borrowerRecipient;
    uint256 collateralAmount;
    uint256 debtAmount;
    uint256 auctionDebt;
    uint256 auctionPenalty;
    uint256 auctionCollateral;
    uint256 auctionCollateralValue;
    uint256 pendingSince;
    uint256 pendingGracePeriod;   // frozen at checkHealth
    PositionState state;
}

enum PositionState {
    None,
    Healthy,
    Pending,
    Settled,
    Fallback,
    Liquidated
}
```

### 4.5 Functions

#### `openPosition`

```solidity
function openPosition(
    uint256 collateralAmount,
    uint256 debtAmount,
    address borrowerRecipient
) external nonReentrant returns (uint256 positionId);
```

- `collateralAmount > 0`, `debtAmount > 0`, `borrowerRecipient != 0`.
- `borrowerRecipient.code.length == 0`; otherwise revert `InvalidRecipient`. The surplus and timeout compensation are paid to this address on Unichain. A reverting contract would brick confirmation and slashing. The MVP accepts EOAs only; production should use pull-based claims.
- Transfer `collateralAmount` of `collateral` from `msg.sender`.
- `price = _freshPrice()`.
- `value = _collateralValue(collateralAmount, price)`.
- Require `debtAmount <= value * maxLTVBps / 10_000`; otherwise revert `AboveMaxLTV`.
- Require `IERC20(debt).balanceOf(address(this)) >= debtAmount`; otherwise revert `InsufficientLiquidity`.
- Transfer `debtAmount` of `debt` to `msg.sender`.
- Store position: `borrower = msg.sender`, `borrowerRecipient`, `collateralAmount`, `debtAmount`, `state = Healthy`.
- `positionId = nextPositionId++`.
- Emit `PositionOpened`.

**Why the market holds USDC liquidity:** the deployer seeds it. The market is a simplified pool, not a real lender. The README says so.

#### `repay`

```solidity
function repay(uint256 positionId, uint256 amount) external nonReentrant;
```

- `state == Healthy`.
- `amount > 0` and `amount <= debtAmount`.
- Transfer `amount` USDC from `msg.sender`.
- `debtAmount -= amount`.
- Emit `Repaid`.
- If `debtAmount == 0`, the position remains `Healthy` and collateral is withdrawable.

**Who can repay:** anyone. Repaying someone else's debt is a gift; it cannot harm the borrower. The demo does not use it.

#### `addCollateral`

```solidity
function addCollateral(uint256 positionId, uint256 amount) external nonReentrant;
```

- `msg.sender == position.borrower`.
- `state == Healthy`.
- Transfer collateral; increase `collateralAmount`; emit.

#### `withdrawCollateral`

```solidity
function withdrawCollateral(uint256 positionId, uint256 amount) external nonReentrant;
```

- `msg.sender == position.borrower`.
- `state == Healthy`.
- `amount <= collateralAmount`.
- Decrease; if `debtAmount > 0`, require `healthFactor(positionId) >= 1e18`.
- Transfer collateral; emit.

#### `setBorrowerRecipient`

```solidity
function setBorrowerRecipient(uint256 positionId, address recipient) external;
```

- `msg.sender == position.borrower`.
- `state == Healthy`.
- `recipient != 0`.
- `recipient.code.length == 0`; otherwise revert `InvalidRecipient`.
- Store; emit `BorrowerRecipientSet`.

#### `checkHealth`

```solidity
function checkHealth(uint256 positionId) external;
```

- `state == Healthy`.
- `price = _freshPrice()`.
- `hf = _healthFactor(position, price)`.
- Require `hf < 1e18`.
- Freeze:
  - `auctionDebt = debtAmount`
  - `auctionPenalty = debtAmount * penaltyBps / 10_000`
  - `auctionCollateral = collateralAmount`
  - `auctionCollateralValue = collateralAmount * price / 1e18`
- `pendingSince = block.timestamp`
- `pendingGracePeriod = gracePeriod`
- `state = Pending`
- Emit `PositionUnhealthy(positionId, borrower, auctionDebt, auctionPenalty, auctionCollateral, auctionCollateralValue, collateral, debt, borrowerRecipient)`.

**Permissionless.** A watcher, the borrower, or the market itself can call it. A healthy position reverts; a pending position reverts (already pending). Use `require(state == Healthy, "not healthy state")`.

**Front-running guard:** the moment this transaction lands, `state = Pending`. `liquidate` checks the state and the grace period. A local bot cannot liquidate in the same block unless it is after the grace period, which it is not.

#### `settleAuction`

```solidity
function settleAuction(
    address reactive_,
    uint256 positionId,
    uint256 auctionId,
    address winner,
    address winnerRecipient,
    uint256 bidAmount,
    uint256 solverFee,
    uint256 borrowerSurplus
)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
    nonReentrant
;
```

- If `state != Pending`, return (idempotent for `Settled`; safe no-op for `Fallback`, `Liquidated`, and `None`). A late settlement callback must not revert; the auction's timeout path handles it.
- Require `auctionId == _auctionId(positionId)`.
- Require `winner != 0 && winnerRecipient != 0`.
- Require `winnerRecipient.code.length == 0`; otherwise revert `InvalidRecipient`. Defense in depth: the auction also rejects contract recipients at `bid`, and a reverting recipient would otherwise fail the collateral transfer and force a slash.
- `debt = position.auctionDebt`; `penalty = position.auctionPenalty`.
- Require `bidAmount == debt + penalty + solverFee + borrowerSurplus`.
- Require `bidAmount >= debt + penalty`.
- `ISolverVault(vault).pay(positionId, debt + penalty)`.
  - This transfers `debt + penalty` USDC from the vault to the market.
  - It reverts if the vault is unfunded or already paid. A revert fails the callback; the auction times out and slashes.
- `position.debtAmount = 0`.
- `position.state = Settled`.
- `position.pendingSince = 0`.
- `position.pendingGracePeriod = 0`.
- `reserve += penalty`.
- Transfer `position.auctionCollateral` collateral to `winnerRecipient`.
- Set `position.collateralAmount = 0`.
- Emit `PositionSettled(positionId, auctionId, winner, bidAmount, debt + penalty, solverFee, borrowerSurplus)`. The `repaidAmount` field is the vault repayment, not the solver's confirmation payout.

**Why the split check:** the callback is authenticated, but the market still verifies that the auction's numbers are internally consistent with the frozen debt and penalty. It never trusts the callback for the amount it pulls from the vault.

**What the market does not do:** it does not verify the bid against the auction's reserve. The auction does that. The market only requires `bid >= debt + penalty` and the exact split.

#### `fallbackLiquidate`

```solidity
function fallbackLiquidate(
    address reactive_,
    uint256 positionId,
    uint256 auctionId
)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
;
```

- If `state != Pending`, return.
- Require `auctionId == _auctionId(positionId)`.
- `state = Fallback`.
- `pendingSince = 0`.
- `pendingGracePeriod = 0`.
- Emit `FallbackEnabled(positionId, auctionId)`.
- Does not move funds. Does not clear frozen terms. `liquidate` uses them.

#### `liquidate`

```solidity
function liquidate(uint256 positionId) external nonReentrant;
```

- `position.state == Pending && block.timestamp > pendingSince + pendingGracePeriod`, **or** `position.state == Fallback`.
- `auctionDebt > 0`.
- `cost = auctionDebt + auctionPenalty`.
- Transfer `cost` USDC from `msg.sender` to the market.
- `position.debtAmount = 0`.
- `position.state = Liquidated`.
- `position.pendingSince = 0`.
- `position.pendingGracePeriod = 0`.
- `reserve += auctionPenalty`.
- Transfer `position.auctionCollateral` collateral to `msg.sender`.
- Set `position.collateralAmount = 0`.
- Emit `Liquidated(positionId, msg.sender, auctionDebt, auctionPenalty, auctionCollateral)`.

**Local liquidation economics:** the liquidator pays `debt + penalty` and receives all collateral. At the demo price, that is 2,310 paid for 2,700 of collateral, a 390 profit. The borrower receives zero. This is the baseline Bidline improves.

**Why the callback is not doing the liquidation:** see [`01_ARCHITECTURE.md`](01_ARCHITECTURE.md) §4.2. It avoids a trusted fallback liquidator and a failing token transfer inside a callback.

#### `healthFactor`

```solidity
function healthFactor(uint256 positionId) public view returns (uint256);
```

```text
value = collateralAmount * price / 1e18
riskAdjusted = value * liquidationThresholdBps / 10_000
hf = riskAdjusted * 1e18 / debtAmount
```

- If `debtAmount == 0`, return `type(uint256).max`.
- If the oracle is stale, revert `StalePrice`; never return `0`.

#### `collateralValue`

```solidity
function collateralValue(uint256 positionId) public view returns (uint256);
```

```text
collateralAmount * price / 1e18
```

#### `auctionId`

```solidity
function auctionId(uint256 positionId) public view returns (uint256) {
    return uint256(keccak256(abi.encode(block.chainid, address(this), positionId)));
}
```

The auction contract uses the same formula with `baseChainId = 84532`.

#### Admin

```solidity
function setRiskParams(uint256 maxLTVBps_, uint256 liquidationThresholdBps_, uint256 penaltyBps_) external onlyOwner;
function setGracePeriod(uint256 gracePeriod_) external onlyOwner;
function depositLiquidity(uint256 amount) external nonReentrant;
function withdrawReserve(address to, uint256 amount) external onlyOwner nonReentrant;
function rescueToken(address token, address to, uint256 amount) external onlyOwner;
```

- `setRiskParams`: `maxLTVBps_ <= liquidationThresholdBps_ <= 9_500`; `penaltyBps_ <= 2_000`. Does not affect frozen positions. Emits `RiskParamsUpdated`.
- `setGracePeriod`: 30–3,600 seconds. Applies to future `checkHealth` calls; an existing `Pending` position keeps the `pendingGracePeriod` frozen at its transition. Emits `GracePeriodUpdated`.
- `depositLiquidity`: anyone can transfer USDC to the market; emits `LiquidityDeposited`.
- `withdrawReserve`: `amount <= reserve`; `reserve -= amount`; transfer; emit `ReserveWithdrawn`.
- `rescueToken`: cannot rescue `collateral` or `debt`; prevents an owner from draining user funds. Emits `TokenRescued`.

### 4.6 Events

```solidity
event PositionOpened(
    uint256 indexed positionId,
    address indexed borrower,
    uint256 collateralAmount,
    uint256 debtAmount,
    address borrowerRecipient
);

event PositionUnhealthy(
    uint256 indexed positionId,
    address indexed borrower,
    uint256 debtAmount,
    uint256 penaltyAmount,
    uint256 collateralAmount,
    uint256 collateralValue,
    address collateralAsset,
    address debtAsset,
    address borrowerRecipient
);

event PositionSettled(
    uint256 indexed positionId,
    uint256 indexed auctionId,
    address indexed winner,
    uint256 bidAmount,
    uint256 repaidAmount,
    uint256 solverFee,
    uint256 borrowerSurplus
);

event FallbackEnabled(
    uint256 indexed positionId,
    uint256 indexed auctionId
);

event Liquidated(
    uint256 indexed positionId,
    address indexed liquidator,
    uint256 debtRepaid,
    uint256 penaltyPaid,
    uint256 collateralSeized
);

event Repaid(uint256 indexed positionId, address indexed payer, uint256 amount);
event CollateralAdded(uint256 indexed positionId, uint256 amount);
event CollateralWithdrawn(uint256 indexed positionId, uint256 amount);
event BorrowerRecipientSet(uint256 indexed positionId, address recipient);
event LiquidityDeposited(address indexed from, uint256 amount);
event ReserveWithdrawn(address indexed to, uint256 amount);
event RiskParamsUpdated(uint256 maxLTVBps, uint256 liquidationThresholdBps, uint256 penaltyBps);
event GracePeriodUpdated(uint256 gracePeriod);
event TokenRescued(address indexed token, address indexed to, uint256 amount);
```

### 4.7 Errors

```solidity
error ZeroAddress();
error InvalidAmount();
error InvalidRecipient();
error AboveMaxLTV();
error InvalidState();
error HealthyPosition();
error NotBorrower();
error StalePrice();
error InvalidPrice();
error BadAuctionId();
error BadSplit();
error InsufficientLiquidity();
error GraceNotExpired();
error NotLiquidatable();
error RiskParams();
error GracePeriod();
error CannotRescue();
```

### 4.8 Modifiers

- `nonReentrant` from OpenZeppelin.
- `onlyServiceProvider` from `AbstractPayer`.
- `onlyCallbackSender(address)` from `AbstractCallback`.

### 4.9 Pseudocode: `checkHealth`

```solidity
function checkHealth(uint256 positionId) external {
    Position storage p = positions[positionId];
    if (p.state != PositionState.Healthy) revert InvalidState();

    uint256 price = _freshPrice();
    if (_healthFactor(p, price) >= 1e18) revert HealthyPosition();

    p.auctionDebt = p.debtAmount;
    p.auctionPenalty = Math.mulDiv(p.debtAmount, penaltyBps, 10_000);
    p.auctionCollateral = p.collateralAmount;
    p.auctionCollateralValue = Math.mulDiv(p.collateralAmount, price, 1e18);
    p.pendingSince = block.timestamp;
    p.pendingGracePeriod = gracePeriod;
    p.state = PositionState.Pending;

    emit PositionUnhealthy(
        positionId,
        p.borrower,
        p.auctionDebt,
        p.auctionPenalty,
        p.auctionCollateral,
        p.auctionCollateralValue,
        collateral,
        debt,
        p.borrowerRecipient
    );
}
```

### 4.10 Pseudocode: `settleAuction`

```solidity
function settleAuction(...) external onlyServiceProvider onlyCallbackSender(reactive_) nonReentrant {
    Position storage p = positions[positionId];
    if (p.state != PositionState.Pending) return; // idempotent; late callback is a safe no-op
    if (auctionId != _auctionId(positionId)) revert BadAuctionId();
    if (winner == address(0) || winnerRecipient == address(0)) revert ZeroAddress();
    if (winnerRecipient.code.length != 0) revert InvalidRecipient();

    uint256 debtAmount = p.auctionDebt;
    uint256 penaltyAmount = p.auctionPenalty;
    if (bidAmount != debtAmount + penaltyAmount + solverFee + borrowerSurplus) revert BadSplit();
    if (bidAmount < debtAmount + penaltyAmount) revert BadSplit();

    ISolverVault(vault).pay(positionId, debtAmount + penaltyAmount);

    p.debtAmount = 0;
    p.state = PositionState.Settled;
    p.pendingSince = 0;
    p.pendingGracePeriod = 0;
    reserve += penaltyAmount;

    uint256 collateralAmount = p.auctionCollateral;
    p.collateralAmount = 0;
    IERC20(collateral).safeTransfer(winnerRecipient, collateralAmount);

    emit PositionSettled(
        positionId,
        auctionId,
        winner,
        bidAmount,
        debtAmount + penaltyAmount,
        solverFee,
        borrowerSurplus
    );
}
```

### 4.11 Edge cases

| Case | Behavior |
|---|---|
| Oracle stale at `checkHealth` | Revert `StalePrice`; no pending |
| Oracle stale at `settleAuction` | Allowed; terms were frozen while fresh. The auction already priced the collateral. |
| Bid split does not add up | Revert `BadSplit`; callback fails; timeout slashes |
| Vault unfunded | `pay` reverts; callback fails; timeout slashes |
| Position already settled | Return; no double transfer |
| Position already fallback or liquidated | `settleAuction` returns; the auction's timeout path refunds/slashes |
| Local liquidation during pending | Revert `GraceNotExpired` until grace passes |
| Local liquidation after fallback | Allowed immediately |
| Borrower tries to withdraw collateral while pending | Revert `InvalidState` |
| Borrower tries to repay while pending | Revert `InvalidState` |
| Borrower recipient is a contract | Revert `InvalidRecipient` at open/set |
| Winner recipient is a contract | Revert `InvalidRecipient` at settlement (the auction already rejects it at bid) |
| Debt exceeds max LTV | Revert `AboveMaxLTV` |
| Market lacks debt liquidity | Revert `InsufficientLiquidity` |
| Owner changes risk params during pending | Allowed, but frozen terms protect the position |
| Owner tries to rescue collateral/debt | Revert `CannotRescue` |
| Reentrancy through token | `nonReentrant` on all token-moving functions |

### 4.12 Acceptance

- [ ] `checkHealth` emits exactly the indexed/data layout in §4.6.
- [ ] `auctionId` matches the auction contract's computation.
- [ ] A local liquidator cannot liquidate during the grace period.
- [ ] A local liquidator can liquidate after grace with no auction.
- [ ] `settleAuction` pulls exactly `debt + penalty` from the vault.
- [ ] `settleAuction` transfers exactly the frozen collateral.
- [ ] A second `settleAuction` is a no-op.
- [ ] `fallbackLiquidate` only unlocks; it never moves funds.
- [ ] `reserve` increases by the penalty on both settlement and local liquidation.
- [ ] Contract recipient addresses are rejected; EOA recipients succeed.
- [ ] All token movements are `SafeERC20`.

---

## 5. `SolverVault`

### 5.1 Purpose

Hold the solver's pre-funded USDC on Base. The market pulls `debt + penalty` for a specific position. The vault pays once per position.

### 5.2 Storage

```solidity
address public immutable usdc;
address public market;
bool public marketSet;
uint256 public minBalance;
mapping(uint256 => bool) public paid;
```

### 5.3 Functions

```solidity
constructor(address usdc_, address owner_) Ownable(owner_) {
    if (usdc_ == address(0)) revert ZeroAddress();
    usdc = usdc_;
}

function setMarket(address market_) external onlyOwner {
    if (marketSet) revert AlreadySet();
    if (market_ == address(0)) revert ZeroAddress();
    market = market_;
    marketSet = true;
    emit MarketSet(market_);
}

function deposit(uint256 amount) external nonReentrant {
    if (amount == 0) revert InvalidAmount();
    IERC20(usdc).safeTransferFrom(msg.sender, address(this), amount);
    emit Deposited(msg.sender, amount);
}

function withdraw(uint256 amount) external onlyOwner nonReentrant {
    if (amount == 0) revert InvalidAmount();
    if (IERC20(usdc).balanceOf(address(this)) - amount < minBalance) revert MinBalance();
    IERC20(usdc).safeTransfer(msg.sender, amount);
    emit Withdrawn(msg.sender, amount);
}

function setMinBalance(uint256 newMin) external onlyOwner {
    minBalance = newMin;
    emit MinBalanceUpdated(newMin);
}

function pay(uint256 positionId, uint256 amount) external nonReentrant {
    if (msg.sender != market) revert NotMarket();
    if (paid[positionId]) revert AlreadyPaid();
    if (amount == 0) revert InvalidAmount();
    paid[positionId] = true;
    IERC20(usdc).safeTransfer(market, amount);
    emit SettlementPaid(positionId, amount);
}

function available() external view returns (uint256) {
    return IERC20(usdc).balanceOf(address(this));
}
```

### 5.4 Events and errors

```solidity
event MarketSet(address indexed market);
event Deposited(address indexed solver, uint256 amount);
event Withdrawn(address indexed solver, uint256 amount);
event MinBalanceUpdated(uint256 minBalance);
event SettlementPaid(uint256 indexed positionId, uint256 amount);

error ZeroAddress();
error AlreadySet();
error InvalidAmount();
error NotMarket();
error AlreadyPaid();
error MinBalance();
```

### 5.5 Notes

- The vault does not know which auctions are open. The solver could withdraw inventory before settlement. The bond on Unichain is the recourse. `minBalance` is a soft guard: the solver cannot withdraw below it. Set `minBalance = 5_000e6`, deposit `10_000e6`, and the demo settlement needs `2_310e6`.
- `pay` is called by the market inside `settleAuction`. If it reverts, the callback fails, the auction remains `Settled`, and Reactive eventually slashes.
- `paid[positionId]` is a second guard against double payment. The market's state is the first.
- The vault has no `approve`; it transfers directly.

### 5.6 Acceptance

- [ ] Only the market can call `pay`.
- [ ] `pay` transfers exactly `amount` and marks `paid`.
- [ ] A second `pay` for the same position reverts.
- [ ] The owner cannot withdraw below `minBalance`.
- [ ] `setMarket` is one-time.

---

## 6. `BidlineAuction`

### 6.1 Purpose

The Unichain auction. It opens on a Reactive callback, escrows bids, enforces the reserve and anti-sniping, closes permissionlessly, pays the solver and borrower at confirmation, and slashes a failed solver.

### 6.2 Inheritance

```solidity
contract BidlineAuction is AbstractCallback, ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;
    ...
}
```

### 6.3 Constructor

```solidity
constructor(
    address owner_,
    address callbackProxy_,
    address reactive_,
    address usdc_
)
    Ownable(owner_)
    AbstractCallback(IPayable(callbackProxy_), reactive_)
{
    // nonzero checks
    usdc = usdc_;
}
```

### 6.4 Configuration

```solidity
struct Config {
    address market;
    uint256 baseChainId;
    address solver;
    address treasury;
    uint256 feeBps;
    uint256 minBond;
    uint64 duration;
    uint64 settlementTimeout;
    bool configured;
}

Config public config;

function configure(
    address market_,
    uint256 baseChainId_,
    address solver_,
    address treasury_,
    uint256 feeBps_,
    uint256 minBond_,
    uint64 duration_,
    uint64 settlementTimeout_
) external onlyOwner;
```

- One-time. All addresses nonzero.
- `solver_.code.length == 0`; otherwise `InvalidRecipient`. The solver is paid directly at confirmation; a reverting solver contract would brick confirmation and lock the bond. The MVP accepts an EOA solver; production should use pull-based claims or smart-account support.
- `treasury_.code.length == 0`; otherwise `InvalidRecipient`. The slash remainder is transferred directly; the MVP accepts an EOA treasury.
- `feeBps_ <= 1_000` (10%).
- `duration_` between 30 and 3,600 seconds.
- `settlementTimeout_` between 30 and 3,600 seconds.
- `minBond_ > 0`.
- Emits `Configured`.

### 6.5 Storage

```solidity
address public immutable usdc;

mapping(uint256 => Auction) public auctions;
mapping(address => uint256) public solverBond;
mapping(address => uint256) public refundable;
mapping(address => uint256) public activeAuctionsBySolver;

uint256 public activeAuctions;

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
    uint64 settlementTimeout;
    uint8 extensions;
    AuctionState state;
}

enum AuctionState {
    None,
    Open,
    Settled,
    Confirmed,
    Failed,
    Slashed
}
```

### 6.6 Constants

```solidity
uint256 public constant BPS = 10_000;
uint256 public constant MIN_INCREMENT = 1e6;          // 1 USDC
uint256 public constant INCREMENT_BPS = 100;           // 1%
uint64 public constant ANTI_SNIPE_WINDOW = 30;
uint64 public constant ANTI_SNIPE_EXTENSION = 30;
uint8 public constant MAX_EXTENSIONS = 3;
uint8 public constant REASON_NO_BID = 0;
uint8 public constant REASON_BELOW_RESERVE = 1;
uint8 public constant REASON_SOLVER_TIMEOUT = 2;
```

### 6.7 `openAuction`

```solidity
function openAuction(
    address reactive_,
    uint256 auctionId,
    uint256 positionId,
    address borrower,
    uint256 debtAmount,
    uint256 penaltyAmount,
    uint256 collateralAmount,
    uint256 collateralValue,
    address collateralAsset,
    address debtAsset,
    address borrowerRecipient,
    uint64 duration
)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
    nonReentrant
;
```

Checks:

1. `config.configured`.
2. `auctionId == computeAuctionId(config.baseChainId, config.market, positionId)`.
3. `auctions[auctionId].state == None`.
4. `config.solver != 0 && solverBond[config.solver] >= config.minBond`.
5. `activeAuctionsBySolver[config.solver] == 0`; otherwise revert `SolverBusy`. The MVP serializes auctions for the single solver; the bond backs one live auction at a time. A second unhealthy position falls back to local liquidation. The registry removes this limit.
6. `borrower != 0`, `borrowerRecipient != 0`, `borrowerRecipient.code.length == 0` (otherwise `InvalidRecipient`). The borrower recipient is paid on Unichain; a reverting contract would brick confirmation and slashing.
7. `debtAmount > 0`, `penaltyAmount > 0`, `collateralAmount > 0`, `collateralValue > 0`.
8. `duration >= 30 && duration <= 3_600`; and `duration == config.duration` (otherwise `BadDuration`). The auction's configured duration is authoritative for the deployment; Reactive passes the same value, and `scripts/setup.ts` asserts equality.
9. `feeBps = config.feeBps`; `reserve = _reserve(debtAmount + penaltyAmount, feeBps)`.

Effects:

- Store the auction with `solver = config.solver`, `feeBps = config.feeBps`, `settlementTimeout = config.settlementTimeout`, `deadline = block.timestamp + duration`, `state = Open`.
- `activeAuctions++`; `activeAuctionsBySolver[solver]++`.
- Emit `AuctionOpened(...)`.

**Why the fee is frozen per auction:** the owner can change `config.feeBps` for future auctions, but a live auction must settle with the same fee used to compute its reserve. Otherwise `close` could underflow the surplus or pay a different fee than bidders saw.

**Why `duration` is passed by Reactive:** the callback makes the auction's deadline explicit and lets the coordinator and auction use one value. `openAuction` requires `duration == config.duration`; a mismatch is rejected. Both are deployer-controlled, and `scripts/setup.ts` asserts equality. Changing either after deployment requires updating both and redeploying the reactive; the MVP keeps them fixed. The auction's actual `deadline` from `AuctionOpened` is authoritative for CRON.

### 6.8 `bid`

```solidity
function bid(uint256 auctionId, uint256 amount, address recipient) external nonReentrant;
```

Checks:

1. `a.state == Open`.
2. `block.timestamp < a.deadline`.
3. `recipient != 0`.
4. `recipient.code.length == 0`; otherwise revert `InvalidRecipient`. The collateral is delivered to this address on Base. A reverting contract would fail `settleAuction` and force a slash; the MVP accepts EOAs only.
5. `amount >= minNextBid(auctionId)`.

Effects:

- Transfer `amount` USDC from `msg.sender`.
- If `a.highestBidder != 0`, `refundable[a.highestBidder] += a.highestBid`.
- Set `a.highestBid = amount`, `a.highestBidder = msg.sender`, `a.winnerRecipient = recipient`.
- Anti-sniping:
  ```solidity
  if (a.deadline - uint64(block.timestamp) <= ANTI_SNIPE_WINDOW && a.extensions < MAX_EXTENSIONS) {
      a.deadline += ANTI_SNIPE_EXTENSION;
      a.extensions += 1;
  }
  ```
- Emit `BidPlaced(auctionId, msg.sender, amount, recipient, a.deadline)`.

**Minimum next bid:**

```solidity
function minNextBid(uint256 auctionId) public view returns (uint256) {
    Auction storage a = auctions[auctionId];
    if (a.highestBid == 0) return a.reservePrice;
    uint256 increment = Math.max(MIN_INCREMENT, a.highestBid * INCREMENT_BPS / BPS);
    return a.highestBid + increment;
}
```

**Same bidder bidding again:** the previous amount becomes refundable. The bidder can withdraw it immediately; the new amount is locked. This is intentional and simple. A production version could net the amounts.

### 6.9 `withdrawRefund`

```solidity
function withdrawRefund() external nonReentrant;
```

- `amount = refundable[msg.sender]`; require > 0.
- Set to 0 before transfer.
- Transfer USDC.
- Emit `RefundWithdrawn(msg.sender, amount)`.

### 6.10 `close`

```solidity
function close(uint256 auctionId) external nonReentrant;
```

- `a.state == Open`.
- `block.timestamp >= a.deadline`.
- `_close(a)`.

`_close`:

```solidity
if (a.highestBidder != 0 && a.highestBid >= a.reservePrice) {
    a.state = AuctionState.Settled;
    a.settledAt = uint64(block.timestamp);
    a.solverFee = Math.mulDiv(a.highestBid, a.feeBps, BPS, Math.Rounding.Ceil);
    a.borrowerSurplus = a.highestBid - a.debtAmount - a.penaltyAmount - a.solverFee;
    emit AuctionSettled(
        a.auctionId,
        a.positionId,
        a.highestBidder,
        a.highestBid,
        a.winnerRecipient,
        a.solverFee,
        a.borrowerSurplus
    );
} else {
    if (a.highestBidder != 0) {
        refundable[a.highestBidder] += a.highestBid;
    }
    a.state = AuctionState.Failed;
    activeAuctions--;
    activeAuctionsBySolver[a.solver]--;
    emit AuctionFailed(a.auctionId, a.positionId, a.highestBidder == 0 ? REASON_NO_BID : REASON_BELOW_RESERVE);
}
```

**Why `close` is permissionless:** the auction must not depend on the solver, the borrower, or the Reactive CRON to end. Anyone can close after the deadline.

**Why the highest bid below reserve is refunded in `_close`:** it is the cleanest way to release the only locked bidder. Losing bidders already have refundable balances from being outbid.

### 6.11 `closeExpired`

```solidity
function closeExpired(address reactive_, uint256 auctionId)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
    nonReentrant
;
```

- If `state != Open` or `block.timestamp < deadline`, return.
- `_close(a)`.
- The callback returns silently if not expired; reverts are expensive and unnecessary.

### 6.12 `confirmSettlement`

```solidity
function confirmSettlement(
    address reactive_,
    uint256 auctionId,
    uint256 positionId
)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
    nonReentrant
;
```

Checks:

1. If `a.state == Confirmed`, return (idempotent retry).
2. If `a.state == Failed` or `a.state == Slashed`, return (terminal; no funds to pay).
3. `a.state == Settled`.
4. `a.positionId == positionId`; otherwise revert `BadAuctionId`.

Effects:

- `solverPayment = a.debtAmount + a.penaltyAmount + a.solverFee`.
- `surplus = a.borrowerSurplus`.
- `a.state = Confirmed`.
- `activeAuctions--`; `activeAuctionsBySolver[a.solver]--`.
- Transfer `solverPayment` USDC to `a.solver`.
- Transfer `surplus` USDC to `a.borrowerRecipient`.
- Emit `SettlementConfirmed(auctionId, positionId, solverPayment, surplus)`.

**Why the solver is paid at confirmation:** the Base market has emitted `PositionSettled`; the debt is cleared and the collateral is with the winner. The solver's Base inventory has already paid `debt + penalty`. Paying the solver now makes the two legs consistent.

**What if `surplus == 0`:** skip the transfer to save gas; still emit.

### 6.13 `slashSolver` / `forceSlash`

```solidity
function slashSolver(address reactive_, uint256 auctionId)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
    nonReentrant
;

function forceSlash(uint256 auctionId) external nonReentrant;
```

`slashSolver` is the callback wrapper: it returns silently if the auction is not `Settled` or the timeout has not elapsed. A callback that arrives early must not revert and burn gas; CRON will try again.

`forceSlash` is the permissionless backstop: it reverts if the auction is not `Settled` or the timeout has not elapsed, so a caller gets a clear error.

Both call `_slash(auctionId)` after those checks.

`_slash`:

- `a.state == Settled`.
- `block.timestamp >= a.settledAt + a.settlementTimeout`.
- `a.state = Slashed`.
- `activeAuctions--`; `activeAuctionsBySolver[a.solver]--`.
- `refundable[a.highestBidder] += a.highestBid` (principal).
- `bond = solverBond[a.solver]`.
- `compensation = Math.min(a.borrowerSurplus, bond)`.
- If `compensation > 0`: `solverBond[a.solver] -= compensation`; transfer USDC to `a.borrowerRecipient`.
- `remainder = bond - compensation`.
- If `remainder > 0`: `solverBond[a.solver] -= remainder`; transfer USDC to `config.treasury`.
- Emit `SolverSlashed(auctionId, positionId, a.solver, bond, a.highestBid, compensation)`.
- Emit `AuctionFailed(auctionId, positionId, REASON_SOLVER_TIMEOUT)`.

**Why the winner's principal comes from escrow:** the winner should never depend on the bond for their own money. The bond compensates the borrower and the protocol.

**Why `forceSlash` exists:** if Reactive CRON is late or the callback fails, anyone can enforce the timeout. The bond is not a privilege.

### 6.14 Bond management

```solidity
function registerSolver(uint256 amount) external nonReentrant;
function withdrawBond(uint256 amount) external nonReentrant;
```

`registerSolver`:

- `msg.sender == config.solver`.
- `amount > 0`.
- Transfer USDC; `solverBond[msg.sender] += amount`.
- Require `solverBond[msg.sender] >= config.minBond` after the deposit; otherwise revert `BondTooLow`. A first registration must post the full bond in one call; later calls are top-ups.
- Emit `SolverRegistered`.

`withdrawBond`:

- `msg.sender == config.solver`.
- `activeAuctionsBySolver[msg.sender] == 0`.
- `solverBond[msg.sender] - amount >= config.minBond`.
- Decrease; transfer; emit `BondWithdrawn`.

**Why active auctions block withdrawal:** a bond that can walk away mid-auction is not a bond.

### 6.15 Admin

```solidity
function setFeeBps(uint256 feeBps_) external onlyOwner;
function setDuration(uint64 duration_) external onlyOwner;
function setSettlementTimeout(uint64 timeout_) external onlyOwner;
function setMinBond(uint256 minBond_) external onlyOwner;
function setTreasury(address treasury_) external onlyOwner;
function setSolver(address solver_) external onlyOwner;
```

- `setFeeBps`: `<= 1_000`; applies to new auctions (fee is stored per auction at open).
- `setDuration`: 30–3,600; applies to new auctions (duration is passed per open and must equal `config.duration`). Changing it requires updating the reactive's `auctionDuration` and redeploying the reactive; the MVP keeps duration fixed after configure.
- `setSettlementTimeout`: 30–3,600; applies to new auctions (stored per auction).
- `setMinBond`: `> 0`; applies to new opens. Because `withdrawBond` compares against the current `minBond`, an owner increase can temporarily lock a solver's excess bond; this is an owner trust assumption, documented in [`10_RISK_AND_SECURITY.md`](10_RISK_AND_SECURITY.md).
- `setTreasury`: only when `activeAuctions == 0`; nonzero and `code.length == 0`; otherwise `InvalidRecipient`. The slash remainder is sent here. A reverting contract would brick `_slash`; the MVP accepts an EOA treasury. The `activeAuctions == 0` guard prevents redirecting the remainder of a live or settled-but-unconfirmed auction. Production should use a pull-based claim or a multisig-aware payout.
- `setSolver`: only when `activeAuctions == 0`; nonzero and `code.length == 0` (otherwise `InvalidRecipient`). The old solver keeps their bond and can withdraw it. The new solver must register.

### 6.16 Views

```solidity
function computeAuctionId(uint256 baseChainId_, address market_, uint256 positionId_) public pure returns (uint256);
function minNextBid(uint256 auctionId) public view returns (uint256);
function previewSplit(uint256 auctionId, uint256 bid) public view returns (uint256 fee, uint256 surplus);
function isExpired(uint256 auctionId) public view returns (bool);
function canSlash(uint256 auctionId) public view returns (bool);
```

`previewSplit` mirrors the close math and uses the auction's frozen `feeBps`. The frontend uses it for the bid preview.

### 6.17 Events

```solidity
event Configured(
    address indexed market,
    uint256 baseChainId,
    address indexed solver,
    address indexed treasury,
    uint256 feeBps,
    uint256 minBond,
    uint64 duration,
    uint64 settlementTimeout
);

event AuctionOpened(
    uint256 indexed auctionId,
    uint256 indexed positionId,
    address indexed borrower,
    uint256 reservePrice,
    uint256 debtAmount,
    uint256 penaltyAmount,
    uint256 collateralAmount,
    uint256 collateralValue,
    address collateralAsset,
    address debtAsset,
    address borrowerRecipient,
    uint64 deadline
);

event BidPlaced(
    uint256 indexed auctionId,
    address indexed bidder,
    uint256 amount,
    address recipient,
    uint256 newDeadline
);

event AuctionSettled(
    uint256 indexed auctionId,
    uint256 indexed positionId,
    address indexed winner,
    uint256 amount,
    address winnerRecipient,
    uint256 solverFee,
    uint256 borrowerSurplus
);

event AuctionFailed(
    uint256 indexed auctionId,
    uint256 indexed positionId,
    uint8 reason
);

event SettlementConfirmed(
    uint256 indexed auctionId,
    uint256 indexed positionId,
    uint256 solverPayment,
    uint256 borrowerSurplus
);

event SolverSlashed(
    uint256 indexed auctionId,
    uint256 indexed positionId,
    address indexed solver,
    uint256 bondSlashed,
    uint256 winnerRefund,
    uint256 borrowerCompensation
);

event RefundWithdrawn(address indexed bidder, uint256 amount);
event SolverRegistered(address indexed solver, uint256 bond);
event BondWithdrawn(address indexed solver, uint256 amount);
event FeeBpsUpdated(uint256 feeBps);
event DurationUpdated(uint64 duration);
event SettlementTimeoutUpdated(uint64 timeout);
event MinBondUpdated(uint256 minBond);
event TreasuryUpdated(address treasury);
event SolverUpdated(address solver);
```

### 6.18 Errors

```solidity
error NotConfigured();
error AlreadyConfigured();
error ZeroAddress();
error InvalidAmount();
error InvalidRecipient();
error InvalidState();
error BadAuctionId();
error AuctionExists();
error SolverNotBonded();
error SolverBusy();
error BadDuration();
error BadFee();
error BadTimeout();
error BidTooLow();
error AuctionExpired();
error AuctionNotExpired();
error NotSolver();
error ActiveAuctions();
error BondTooLow();
error NotExpired();
error NothingToWithdraw();
error MinBond();
```

### 6.19 Reserve and split formulas

```solidity
function _reserve(uint256 debtPlusPenalty, uint256 feeBps_) internal pure returns (uint256) {
    if (feeBps_ == 0) return debtPlusPenalty;
    return Math.mulDiv(debtPlusPenalty, BPS, BPS - feeBps_, Math.Rounding.Ceil);
}
```

```text
debtPlusPenalty = 2,200 + 110 = 2,310
feeBps = 50
reserve = ceil(2,310 × 10,000 / 9,950)
        = ceil(2,321.608040...)
        = 2,321.608041 USDC
```

```solidity
fee = Math.mulDiv(bid, feeBps, BPS, Math.Rounding.Ceil);
surplus = bid - debt - penalty - fee;
```

At `bid = 2,600`:

```text
fee = ceil(2,600 × 50 / 10,000) = 13
surplus = 2,600 - 2,200 - 110 - 13 = 277
```

At `bid = reserve`:

```text
fee = ceil(2,321.608041 × 50 / 10,000) = 11.608041
surplus = 2,321.608041 - 2,310 - 11.608041 = 0
```

### 6.20 Gas targets

| Function | Target gas | Callback gas limit |
|---|---:|---:|
| `openAuction` | < 220,000 | 400,000 |
| `bid` | < 140,000 | n/a |
| `close` | < 100,000 | n/a |
| `confirmSettlement` | < 120,000 | 350,000 |
| `slashSolver` | < 140,000 | 300,000 |
| `withdrawRefund` | < 60,000 | n/a |

### 6.21 Edge cases

| Case | Behavior |
|---|---|
| Open callback with a bad auctionId | Revert `BadAuctionId` |
| Open callback when solver is not bonded | Revert `SolverNotBonded` |
| Open callback while the solver has a live auction | Revert `SolverBusy`; coordinator retries, then leaves the position to the grace-period fallback |
| Open callback for an existing auction | Revert `AuctionExists` |
| Bid below minimum | Revert `BidTooLow` |
| Bid after deadline | Revert `AuctionExpired` |
| Bid in the last 30s | Extend by 30s, max 3 |
| Close before deadline | Revert `AuctionNotExpired` |
| Close with no bid | `Failed`, reason 0 |
| Close with bid below reserve | `Failed`, reason 1; bid refundable |
| Confirm before close | Revert `InvalidState` |
| Confirm twice | Second returns; no second payout |
| Confirm after slash/failure | Returns; no funds to pay |
| Confirm with a contract winner recipient | Revert `InvalidRecipient` (auction already rejects at bid) |
| Slash before timeout | Callback returns; `forceSlash` reverts `NotExpired` |
| Slash after confirm | Return; no second payout |
| Solver withdraws bond during an auction | Revert `ActiveAuctions` |
| Solver changes during an auction | Revert `ActiveAuctions` |
| Treasury set to zero | Revert `ZeroAddress` |
| Treasury set to a contract | Revert `InvalidRecipient` |
| Treasury changed during an active auction | Revert `ActiveAuctions` |
| Solver set to a contract | Revert `InvalidRecipient` |
| Borrower recipient is a contract | Revert `InvalidRecipient` at open/set |
| Winner recipient is a contract | Revert `InvalidRecipient` at bid |
| Fee above 10% | Revert `BadFee` |
| Duration outside 30–3,600 | Revert `BadDuration` |

### 6.22 Acceptance

- [ ] `openAuction` validates the deterministic auction ID and the configured duration.
- [ ] `bid` enforces reserve and increment.
- [ ] Anti-sniping extends at most three times.
- [ ] `close` succeeds with a bid at reserve and fails one wei below.
- [ ] `confirmSettlement` pays exactly `debt + penalty + fee` and `surplus`.
- [ ] `slashSolver` refunds the winner's principal and compensates the borrower.
- [ ] The bond cannot be withdrawn during an auction.
- [ ] `forceSlash` works without Reactive.
- [ ] Contract recipients are rejected for borrower, winner, solver, and treasury; EOA recipients succeed.
- [ ] Treasury and solver cannot change during an active auction.
- [ ] All token movements are `SafeERC20`.
- [ ] The contract's USDC balance reconciles after every test.

---

## 7. `BidlineReactive` interface summary

Detailed in [`03_REACTIVE.md`](03_REACTIVE.md).

```solidity
contract BidlineReactive is AbstractReactive, Ownable {
    struct Tracked { ... }

    mapping(uint256 => Tracked) public tracked;
    uint256[] public activeIds;

    function configure(
        address market_,
        address auction_,
        uint256 baseChainId_,
        uint256 uniChainId_,
        uint64 auctionDuration_,
        uint64 settlementTimeout_,
        uint64 openRetryDelay_
    ) external onlyOwner;

    function react(LogRecord calldata log_) external onlySystem;
    function coverDebt() external;
    function pause() external onlyOwner;
    function resume() external onlyOwner;
    function retry(uint256 auctionId) external onlyOwner;
    function withdraw(address payable to, uint256 amount) external onlyOwner;
}
```

Callback signatures:

```solidity
// Unichain
openAuction(address,uint256,uint256,address,uint256,uint256,uint256,uint256,address,address,address,uint64)
confirmSettlement(address,uint256,uint256)
closeExpired(address,uint256)
slashSolver(address,uint256)

// Base
settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)
fallbackLiquidate(address,uint256,uint256)
```

Every signature starts with `address` because the callback proxy replaces the 160-bit address field in the first ABI word with the reactive contract's address.

---

## 8. Access control matrix

| Function | Owner | Borrower | Anyone | Reactive callback | Market |
|---|---|---|---|---|---|
| `MockOracle.setPrice` | ✅ | | | | |
| `Market.openPosition` | | ✅ | ✅ | | |
| `Market.repay` | | ✅ | ✅ | | |
| `Market.addCollateral` | | ✅ | | | |
| `Market.withdrawCollateral` | | ✅ | | | |
| `Market.setBorrowerRecipient` | | ✅ | | | |
| `Market.checkHealth` | | | ✅ | | |
| `Market.settleAuction` | | | | ✅ | |
| `Market.fallbackLiquidate` | | | | ✅ | |
| `Market.liquidate` | | | ✅ | | |
| `Market.setRiskParams` | ✅ | | | | |
| `Market.withdrawReserve` | ✅ | | | | |
| `Vault.deposit` | | | ✅ | | |
| `Vault.withdraw` | ✅ | | | | |
| `Vault.pay` | | | | | ✅ |
| `Auction.openAuction` | | | | ✅ | |
| `Auction.bid` | | | ✅ | | |
| `Auction.withdrawRefund` | | | ✅ | | |
| `Auction.close` | | | ✅ | | |
| `Auction.closeExpired` | | | | ✅ | |
| `Auction.confirmSettlement` | | | | ✅ | |
| `Auction.slashSolver` | | | | ✅ | |
| `Auction.forceSlash` | | | ✅ | | |
| `Auction.registerSolver` | | | ✅ (solver) | | |
| `Auction.withdrawBond` | | | ✅ (solver) | | |
| `Auction.setSolver` | ✅ | | | | |
| `Reactive.react` | | | | System only | |
| `Reactive.configure` | ✅ | | | | |
| `Reactive.pause/resume/retry` | ✅ | | | | |

---

## 9. Protocol invariants

These become Foundry invariant tests. They are also in [`10_RISK_AND_SECURITY.md`](10_RISK_AND_SECURITY.md).

### I1 — Fund conservation

For every auction:

```text
USDC balance of auction
  = sum(refundable)
  + (state == Open or Settled ? highestBid : 0)
  + (state == Open or Settled ? solverBond[solver] : 0)
```

More precisely, separate escrow and bond accounting:

```text
escrow = (state == Open || state == Settled) ? highestBid : 0
bond = solverBond[solver]
usdc.balanceOf(auction) >= sum(refundable) + escrow + bond
```

After confirmation or slashing, the inequality becomes equality minus any dust.

### I2 — No double settlement

A position can transition from `Pending` to `Settled` or `Liquidated` exactly once. A second callback must not move funds.

### I3 — Collateral conservation

For every position:

```text
collateral.balanceOf(market) + collateral delivered to winner/liquidator
  = total collateral deposited
```

No collateral is minted or burned by the market.

### I4 — Reserve safety

No auction settles below `debt + penalty + solverFee`.

### I5 — Authorization

Only the callback proxy can call callback functions; only the authorized reactive contract can originate them.

### I6 — Solver solvency

A settlement cannot occur unless the vault pays exactly `debt + penalty` and marks the position paid.

### I7 — Bond safety

A solver cannot withdraw a bond that is locking an unsettled auction.

### I8 — Oracle safety

A stale or zero price cannot start an auction. Settlement uses frozen terms and does not depend on the current price.

### I9 — Surplus conservation

`bid = debt + penalty + solverFee + borrowerSurplus` for every settled auction.

### I10 — One active auction per position

`auctions[auctionId].state == None` before open; the deterministic ID prevents duplicates.

---

## 10. Deployment dependencies

```text
Base:
  MockWETH
  MockUSDC
  MockOracle
  SolverVault(USDC, solverOwner)
  MockLendingMarket(WETH, USDC, Oracle, Vault, BaseProxy, Reactive, grace, LTV, threshold, penalty)
  Vault.setMarket(Market)

Unichain:
  MockUSDC
  BidlineAuction(UniProxy, Reactive, UniUSDC)
  Auction.configure(Market, 84532, Solver, Treasury, fee, minBond, duration, timeout)
  Auction.registerSolver(bond)

Lasna:
  BidlineReactive(owner)
  Reactive.configure(Market, Auction, 84532, 1301, duration, timeout, retryDelays)
```

The reactive contract is deployed first because both callback contracts need its address in their constructors. The auction and market are configured after deployment. See [`06_DEPLOYMENT.md`](06_DEPLOYMENT.md).

---

## 11. Adapter path (roadmap, not MVP)

### 11.1 Morpho

```solidity
contract MorphoWatcher {
    function poke(bytes32 marketId, address borrower) external {
        // read Morpho.position(marketId, borrower)
        // read market oracle price
        // compute health
        // if unhealthy, emit PositionUnhealthy with the adapter as `market`
    }
}

contract MorphoSettlementAdapter is AbstractCallback {
    function settleAuction(address reactive_, uint256 positionId, ...) external {
        // call Morpho.liquidate(...)
        // implement onMorphoLiquidate to receive collateral
        // transfer collateral to winnerRecipient
        // emit PositionSettled
    }
}
```

- The adapter is the `market` in the auction's config.
- The auction ID is `keccak(baseChainId, adapter, positionId)`.
- The reactive is configured with the adapter address, not a mock market.
- The pre-liquidation grace period still requires a Bidline vault or a protocol hook.

### 11.2 Aave v3

```solidity
contract AaveWatcher {
    function poke(address user) external {
        // read getUserAccountData(user)
        // emit PositionUnhealthy when health < 1
    }
}

contract AaveSettlementAdapter {
    function settleAuction(...) external {
        // call liquidationCall(collateral, debt, user, debtToCover, false)
        // transfer received collateral to winnerRecipient
    }
}
```

### 11.3 Bidline Vault

A vault that owns the position and enforces the grace period. Users deposit into the vault; the vault is the borrower. This is the most realistic near-term adoption path because it does not require a protocol governance change.

### 11.4 Post-liquidation auction

If a pre-liquidation hook is impossible, a bonded keeper liquidates first and auctions the seized collateral. The borrower receives the surplus above the keeper's cost. This is a fallback product, not the MVP.

---

## 12. Contract gate

Before merging any contract:

- [ ] All functions in this document are implemented or explicitly cut.
- [ ] All events match the exact signatures.
- [ ] All callback functions start with `address`.
- [ ] `nonReentrant` on every token-moving function.
- [ ] `SafeERC20` for every token transfer.
- [ ] No unbounded loops.
- [ ] No `delegatecall`, `selfdestruct`, or upgrade proxy.
- [ ] The access control matrix is enforced.
- [ ] The invariants in §9 are covered by tests.
- [ ] Gas is within the targets in §6.20.
- [ ] `forge fmt` and `forge build` pass.

Proceed to [`03_REACTIVE.md`](03_REACTIVE.md).
