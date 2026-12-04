# 03 — Reactive Coordinator

**Purpose:** specify the Lasna contract that turns events into authenticated cross-chain callbacks. This is the piece that makes Bidline a protocol rather than a keeper.

---

## 1. Role

`BidlineReactive` is a deterministic state machine:

- It subscribes to five events on Base and Unichain, plus a CRON tick.
- It routes each log by `chainId`, `contractAddress`, and `topic0`.
- It decodes only the non-indexed data.
- It stores a small cache of each auction's terms, deadline, and stage.
- It requests exactly one callback per economic event.
- It uses CRON only for liveness: retry an open, close an expired auction, slash a silent solver, or retry a confirmation.
- It never holds user funds. It holds REACT for fees and can always be drained only by the owner after debts are covered.

**What it is not:** a relayer, a keeper with a hot key, an oracle, or a source of truth. Every destination contract re-validates its own state.

---

## 2. Contract shape

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractReactive } from "@reactive/src/base/AbstractReactive.sol";
import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";

contract BidlineReactive is AbstractReactive, Ownable {
    // constants, storage, events, errors
    // configure, react, handlers, CRON, admin
}
```

`AbstractReactive` provides:

- `SYSTEM = 0x8888888888888888888888888888888888888888`.
- `REACTIVE_IGNORE`.
- `onlySystem`.
- `_coverDebt()` and `_pay()`.
- `receive()`.

---

## 3. Constants

```solidity
address public constant CRON = 0x0000000000000000000000000000000000fffFfF;
uint256 public constant CRON_TOPIC0 =
    0x04463f7c1651e6b9774d7f85c85bb94654e3c46ca79b0c16fb16d4183307b687;

uint256 public constant POSITION_UNHEALTHY_TOPIC =
    uint256(keccak256("PositionUnhealthy(uint256,address,uint256,uint256,uint256,uint256,address,address,address)"));

uint256 public constant POSITION_SETTLED_TOPIC =
    uint256(keccak256("PositionSettled(uint256,uint256,address,uint256,uint256,uint256,uint256)"));

uint256 public constant AUCTION_OPENED_TOPIC =
    uint256(keccak256("AuctionOpened(uint256,uint256,address,uint256,uint256,uint256,uint256,uint256,address,address,address,uint64)"));

uint256 public constant AUCTION_SETTLED_TOPIC =
    uint256(keccak256("AuctionSettled(uint256,uint256,address,uint256,address,uint256,uint256)"));

uint256 public constant AUCTION_FAILED_TOPIC =
    uint256(keccak256("AuctionFailed(uint256,uint256,uint8)"));

uint256 public constant MAX_ACTIVE = 8;
uint256 public constant MAX_CALLBACKS_PER_REACT = 3;

uint64 public constant OPEN_GAS = 400_000;
uint64 public constant SETTLE_GAS = 500_000;
uint64 public constant FALLBACK_GAS = 250_000;
uint64 public constant CONFIRM_GAS = 350_000;
uint64 public constant CLOSE_GAS = 250_000;
uint64 public constant SLASH_GAS = 300_000;

uint64 public constant CLOSE_BUFFER = 120;       // seconds after deadline before CRON closes
uint64 public constant CONFIRM_RETRY_DELAY = 30; // seconds between confirm retries
uint8 public constant MAX_OPEN_ATTEMPTS = 2;
uint8 public constant MAX_CONFIRM_ATTEMPTS = 3;
```

> **Important:** the event signature strings must match the contracts exactly. A unit test compares each constant against `keccak256` of the event's canonical signature. Do not hand-copy a hex topic.

---

## 4. Storage

```solidity
enum Stage {
    None,
    OpenRequested,
    Open,
    Settled,          // auction settled; Base settle requested
    ConfirmRequested, // Base settled; Unichain confirm requested
    Failed            // auction failed or slashed; Base fallback requested
}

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

address public market;
address public auction;
uint256 public immutable lasnaChainId;
uint256 public baseChainId;
uint256 public uniChainId;
uint64 public auctionDuration;
uint64 public settlementTimeout;
uint64 public openRetryDelay;
bool public configured;
bool public active;

