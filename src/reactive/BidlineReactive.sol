// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";

import { AbstractReactive } from "@reactive/base/AbstractReactive.sol";
import { ISystemContract } from "@reactive/interfaces/ISystemContract.sol";
import { IReactive } from "@reactive/interfaces/IReactive.sol";

/// @title BidlineReactive
/// @notice Deterministic coordinator. It sees economic events on Base and Unichain and requests
///         one authenticated callback per transition. CRON is a lazy liveness backstop.
contract BidlineReactive is AbstractReactive, Ownable {
    enum Stage {
        None,
        OpenRequested,
        Open,
        Settled,
        ConfirmRequested,
        Failed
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
    uint256 public constant AUCTION_FAILED_TOPIC = uint256(keccak256("AuctionFailed(uint256,uint256,uint8)"));

    uint256 public constant MAX_ACTIVE = 8;
    uint256 public constant MAX_CALLBACKS_PER_REACT = 3;
    uint8 public constant MAX_OPEN_ATTEMPTS = 2;
    uint8 public constant MAX_CONFIRM_ATTEMPTS = 3;
    uint64 public constant CONFIRM_RETRY_DELAY = 20;
    uint64 public constant CLOSE_BUFFER = 120;

    // The destination callback proxy withholds ~150k gas for its own accounting and payment
    // settlement before forwarding the payload, so each limit must cover the method *and* that
    // overhead. `openAuction` alone measures ~447k gas; the old 400k limit starved it.
    uint64 public constant OPEN_GAS = 800_000;
    uint64 public constant SETTLE_GAS = 800_000;
    uint64 public constant FALLBACK_GAS = 700_000;
    uint64 public constant CONFIRM_GAS = 600_000;
    uint64 public constant CLOSE_GAS = 500_000;
    uint64 public constant SLASH_GAS = 500_000;

    uint8 public constant KIND_OPEN = 1;
    uint8 public constant KIND_SETTLE = 2;
    uint8 public constant KIND_FALLBACK = 3;
    uint8 public constant KIND_CONFIRM = 4;
    uint8 public constant KIND_CLOSE = 5;
    uint8 public constant KIND_SLASH = 6;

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

    mapping(uint256 => Tracked) public tracked;
    uint256[] public activeIds;
    mapping(uint256 => uint256) private _activeIndexPlusOne;

    bool private _cronActive;

    event Configured(address indexed market, address indexed auction, uint256 baseChainId, uint256 uniChainId);
    event TrackedEvent(uint256 indexed auctionId, uint256 indexed positionId, uint8 stage);
    event CallbackRequested(uint256 indexed auctionId, uint8 indexed kind, uint256 indexed destinationChainId);
    event CapacityExceeded(uint256 indexed auctionId, uint256 indexed positionId);
    event CronStarted();
    event CronStopped();
    event Paused(bool paused);
    event RetryRequested(uint256 indexed auctionId, uint8 stage);

    error NotConfigured();
    error AlreadyConfigured();
    error ZeroAddress();
    error BadChain();
    error BadDuration();
    error BadTimeout();
    error BadRetryDelay();
    error NothingToRetry();
    error AlreadyPaused();
    error NotPaused();
    error DebtOutstanding();

    constructor(address owner_) Ownable(owner_) {
        lasnaChainId = block.chainid;
    }

    // ---------------------------------------------------------------------
    // Configuration
    // ---------------------------------------------------------------------

    function configure(
        address market_,
        address auction_,
        uint256 baseChainId_,
        uint256 uniChainId_,
        uint64 auctionDuration_,
        uint64 settlementTimeout_,
        uint64 openRetryDelay_
    ) external onlyOwner {
        if (configured) revert AlreadyConfigured();
        if (market_ == address(0) || auction_ == address(0)) revert ZeroAddress();
        if (baseChainId_ == 0 || uniChainId_ == 0 || baseChainId_ == uniChainId_) revert BadChain();
        if (auctionDuration_ < 30 || auctionDuration_ > 3_600) revert BadDuration();
        if (settlementTimeout_ < 30 || settlementTimeout_ > 3_600) revert BadTimeout();
        if (openRetryDelay_ < 15 || openRetryDelay_ > 300) revert BadRetryDelay();

        market = market_;
        auction = auction_;
        baseChainId = baseChainId_;
        uniChainId = uniChainId_;
        auctionDuration = auctionDuration_;
        settlementTimeout = settlementTimeout_;
        openRetryDelay = openRetryDelay_;
        configured = true;
        active = true;

        _subscribeAll();
        emit Configured(market_, auction_, baseChainId_, uniChainId_);
    }

    // ---------------------------------------------------------------------
    // Reactive entry point
    // ---------------------------------------------------------------------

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

    // ---------------------------------------------------------------------
    // Handlers
    // ---------------------------------------------------------------------

    function _onUnhealthy(LogRecord calldata log_) internal {
        uint256 positionId = log_.topic1;
        address borrower = address(uint160(log_.topic2));
        (
            uint256 debtAmount,
            uint256 penaltyAmount,
            uint256 collateralAmount,
            uint256 collateralValue,
            address collateralAsset,
            address debtAsset,
            address borrowerRecipient
        ) = abi.decode(log_.data, (uint256, uint256, uint256, uint256, address, address, address));

        uint256 auctionId = _computeAuctionId(positionId);
        if (tracked[auctionId].stage != Stage.None) return;

        if (activeIds.length >= MAX_ACTIVE) {
            emit CapacityExceeded(auctionId, positionId);
            return;
        }

        Tracked storage t = tracked[auctionId];
        t.positionId = positionId;
        t.borrower = borrower;
        t.debtAmount = debtAmount;
        t.penaltyAmount = penaltyAmount;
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
        _syncCron();
        _requestOpen(auctionId, t);
        emit TrackedEvent(auctionId, positionId, uint8(Stage.OpenRequested));
    }

    function _onAuctionOpened(LogRecord calldata log_) internal {
        uint256 auctionId = log_.topic1;
        uint256 positionId = log_.topic2;
        Tracked storage t = tracked[auctionId];
        if (t.stage != Stage.OpenRequested && t.stage != Stage.Open) return;
        if (positionId != t.positionId) return;

        uint256 reservePrice;
        uint256 debtAmount;
        uint256 penaltyAmount;
        uint256 collateralAmount;
        uint256 collateralValue;
        address collateralAsset;
        address debtAsset;
        address borrowerRecipient;
        uint64 deadline;
        (
            reservePrice,
            debtAmount,
            penaltyAmount,
            collateralAmount,
            collateralValue,
            collateralAsset,
            debtAsset,
            borrowerRecipient,
            deadline
        ) = abi.decode(log_.data, (uint256, uint256, uint256, uint256, uint256, address, address, address, uint64));

        t.stage = Stage.Open;
        t.reservePrice = reservePrice;
        t.debtAmount = debtAmount;
        t.penaltyAmount = penaltyAmount;
        t.collateralAmount = collateralAmount;
        t.collateralValue = collateralValue;
        t.collateralAsset = collateralAsset;
        t.debtAsset = debtAsset;
        t.borrowerRecipient = borrowerRecipient;
        t.deadline = deadline;

        _addActive(auctionId);
        _syncCron();
        emit TrackedEvent(auctionId, positionId, uint8(Stage.Open));
    }

    function _onAuctionSettled(LogRecord calldata log_) internal {
        uint256 auctionId = log_.topic1;
        uint256 positionId = log_.topic2;
        address winner = address(uint160(log_.topic3));
        Tracked storage t = tracked[auctionId];
        if (t.stage != Stage.OpenRequested && t.stage != Stage.Open) return;
        if (positionId != t.positionId) return;

        (uint256 amount, address winnerRecipient, uint256 solverFee, uint256 borrowerSurplus) =
            abi.decode(log_.data, (uint256, address, uint256, uint256));

        t.winner = winner;
        t.winnerRecipient = winnerRecipient;
        t.winningBid = amount;
        t.solverFee = solverFee;
        t.borrowerSurplus = borrowerSurplus;
        t.settledAt = uint64(block.timestamp);
        t.lastRequestAt = uint64(block.timestamp);
        t.stage = Stage.Settled;

        _addActive(auctionId);
        _requestSettle(auctionId, t);
        _syncCron();
        emit TrackedEvent(auctionId, positionId, uint8(Stage.Settled));
    }

    function _onAuctionFailed(LogRecord calldata log_) internal {
        uint256 auctionId = log_.topic1;
        uint256 positionId = log_.topic2;
        uint8 reason = abi.decode(log_.data, (uint8));
        Tracked storage t = tracked[auctionId];
        if (t.stage == Stage.None || t.stage == Stage.ConfirmRequested || t.stage == Stage.Failed) return;
        if (positionId != t.positionId) return;
        if (t.stage == Stage.Settled && reason != 2) return;

        t.stage = Stage.Failed;
        _requestFallback(auctionId, t);
        _removeActive(auctionId);
        _syncCron();
        emit TrackedEvent(auctionId, positionId, uint8(Stage.Failed));
    }

    function _onPositionSettled(LogRecord calldata log_) internal {
        uint256 positionId = log_.topic1;
        uint256 auctionId = log_.topic2;
        Tracked storage t = tracked[auctionId];
        if (t.stage == Stage.None || t.stage == Stage.Failed) return;
        if (positionId != t.positionId) return;
        if (t.stage == Stage.ConfirmRequested) return;
        if (t.stage != Stage.Open && t.stage != Stage.OpenRequested && t.stage != Stage.Settled) return;

        t.stage = Stage.ConfirmRequested;
        t.confirmAttempts = 1;
        t.lastRequestAt = uint64(block.timestamp);

        _addActive(auctionId);
        _syncCron();
        _requestConfirm(auctionId, t);
        emit TrackedEvent(auctionId, positionId, uint8(Stage.ConfirmRequested));
    }

    // ---------------------------------------------------------------------
    // Callback requests
    // ---------------------------------------------------------------------

    function _requestOpen(uint256 auctionId, Tracked storage t) internal {
        bytes memory payload = abi.encodeWithSignature(
            "openAuction(address,uint256,uint256,address,uint256,uint256,uint256,uint256,address,address,address,uint64)",
            address(0),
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
        _requestCallback(auctionId, KIND_OPEN, uniChainId, auction, OPEN_GAS, payload);
    }

    function _requestSettle(uint256 auctionId, Tracked storage t) internal {
        bytes memory payload = abi.encodeWithSignature(
            "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
            address(0),
            t.positionId,
            auctionId,
            t.winner,
            t.winnerRecipient,
            t.winningBid,
            t.solverFee,
            t.borrowerSurplus
        );
        _requestCallback(auctionId, KIND_SETTLE, baseChainId, market, SETTLE_GAS, payload);
    }

    function _requestFallback(uint256 auctionId, Tracked storage t) internal {
        bytes memory payload = abi.encodeWithSignature(
            "fallbackLiquidate(address,uint256,uint256)", address(0), t.positionId, auctionId
        );
        _requestCallback(auctionId, KIND_FALLBACK, baseChainId, market, FALLBACK_GAS, payload);
    }

    function _requestConfirm(uint256 auctionId, Tracked storage t) internal {
        bytes memory payload = abi.encodeWithSignature(
            "confirmSettlement(address,uint256,uint256)", address(0), auctionId, t.positionId
        );
        _requestCallback(auctionId, KIND_CONFIRM, uniChainId, auction, CONFIRM_GAS, payload);
    }

    function _requestCloseExpired(uint256 auctionId) internal {
        bytes memory payload =
            abi.encodeWithSignature("closeExpired(address,uint256)", address(0), auctionId);
        _requestCallback(auctionId, KIND_CLOSE, uniChainId, auction, CLOSE_GAS, payload);
    }

    function _requestSlash(uint256 auctionId) internal {
        bytes memory payload = abi.encodeWithSignature("slashSolver(address,uint256)", address(0), auctionId);
        _requestCallback(auctionId, KIND_SLASH, uniChainId, auction, SLASH_GAS, payload);
    }

    function _requestCallback(
        uint256 auctionId,
        uint8 kind,
        uint256 destinationChainId,
        address recipient,
        uint64 gasLimit,
        bytes memory payload
    ) internal {
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: destinationChainId,
                recipient: recipient,
                gasLimit: gasLimit,
                payload: payload
            })
        );
        emit CallbackRequested(auctionId, kind, destinationChainId);
    }

    // ---------------------------------------------------------------------
    // CRON
    // ---------------------------------------------------------------------

    function _onCron() internal {
        uint256 callbacks;
        uint256 n = activeIds.length;
        for (uint256 i = n; i > 0 && callbacks < MAX_CALLBACKS_PER_REACT; --i) {
            uint256 auctionId = activeIds[i - 1];
            Tracked storage t = tracked[auctionId];

            if (t.stage == Stage.OpenRequested) {
                if (block.timestamp >= uint256(t.openRequestedAt) + openRetryDelay) {
                    if (t.openAttempts < MAX_OPEN_ATTEMPTS) {
                        t.openAttempts += 1;
                        t.lastRequestAt = uint64(block.timestamp);
                        _requestOpen(auctionId, t);
                        callbacks += 1;
                    } else {
                        _removeActive(auctionId);
                    }
                }
            } else if (t.stage == Stage.Open) {
                if (block.timestamp >= uint256(t.deadline) + CLOSE_BUFFER) {
                    t.lastRequestAt = uint64(block.timestamp);
                    _requestCloseExpired(auctionId);
                    callbacks += 1;
                    _removeActive(auctionId);
                }
            } else if (t.stage == Stage.Settled) {
                if (block.timestamp >= uint256(t.settledAt) + settlementTimeout) {
                    t.lastRequestAt = uint64(block.timestamp);
                    _requestSlash(auctionId);
                    callbacks += 1;
                    _removeActive(auctionId);
                }
            } else if (t.stage == Stage.ConfirmRequested) {
                if (
                    t.confirmAttempts < MAX_CONFIRM_ATTEMPTS
                        && block.timestamp >= uint256(t.lastRequestAt) + CONFIRM_RETRY_DELAY
                ) {
                    t.confirmAttempts += 1;
                    t.lastRequestAt = uint64(block.timestamp);
                    _requestConfirm(auctionId, t);
                    callbacks += 1;
                } else if (t.confirmAttempts >= MAX_CONFIRM_ATTEMPTS) {
                    _removeActive(auctionId);
                }
            } else {
                _removeActive(auctionId);
            }
        }
        _syncCron();
    }

    // ---------------------------------------------------------------------
    // Retry and pause
    // ---------------------------------------------------------------------

    function getTracked(uint256 auctionId) external view returns (Tracked memory) {
        return tracked[auctionId];
    }

    function activeCount() external view returns (uint256) {
        return activeIds.length;
    }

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
            _requestSettle(auctionId, t);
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

    function pause() external onlyOwner {
        if (!configured) revert NotConfigured();
        if (!active) revert AlreadyPaused();
        active = false;
        _unsubscribeAll();
        emit Paused(true);
    }

    function resume() external onlyOwner {
        if (!configured) revert NotConfigured();
        if (active) revert NotPaused();
        active = true;
        _subscribeAll();
        emit Paused(false);
    }

    // ---------------------------------------------------------------------
    // Funding
    // ---------------------------------------------------------------------

    function coverDebt() external {
        _coverDebt();
    }

    function withdraw(address payable to, uint256 amount) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        if (SYSTEM.debt(address(this)) != 0) revert DebtOutstanding();
        _pay(to, amount);
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    function _computeAuctionId(uint256 positionId) internal view returns (uint256) {
        return uint256(keccak256(abi.encode(baseChainId, market, positionId)));
    }

    function _subscribeAll() internal {
        SYSTEM.subscribe(baseChainId, market, POSITION_UNHEALTHY_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.subscribe(baseChainId, market, POSITION_SETTLED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.subscribe(uniChainId, auction, AUCTION_OPENED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.subscribe(uniChainId, auction, AUCTION_SETTLED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.subscribe(uniChainId, auction, AUCTION_FAILED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);

        if (activeIds.length > 0 && !_cronActive) {
            _cronActive = true;
            SYSTEM.subscribe(lasnaChainId, CRON, CRON_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
            emit CronStarted();
        }
    }

    function _unsubscribeAll() internal {
        SYSTEM.unsubscribe(baseChainId, market, POSITION_UNHEALTHY_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.unsubscribe(baseChainId, market, POSITION_SETTLED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.unsubscribe(uniChainId, auction, AUCTION_OPENED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.unsubscribe(uniChainId, auction, AUCTION_SETTLED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        SYSTEM.unsubscribe(uniChainId, auction, AUCTION_FAILED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);

        if (_cronActive) {
            _cronActive = false;
            SYSTEM.unsubscribe(lasnaChainId, CRON, CRON_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
            emit CronStopped();
        }
    }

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

    function _addActive(uint256 auctionId) internal returns (bool) {
        if (_activeIndexPlusOne[auctionId] != 0) return true;
        if (activeIds.length >= MAX_ACTIVE) return false;
        activeIds.push(auctionId);
        _activeIndexPlusOne[auctionId] = activeIds.length;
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
}