mapping(uint256 => Tracked) public tracked; // auctionId => cache
uint256[] public activeIds;
mapping(uint256 => uint256) private _activeIndexPlusOne; // 1-based
```

**Why `tracked` is public:** the dashboard reads it from Lasna to show the coordinator's stage. It is a cache, not an authority. A judge can see the three-chain state machine in one view.

### 4.1 Constructor

```solidity
constructor(address owner_) Ownable(owner_) {
    lasnaChainId = block.chainid;
}
```

`lasnaChainId` is immutable. Use it for CRON checks and CRON subscriptions instead of reading `block.chainid` at react time. This makes the coordinator testable in a single EVM and is correct because the chain ID never changes.

### 4.2 Events

```solidity
event Configured(address indexed market, address indexed auction, uint256 baseChainId, uint256 uniChainId);
event Tracked(uint256 indexed auctionId, uint256 indexed positionId, uint8 stage);
event CallbackRequested(uint256 indexed auctionId, uint8 indexed kind, uint256 indexed destinationChainId);
event CapacityExceeded(uint256 indexed auctionId, uint256 indexed positionId);
event CronStarted();
event CronStopped();
event Paused(bool paused);
event RetryRequested(uint256 indexed auctionId, uint8 stage);
```

`CapacityExceeded` means the coordinator's bounded active set was full. It does not open an auction for that position; the market's frozen grace period and local liquidation remain the fallback. This is a deliberate liveness trade-off for the 900k `react()` gas cap, not a silent failure.

---

## 5. Configuration

```solidity
function configure(
    address market_,
    address auction_,
    uint256 baseChainId_,
    uint256 uniChainId_,
    uint64 auctionDuration_,
    uint64 settlementTimeout_,
    uint64 openRetryDelay_
) external onlyOwner;
```

Checks:

- `!configured`.
- All addresses nonzero.
- `baseChainId_ != uniChainId_`.
- `auctionDuration_` 30–3,600. Use the **same value** as `BidlineAuction.config.duration`; `openAuction` rejects a mismatch. `scripts/setup.ts` asserts equality.
- `settlementTimeout_` 30–3,600. Use the **same value** as `BidlineAuction.config.settlementTimeout`. If Reactive's timeout is shorter, CRON can request `slashSolver` before the auction is slashable; the callback returns, the item is removed from CRON, and only `forceSlash` remains. `scripts/setup.ts` asserts equality.
- `openRetryDelay_` 15–300.

Effects:

- Store config.
- `configured = true`.
- `active = true`.
- Subscribe to the five economic events:
  ```solidity
  SYSTEM.subscribe(baseChainId_, market_, POSITION_UNHEALTHY_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
  SYSTEM.subscribe(baseChainId_, market_, POSITION_SETTLED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
  SYSTEM.subscribe(uniChainId_, auction_, AUCTION_OPENED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
  SYSTEM.subscribe(uniChainId_, auction_, AUCTION_SETTLED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
  SYSTEM.subscribe(uniChainId_, auction_, AUCTION_FAILED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
  ```
- Do **not** subscribe CRON here. `_syncCron()` subscribes it when the first auction is tracked and unsubscribes it when the active list is empty. This avoids paying for a clock while idle.
- Emit `Configured`.

---

## 6. `react()`

```solidity
function react(LogRecord calldata log_) external onlySystem {
    if (!active || !configured) return;

    if (log_.chainId == lasnaChainId && log_.contractAddress == CRON) {
        if (log_.topic0 == CRON_TOPIC0) _onCron();
        return;
    }

    if (log_.chainId == baseChainId && log_.contractAddress == market) {
        if (log_.topic0 == POSITION_UNHEALTHY_TOPIC) _onUnhealthy(log_);
        else if (log_.topic0 == POSITION_SETTLED_TOPIC) _onPositionSettled(log_);
        return;
    }

    if (log_.chainId == uniChainId && log_.contractAddress == auction) {
        if (log_.topic0 == AUCTION_OPENED_TOPIC) _onAuctionOpened(log_);
        else if (log_.topic0 == AUCTION_SETTLED_TOPIC) _onAuctionSettled(log_);
        else if (log_.topic0 == AUCTION_FAILED_TOPIC) _onAuctionFailed(log_);
        return;
    }
}
```

Rules:

- Never revert on an unknown topic, chain, or contract. Return.
- Never loop over an unbounded array. `_onCron` is bounded by `MAX_ACTIVE`.
- Decode only `log_.data`; identifiers are in topics.
- Recompute the auction ID from `baseChainId`, `market`, and `positionId`; do not trust a topic alone.
- Use `block.timestamp` for timers. Lasna has ~1s blocks and instant finality.

---

## 7. Handlers

### 7.1 `_onUnhealthy`

Event layout:

```text
topics:
  [0] PositionUnhealthy signature
  [1] positionId
  [2] borrower
data:
  (uint256 debtAmount,
   uint256 penaltyAmount,
   uint256 collateralAmount,
   uint256 collateralValue,
   address collateralAsset,
   address debtAsset,
   address borrowerRecipient)
```

Logic:

```solidity
uint256 positionId = log_.topic1;
address borrower = address(uint160(log_.topic2));
(uint256 debt, uint256 penalty, uint256 collateralAmount, uint256 collateralValue,
 address collateralAsset, address debtAsset, address borrowerRecipient) =
    abi.decode(log_.data, (uint256, uint256, uint256, uint256, address, address, address));

uint256 auctionId = _computeAuctionId(positionId);
if (tracked[auctionId].stage != Stage.None) return; // idempotent

// Bounded work: never let a flood of unhealthy positions exceed the coordinator's capacity.
// The position stays Pending and local liquidation after the frozen grace period is the fallback.
if (activeIds.length >= MAX_ACTIVE) {
    emit CapacityExceeded(auctionId, positionId);
    return;
}

Tracked storage t = tracked[auctionId];
t.positionId = positionId;
t.borrower = borrower;
t.debtAmount = debt;
t.penaltyAmount = penalty;
t.collateralAmount = collateralAmount;
t.collateralValue = collateralValue;
t.collateralAsset = collateralAsset;
t.debtAsset = debtAsset;
t.borrowerRecipient = borrowerRecipient;
t.openRequestedAt = uint64(block.timestamp);
t.lastRequestAt = uint64(block.timestamp);
t.openAttempts = 1;
t.stage = Stage.OpenRequested;

_addActive(auctionId);
_requestOpen(auctionId, t);
_syncCron();
```

### 7.2 `_requestOpen`

Payload:

```solidity
bytes memory payload = abi.encodeWithSignature(
    "openAuction(address,uint256,uint256,address,uint256,uint256,uint256,uint256,address,address,address,uint64)",
    address(0),          // overwritten with the reactive address
    auctionId,
    t.positionId,
    t.borrower,
    t.debtAmount,
    t.penaltyAmount,
    t.collateralAmount,
    t.collateralValue,
    t.collateralAsset,
    t.debtAsset,
    t.borrowerRecipient,
    auctionDuration
);

SYSTEM.requestCallbackV_1_0(
    ISystemContract.CallbackConfiguration_V_1_0({
        chainId: uniChainId,
        recipient: auction,
        gasLimit: OPEN_GAS,
        payload: payload
    })
);
```

Emit `CallbackRequested(auctionId, KIND_OPEN, uniChainId)`.

### 7.3 `_onAuctionOpened`

Event layout:

```text
topics:
  [0] AuctionOpened
  [1] auctionId
  [2] positionId
  [3] borrower
data:
  (uint256 reservePrice,
   uint256 debtAmount,
   uint256 penaltyAmount,
   uint256 collateralAmount,
   uint256 collateralValue,
   address collateralAsset,
   address debtAsset,
   address borrowerRecipient,
   uint64 deadline)
```

Logic:

- Look up `tracked[auctionId]`; return if the record is unknown or terminal.
- If stage is `OpenRequested`, set `stage = Open`.
- Store `deadline`, `reservePrice`, and any terms that differ from the cache.
- `_addActive(auctionId)` (idempotent); `_syncCron()` so a recovered open can be closed/slashed.
- Emit `Tracked(auctionId, positionId, stage)`.
- No callback.

**Why this subscription exists:** it confirms the open and gives the coordinator the real deadline. Without it, CRON would have to guess when to close. If the log is missed, the coordinator stays in `OpenRequested`; `AuctionSettled` and `AuctionFailed` are still accepted from that stage, and `close` is permissionless. The coordinator does not request a Base fallback on an unconfirmed open.

### 7.4 `_onAuctionSettled`

Event layout:

```text
topics:
  [0] AuctionSettled
  [1] auctionId
  [2] positionId
  [3] winner
data:
  (uint256 amount,
   address winnerRecipient,
   uint256 solverFee,
   uint256 borrowerSurplus)
```

Logic:

```solidity
Tracked storage t = tracked[auctionId];
if (t.stage != Stage.OpenRequested && t.stage != Stage.Open) return;
if (positionId != t.positionId) return;
t.winner = winner;
t.winnerRecipient = winnerRecipient;
t.winningBid = amount;
t.solverFee = solverFee;
t.borrowerSurplus = borrowerSurplus;
t.settledAt = uint64(block.timestamp);
t.lastRequestAt = uint64(block.timestamp);
t.stage = Stage.Settled;

_addActive(auctionId); // in case the open record was removed after a missed AuctionOpened
_requestSettle(auctionId, t, solverFee, borrowerSurplus);
_syncCron();
```

The stage guard accepts `OpenRequested` as well as `Open`. If the coordinator missed the `AuctionOpened` log, it can still settle; the auction is authoritative and validates its own state.

Payload:

```solidity
abi.encodeWithSignature(
    "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
    address(0),
    t.positionId,
    auctionId,
    t.winner,
    t.winnerRecipient,
    t.winningBid,
    solverFee,
    borrowerSurplus
)
```

The handler also stores `solverFee` and `borrowerSurplus` in `Tracked`. If the Base settlement callback fails, the owner can rebuild the same payload:

```solidity
function _requestSettleFromCache(uint256 auctionId, Tracked storage t) internal {
    _requestSettle(auctionId, t, t.solverFee, t.borrowerSurplus);
}
```

`_requestSettle` is the single function that builds and sends the callback; both the event path and the retry path use it, so the payload cannot drift.

### 7.5 `_onAuctionFailed`

Event layout:

```text
topics:
  [0] AuctionFailed
  [1] auctionId
  [2] positionId
data:
  (uint8 reason)
```

Logic:

- If no tracked record, return.
- If `positionId != t.positionId`, return.
- If `stage` is `ConfirmRequested`, `Failed`, or `None`, return. A late failure event must not undo a successful confirmation.
- If `stage == Settled`, only `reason == 2` is valid; return on `0` or `1`.
- Set `stage = Failed`.
- Request `fallbackLiquidate(address(0), positionId, auctionId)` to Base.
- `_removeActive(auctionId)` and `_syncCron()`; keep the record for the dashboard.
- If the failure is `reason == 2` (solver timeout), the auction has already refunded the winner and compensated the borrower; the Base fallback is the last step.

### 7.6 `_onPositionSettled`

Event layout:

```text
topics:
  [0] PositionSettled
  [1] positionId
  [2] auctionId
  [3] winner
data:
  (uint256 bidAmount,
   uint256 repaidAmount,
   uint256 solverFee,
   uint256 borrowerSurplus)
```

`repaidAmount` is the vault repayment (`debt + penalty`), not the solver's confirmation payout; `confirmSettlement` adds the fee. The coordinator does not use it, but the dashboard does.

Logic:

- Look up `tracked[auctionId]` (the event carries the auction ID, so no recomputation needed).
- If the record is unknown, terminal `Failed`, or the `positionId` does not match, return.
- If stage is `ConfirmRequested`, return: a duplicate `PositionSettled` must not reset the retry counter.
- If stage is `Open`, `OpenRequested`, or `Settled`, set `stage = ConfirmRequested`, `confirmAttempts = 1`, `lastRequestAt = now`. The stage is a cache; the destination's `confirmSettlement` validates the auction state, so accepting an `Open` cache makes the coordinator resilient to a missed `AuctionSettled` log. Any other stage returns.
- `_addActive(auctionId)` (idempotent); `_syncCron()`.
- Request `confirmSettlement(address(0), auctionId, positionId)` to Unichain.
- Do not remove from `activeIds` yet; CRON retries the confirmation up to `MAX_CONFIRM_ATTEMPTS`.

Payload:

```solidity
abi.encodeWithSignature(
    "confirmSettlement(address,uint256,uint256)",
    address(0),
    auctionId,
    t.positionId
)
```

**Why the coordinator does not subscribe to `SettlementConfirmed`:** the confirmation is a payout, not a state transition the coordinator needs to route. The auction is authoritative; the dashboard reads its state. The coordinator retries a bounded number of times and then stops. If a retry is still needed after that, the owner can call `retry(auctionId)`.

---

## 8. Callback authentication

Every destination function follows this shape:

```solidity
function callbackName(
    address reactive_,   // 160-bit address field overwritten by the proxy
    ...
)
    external
    onlyServiceProvider
    onlyCallbackSender(reactive_)
{
    // ...
}
```

The callback proxy replaces the 160-bit address field in the first ABI word with the reactive contract's address. Therefore:

1. The first ABI argument **must** be `address`.
2. The payload encodes `address(0)` in that slot.
3. The proxy replaces it with the real reactive address; the high 96 bits of the word stay zero.
4. The destination checks `msg.sender == callbackProxy` (`onlyServiceProvider`).
5. The destination checks `reactive_ == _CALLBACK_SENDER` (`onlyCallbackSender`).

**Regression tests:**

- Direct call with `msg.sender = reactive` but not the proxy → `NotAuthorized`.
- Call through the proxy with a payload whose first arg is an attacker → `CallbackNotAuthorized`.
- Call through the proxy with the correct reactive address → success.
- Replay the same callback → state guard returns/reverts without moving funds.

---

## 9. CRON logic

CRON runs every ~10 seconds on Lasna. It is the liveness backstop, not the fast path.

```solidity
function _onCron() internal {
    uint256 callbacks;
    uint256 n = activeIds.length;
    for (uint256 i = n; i > 0 && callbacks < MAX_CALLBACKS_PER_REACT; --i) {
        uint256 auctionId = activeIds[i - 1];
        Tracked storage t = tracked[auctionId];

        if (t.stage == Stage.OpenRequested) {
            if (block.timestamp >= t.openRequestedAt + openRetryDelay) {
                if (t.openAttempts < MAX_OPEN_ATTEMPTS) {
                    t.openAttempts++;
                    t.lastRequestAt = uint64(block.timestamp);
                    _requestOpen(auctionId, t);
                    callbacks++;
                } else {
                    // Do not request fallback just because the open confirmation is missing.
                    // The open may have succeeded and the AuctionOpened log may have been missed.
                    // Keep the record, stop paying CRON, and let the market's grace period be the fallback.
                    _removeActive(auctionId);
                }
            }
        } else if (t.stage == Stage.Open) {
            if (block.timestamp >= t.deadline + CLOSE_BUFFER) {
                t.lastRequestAt = uint64(block.timestamp);
                _requestCloseExpired(auctionId);
                callbacks++;
                _removeActive(auctionId); // permissionless close is the backup
            }
        } else if (t.stage == Stage.Settled) {
            if (block.timestamp >= t.settledAt + settlementTimeout) {
                t.lastRequestAt = uint64(block.timestamp);
                _requestSlash(auctionId);
                callbacks++;
                _removeActive(auctionId); // forceSlash is the backup
            }
        } else if (t.stage == Stage.ConfirmRequested) {
            if (t.confirmAttempts < MAX_CONFIRM_ATTEMPTS &&
                block.timestamp >= t.lastRequestAt + CONFIRM_RETRY_DELAY) {
                t.confirmAttempts++;
                t.lastRequestAt = uint64(block.timestamp);
                _requestConfirm(auctionId, t);
                callbacks++;
            } else if (t.confirmAttempts >= MAX_CONFIRM_ATTEMPTS) {
                _removeActive(auctionId);
            }
        } else {
            _removeActive(auctionId);
        }
    }
    _syncCron();
}
```

**Design notes:**

- `MAX_ACTIVE = 8` and `MAX_CALLBACKS_PER_REACT = 3` keep `react()` well under the 900k gas cap.
- The loop runs backwards so `_removeActive` can swap-and-pop safely.
- A failed open gets two attempts. If it still has no `AuctionOpened`, the coordinator stops paying CRON and leaves the position `Pending`; the market's frozen grace period is the fallback. It **does not** request `fallbackLiquidate` on an unconfirmed open: the open may have succeeded and the `AuctionOpened` log may have been missed. A later `AuctionSettled` or `AuctionFailed` is still accepted from `OpenRequested`, and `close` is permissionless.
- A closed auction removes itself from CRON; `close` is permissionless, so the auction cannot be stuck.
- A settled auction that times out gets one slash request; `forceSlash` is permissionless.
- A confirmation gets three attempts; after that, the owner can retry manually.
- `_syncCron` subscribes on the first active item and unsubscribes when the list is empty.
- If the active set is full, `_onUnhealthy` emits `CapacityExceeded` and does not request an open. The position remains `Pending` and local liquidation after the frozen grace period is the fallback.

### 9.1 Active set

```solidity
function _addActive(uint256 auctionId) internal returns (bool) {
    if (_activeIndexPlusOne[auctionId] != 0) return true; // idempotent
    if (activeIds.length >= MAX_ACTIVE) return false;     // bounded work; caller still routes the event
    activeIds.push(auctionId);
    _activeIndexPlusOne[auctionId] = activeIds.length;     // 1-based
    return true;
}

function _removeActive(uint256 auctionId) internal {
    uint256 indexPlusOne = _activeIndexPlusOne[auctionId];
    if (indexPlusOne == 0) return;
    uint256 index = indexPlusOne - 1;
    uint256 last = activeIds.length - 1;
    if (index != last) {
        uint256 moved = activeIds[last];
        activeIds[index] = moved;
        _activeIndexPlusOne[moved] = index + 1;
    }
    activeIds.pop();
    delete _activeIndexPlusOne[auctionId];
}
```

`_addActive` is called from `_onUnhealthy`, `_onAuctionOpened`, `_onAuctionSettled`, and `_onPositionSettled`. It is idempotent so a late event can re-add an auction that was removed after an unconfirmed open. It returns `false` when the active set is full; the caller still routes the event, but CRON may not track it. `_onUnhealthy` checks capacity before creating the record; the late handlers accept the bounded-set trade-off. `_removeActive` is swap-and-pop; the CRON loop iterates backwards so removal is safe.

### 9.2 `_syncCron`

```solidity
bool private _cronActive;

function _syncCron() internal {
    if (activeIds.length > 0 && !_cronActive) {
        _cronActive = true;
        SYSTEM.subscribe(lasnaChainId, CRON, CRON_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        emit CronStarted();
    } else if (activeIds.length == 0 && _cronActive) {
        _cronActive = false;
        SYSTEM.unsubscribe(lasnaChainId, CRON, CRON_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        emit CronStopped();
    }
}
```

CRON is lazy: `configure` never subscribes it. `_syncCron()` subscribes on the first tracked auction (or when the active set becomes non-empty during an event) and unsubscribes when the active set empties. This is the only supported pattern in the implementation; there is no configure-time CRON subscription to reconcile.

### 9.3 CRON cost control

- Each CRON tick that matches triggers `react()` and is billed. Keep the subscription only while work is pending.
- The demo has one auction at a time; CRON is active for roughly 2–3 minutes per run.
- If CRON is left on after the demo, it costs REACT continuously. `pause()` unsubscribes everything.
- Monitor the reactive balance before every run.

---

## 10. Retry and pause

### 10.1 `retry`

```solidity
function retry(uint256 auctionId) external onlyOwner {
    Tracked storage t = tracked[auctionId];
    if (t.stage == Stage.OpenRequested) {
        t.openAttempts = 1;
        t.lastRequestAt = uint64(block.timestamp);
        _addActive(auctionId);
        _syncCron();
        _requestOpen(auctionId, t);
    } else if (t.stage == Stage.Open) {
        t.lastRequestAt = uint64(block.timestamp);
        _addActive(auctionId);
        _syncCron();
        _requestCloseExpired(auctionId);
    } else if (t.stage == Stage.Settled) {
        t.lastRequestAt = uint64(block.timestamp);
        _addActive(auctionId);
        _syncCron();
        _requestSettleFromCache(auctionId, t);
    } else if (t.stage == Stage.ConfirmRequested) {
        t.confirmAttempts = 1;
        t.lastRequestAt = uint64(block.timestamp);
        _addActive(auctionId);
        _syncCron();
        _requestConfirm(auctionId, t);
    } else if (t.stage == Stage.Failed) {
        _requestFallback(auctionId, t);
    } else {
        revert NothingToRetry();
    }
    emit RetryRequested(auctionId, uint8(t.stage));
}
```

`retry` is a **liveness tool**, not a fund tool. It can only request the same authenticated callback. The destination still validates everything. It also re-adds the auction to the active set and resets the relevant attempt counter, so a manual retry restarts CRON's bounded care.

### 10.2 `pause` / `resume`

```solidity
function pause() external onlyOwner {
    if (!active) revert AlreadyPaused();
    active = false;
    _unsubscribeAll();
    emit Paused(true);
}

function resume() external onlyOwner {
    if (active) revert NotPaused();
    active = true;
    _subscribeAll();
    emit Paused(false);
}
```

`_unsubscribeAll` removes the five event subscriptions and CRON. `_subscribeAll` recreates them. Test that pause actually stops billing; a flag alone does not.

### 10.3 `coverDebt` and `withdraw`

```solidity
function coverDebt() external {
    _coverDebt();
}

function withdraw(address payable to, uint256 amount) external onlyOwner {
    if (to == address(0)) revert ZeroAddress();
    if (SYSTEM.debt(address(this)) != 0) revert DebtOutstanding();
    _pay(to, amount);
}
```

- `coverDebt` pays `SYSTEM.debt(address(this))` from the contract's REACT balance.
- `withdraw` is for excess fees only and reverts with `DebtOutstanding` while the system reports debt. Do not drain the buffer before a demo.
- The contract's `receive()` accepts REACT from the system or the owner.

---

## 11. Funding model

### 11.1 Reactive contract

On Lasna, the native token is REACT. Fund the contract through the system contract:

```solidity
interface IDepositTo {
    function depositTo(address contract_) external payable;
}

IDepositTo(0x8888888888888888888888888888888888888888)
    .depositTo{value: 2 ether}(address(reactive));
```

- `depositTo` credits the contract's balance at the system contract.
- The contract can also receive REACT directly; `AbstractPayer.receive()` accepts it.
- Keep 1–2 REACT during the demo. Monitor `SYSTEM.debt(reactive)` and the contract balance.
- If debt is nonzero, reactions can stop. `coverDebt()` is permissionless; run it before every demo.

### 11.2 Callback contracts

On Base and Unichain, the callback proxy bills the **recipient** in the native token. Fund each recipient through its proxy:

```solidity
IDepositTo(BASE_CALLBACK_PROXY).depositTo{value: 0.1 ether}(address(market));
IDepositTo(UNI_CALLBACK_PROXY).depositTo{value: 0.1 ether}(address(auction));
```

- Keep at least 0.05 ETH on each.
- If a callback contract is in debt, callbacks fail. Top up before every run.
- The proxy's `debt(address)` view shows the outstanding amount.

### 11.3 Monitoring script

`scripts/setup.ts` checks and prints:

```text
Reactive balance:       X REACT
Reactive debt:          Y REACT
Base market balance:    X ETH
Base market debt:       Y ETH
Unichain auction bal:   X ETH
Unichain auction debt:  Y ETH
Solver vault:           X USDC
Solver bond:            X USDC
Bidder balances:        X USDC each
```

Abort the run if any buffer is below the threshold.

---

## 12. Gas budget

| Path | Estimated `react()` gas | Limit |
|---|---:|---:|
| `PositionUnhealthy` decode + one callback | 80,000–120,000 | 900,000 |
| `AuctionOpened` decode + storage | 40,000–60,000 | 900,000 |
| `AuctionSettled` decode + one callback | 70,000–100,000 | 900,000 |
| `AuctionFailed` decode + one callback | 50,000–80,000 | 900,000 |
| `PositionSettled` decode + one callback | 60,000–90,000 | 900,000 |
| CRON with 3 callbacks | 250,000–450,000 | 900,000 |

If a path exceeds 600k, reduce `MAX_CALLBACKS_PER_REACT` to 2. The 900k cap is a hard limit; leave headroom for the system's overhead.

---

## 13. Failure handling

| Failure | What the coordinator does | What the destination does | Backup |
|---|---|---|---|
| Open callback reverts | Retries once after `openRetryDelay`; then stops CRON and leaves the position `Pending` | Auction rejects bad ID/bond/state | Market grace expires; local liquidation |
| Auction never opens | Stage `OpenRequested`; CRON retries twice, then stops | Nothing | Grace expiry; `close` is permissionless if it did open |
| `AuctionOpened` log missed | Stage stays `OpenRequested`; late `AuctionSettled`/`AuctionFailed` still accepted | Destination validates state | Permissionless `close`; grace fallback |
| No bids | Receives `AuctionFailed(0)`; requests fallback | Auction refunds nothing | Permissionless close already happened |
| Bid below reserve | Receives `AuctionFailed(1)`; requests fallback | Auction makes highest bid refundable | Bidder withdraws |
| Base settlement reverts | Stage `Settled`; CRON slashes after timeout | Auction refunds winner; compensates borrower | `forceSlash` |
| Confirm reverts | Retries up to 3 times | Auction state remains `Settled`; funds safe | Owner `retry` |
| Reactive debt | Reactions stop | None | `coverDebt`; fund |
| Callback debt | Callbacks fail | None | Proxy `depositTo` |
| RPC outage | No new logs | None | Backup RPC; rerun later |
| Unknown log | Returns | None | None |

**Never revert on an unknown log.** A revert is billed and can block the queue. Return early.

---

## 14. Unit and integration tests

### 14.1 Unit tests

| # | Test | Expected |
|---:|---|---|
| R1 | `configure` sets addresses and subscribes five events | Five `subscribe` calls with exact args; CRON not yet subscribed |
| R2 | `configure` twice reverts | `AlreadyConfigured` |
| R3 | `react` from a non-system caller reverts | `NotAuthorized` |
| R4 | Unknown topic returns | No callback request |
| R5 | Wrong chain ID returns | No callback request |
| R6 | Wrong contract address returns | No callback request |
| R7 | `PositionUnhealthy` decodes and requests `openAuction` | Payload fields exact |
| R8 | Duplicate `PositionUnhealthy` is idempotent | One tracked record, one callback |
| R9 | `AuctionOpened` sets stage `Open` and deadline | Storage exact |
| R10 | `AuctionSettled` requests `settleAuction` | Payload exact |
| R11 | `AuctionFailed` requests `fallbackLiquidate` | Payload exact |
| R12 | `PositionSettled` requests `confirmSettlement` | Payload exact |
| R13 | CRON retries an open once | Two open callbacks |
| R14 | CRON stops after two unanswered opens | No fallback callback; stage stays `OpenRequested`; local liquidation after grace |
| R15 | CRON closes an expired auction | `closeExpired` requested |
| R16 | CRON slashes after settlement timeout | `slashSolver` requested |
| R17 | CRON stops when active list is empty | `unsubscribe` called |
| R18 | `pause` unsubscribes all | Five event unsubscribes plus CRON if active |
| R19 | `resume` resubscribes all | Five event subscribes plus CRON if active |
| R20 | `retry` routes by stage | Correct callback requested |
| R21 | Payload first argument is `address(0)` | ABI decode check |
| R22 | `coverDebt` pays the system debt | Balance/debt change |
| R23 | `withdraw` with outstanding debt reverts | `DebtOutstanding` |

### 14.2 Integration test

The full local loop in [`05_TESTING.md`](05_TESTING.md):

1. Deploy a `MockSystem` at `0x8888` with `vm.etch`.
2. Deploy a `MockCallbackProxy`.
3. Deploy the market, auction, and reactive.
4. Configure both.
5. Open a position; drop the oracle; `checkHealth`.
6. Execute the recorded `openAuction` callback as the proxy.
7. Bid; warp; close.
8. Execute the recorded `settleAuction` callback as the proxy.
9. Execute the recorded `confirmSettlement` callback as the proxy.
10. Assert the exact value split and balances.

### 14.3 Topic regression

For every event constant:

```solidity
assertEq(
    reactive.POSITION_UNHEALTHY_TOPIC(),
    uint256(keccak256("PositionUnhealthy(uint256,address,uint256,uint256,uint256,uint256,address,address,address)"))
);
```

Repeat for all five. This catches a typo that would silently stop the loop.

---

## 15. Reactscan verification

For every run, capture:

- The Base `PositionUnhealthy` transaction.
- The Lasna `react()` transaction with the `openAuction` callback request.
- The Lasna `react()` transaction for `AuctionSettled` and the `settleAuction` request.
- The Lasna `react()` transaction for `PositionSettled` and the `confirmSettlement` request.
- Any CRON transaction used for close/slash.

Reactscan shows the reactive contract's transactions, gas, and callback requests. Link the address page in `deployments.json` and in the README. If Reactscan is slow, use the Lasna explorer's transaction page; the event logs are enough.

---

## 16. Reactive constraints checklist

| Constraint | Handling |
|---|---|
| Only event logs, no origin state reads | The market emits all terms; the destination re-validates |
| Equality-only subscriptions | One subscription per event/contract |
| One criteria set per subscription | Five explicit subscriptions |
| 900k gas cap | Max 8 tracked, max 3 callbacks per react |
| 100k minimum callback gas | 250k–500k per callback |
| First 160 bits overwritten | First arg is `address(0)`; two auth modifiers |
| Debt blocks execution | Fund; `coverDebt`; monitor |
| CRON bills every tick | Lazy subscribe; unsubscribe when idle |
| Testnets cannot mix | Base 84532 + Unichain 1301 + Lasna 5318007 only |
| No unbounded loops | Fixed arrays and counters |

---

## 17. Reactive gate

Before deploying the coordinator:

- [ ] All five event constants match the contracts.
- [ ] CRON constant matches the network.
- [ ] `configure` subscribes exactly once.
- [ ] `react` returns on unknown input.
- [ ] Every callback payload starts with `address(0)`.
- [ ] Every destination uses both auth modifiers.
- [ ] The local integration test passes end to end.
- [ ] `coverDebt` and `pause` work.
- [ ] Gas estimates are below 600k per path.
- [ ] The coordinator is funded with REACT.

Proceed to [`04_FRONTEND.md`](04_FRONTEND.md).
