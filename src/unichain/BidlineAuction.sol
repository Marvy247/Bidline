// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";

import { AbstractCallback } from "@reactive/base/AbstractCallback.sol";
import { IPayable } from "@reactive/interfaces/IPayable.sol";
import { BidlineMath } from "../libraries/BidlineMath.sol";

/// @title BidlineAuction
/// @notice Cross-chain English auction. Bids are escrowed on Unichain in USDC; settlement is
///         confirmed only after the Base market reports that the debt was repaid and the
///         collateral was delivered. A silent solver is slashed from a pre-funded bond.
contract BidlineAuction is AbstractCallback, Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    enum AuctionState {
        None,
        Open,
        Settled,
        Confirmed,
        Failed,
        Slashed
    }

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
        uint256 feeBps;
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

    uint256 public constant BPS = 10_000;
    uint256 public constant MIN_INCREMENT = 1e6;
    uint256 public constant INCREMENT_BPS = 100;
    uint64 public constant ANTI_SNIPE_WINDOW = 30;
    uint64 public constant ANTI_SNIPE_EXTENSION = 30;
    uint8 public constant MAX_EXTENSIONS = 3;
    uint8 public constant REASON_NO_BID = 0;
    uint8 public constant REASON_BELOW_RESERVE = 1;
    uint8 public constant REASON_SOLVER_TIMEOUT = 2;

    address public immutable usdc;

    Config public config;
    mapping(uint256 => Auction) public auctions;
    mapping(address => uint256) public solverBond;
    mapping(address => uint256) public refundable;
    mapping(address => uint256) public activeAuctionsBySolver;

    uint256 public activeAuctions;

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
    event AuctionFailed(uint256 indexed auctionId, uint256 indexed positionId, uint8 reason);
    event SettlementConfirmed(
        uint256 indexed auctionId, uint256 indexed positionId, uint256 solverPayment, uint256 borrowerSurplus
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
    error BadSplit();

    constructor(address owner_, address callbackProxy_, address reactive_, address usdc_)
        Ownable(owner_)
        AbstractCallback(IPayable(payable(callbackProxy_)), reactive_)
    {
        if (callbackProxy_ == address(0) || reactive_ == address(0) || usdc_ == address(0)) revert ZeroAddress();
        usdc = usdc_;
    }

    // ---------------------------------------------------------------------
    // Configuration
    // ---------------------------------------------------------------------

    function configure(
        address market_,
        uint256 baseChainId_,
        address solver_,
        address treasury_,
        uint256 feeBps_,
        uint256 minBond_,
        uint64 duration_,
        uint64 settlementTimeout_
    ) external onlyOwner {
        if (config.configured) revert AlreadyConfigured();
        if (market_ == address(0) || solver_ == address(0) || treasury_ == address(0)) revert ZeroAddress();
        if (solver_.code.length != 0 || treasury_.code.length != 0) revert InvalidRecipient();
        if (baseChainId_ == 0) revert InvalidAmount();
        if (feeBps_ > 1_000) revert BadFee();
        if (minBond_ == 0) revert MinBond();
        if (duration_ < 30 || duration_ > 3_600) revert BadDuration();
        if (settlementTimeout_ < 30 || settlementTimeout_ > 3_600) revert BadTimeout();

        config = Config({
            market: market_,
            baseChainId: baseChainId_,
            solver: solver_,
            treasury: treasury_,
            feeBps: feeBps_,
            minBond: minBond_,
            duration: duration_,
            settlementTimeout: settlementTimeout_,
            configured: true
        });

        emit Configured(market_, baseChainId_, solver_, treasury_, feeBps_, minBond_, duration_, settlementTimeout_);
    }

    // ---------------------------------------------------------------------
    // Reactive callbacks
    // ---------------------------------------------------------------------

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
    ) external onlyServiceProvider onlyCallbackSender(reactive_) nonReentrant {
        if (!config.configured) revert NotConfigured();
        if (auctionId != computeAuctionId(config.baseChainId, config.market, positionId)) revert BadAuctionId();
        if (auctions[auctionId].state != AuctionState.None) revert AuctionExists();
        if (config.solver == address(0) || solverBond[config.solver] < config.minBond) revert SolverNotBonded();
        if (activeAuctionsBySolver[config.solver] != 0) revert SolverBusy();
        if (borrower == address(0) || borrowerRecipient == address(0)) revert ZeroAddress();
        if (borrowerRecipient.code.length != 0) revert InvalidRecipient();
        // `debtAsset` is the source-chain debt token and is recorded for provenance only;
        // it is a Base Sepolia address and can never equal the Unichain USDC address.
        if (debtAsset == address(0)) revert ZeroAddress();
        if (collateralAsset == address(0)) revert ZeroAddress();
        if (debtAmount == 0 || penaltyAmount == 0 || collateralAmount == 0 || collateralValue == 0) {
            revert InvalidAmount();
        }
        if (duration < 30 || duration > 3_600 || duration != config.duration) revert BadDuration();

        uint256 feeBps = config.feeBps;
        uint256 reservePrice = BidlineMath.reserve(debtAmount + penaltyAmount, feeBps);

        auctions[auctionId] = Auction({
            auctionId: auctionId,
            positionId: positionId,
            market: config.market,
            borrower: borrower,
            collateralAsset: collateralAsset,
            debtAsset: debtAsset,
            borrowerRecipient: borrowerRecipient,
            solver: config.solver,
            debtAmount: debtAmount,
            penaltyAmount: penaltyAmount,
            feeBps: feeBps,
            collateralAmount: collateralAmount,
            collateralValue: collateralValue,
            reservePrice: reservePrice,
            highestBid: 0,
            highestBidder: address(0),
            winnerRecipient: address(0),
            solverFee: 0,
            borrowerSurplus: 0,
            deadline: uint64(block.timestamp) + duration,
            settledAt: 0,
            settlementTimeout: config.settlementTimeout,
            extensions: 0,
            state: AuctionState.Open
        });

        activeAuctions += 1;
        activeAuctionsBySolver[config.solver] += 1;

        emit AuctionOpened(
            auctionId,
            positionId,
            borrower,
            reservePrice,
            debtAmount,
            penaltyAmount,
            collateralAmount,
            collateralValue,
            collateralAsset,
            debtAsset,
            borrowerRecipient,
            uint64(block.timestamp) + duration
        );
    }

    function closeExpired(address reactive_, uint256 auctionId)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
        nonReentrant
    {
        Auction storage a = auctions[auctionId];
        if (a.state != AuctionState.Open || block.timestamp < a.deadline) return;
        _close(a);
    }

    function confirmSettlement(address reactive_, uint256 auctionId, uint256 positionId)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
        nonReentrant
    {
        Auction storage a = auctions[auctionId];
        if (a.state == AuctionState.Confirmed) return;
        if (a.state == AuctionState.Failed || a.state == AuctionState.Slashed) return;
        if (a.state != AuctionState.Settled) revert InvalidState();
        if (a.positionId != positionId) revert BadAuctionId();

        uint256 solverPayment = a.debtAmount + a.penaltyAmount + a.solverFee;
        uint256 surplus = a.borrowerSurplus;
        a.state = AuctionState.Confirmed;
        _release(a);

        IERC20(usdc).safeTransfer(a.solver, solverPayment);
        if (surplus != 0) IERC20(usdc).safeTransfer(a.borrowerRecipient, surplus);

        emit SettlementConfirmed(auctionId, positionId, solverPayment, surplus);
    }

    function slashSolver(address reactive_, uint256 auctionId)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
        nonReentrant
    {
        Auction storage a = auctions[auctionId];
        if (a.state != AuctionState.Settled) return;
        if (block.timestamp < uint256(a.settledAt) + a.settlementTimeout) return;
        _slash(a);
    }

    // ---------------------------------------------------------------------
    // Bidding and closing
    // ---------------------------------------------------------------------

    function bid(uint256 auctionId, uint256 amount, address recipient) external nonReentrant {
        Auction storage a = auctions[auctionId];
        if (a.state != AuctionState.Open) revert InvalidState();
        if (block.timestamp >= a.deadline) revert AuctionExpired();
        if (recipient == address(0)) revert ZeroAddress();
        if (recipient.code.length != 0) revert InvalidRecipient();
        if (amount < minNextBid(auctionId)) revert BidTooLow();

        IERC20(usdc).safeTransferFrom(msg.sender, address(this), amount);

        if (a.highestBidder != address(0)) {
            refundable[a.highestBidder] += a.highestBid;
        }
        a.highestBid = amount;
        a.highestBidder = msg.sender;
        a.winnerRecipient = recipient;

        if (a.deadline - uint64(block.timestamp) <= ANTI_SNIPE_WINDOW && a.extensions < MAX_EXTENSIONS) {
            a.deadline += ANTI_SNIPE_EXTENSION;
            a.extensions += 1;
        }

        emit BidPlaced(auctionId, msg.sender, amount, recipient, a.deadline);
    }

    function withdrawRefund() external nonReentrant {
        uint256 amount = refundable[msg.sender];
        if (amount == 0) revert NothingToWithdraw();
        refundable[msg.sender] = 0;
        IERC20(usdc).safeTransfer(msg.sender, amount);
        emit RefundWithdrawn(msg.sender, amount);
    }

    function close(uint256 auctionId) external nonReentrant {
        Auction storage a = auctions[auctionId];
        if (a.state != AuctionState.Open) revert InvalidState();
        if (block.timestamp < a.deadline) revert AuctionNotExpired();
        _close(a);
    }

    function forceSlash(uint256 auctionId) external nonReentrant {
        Auction storage a = auctions[auctionId];
        if (a.state != AuctionState.Settled || block.timestamp < uint256(a.settledAt) + a.settlementTimeout) {
            revert NotExpired();
        }
        _slash(a);
    }

    // ---------------------------------------------------------------------
    // Bond
    // ---------------------------------------------------------------------

    function registerSolver(uint256 amount) external nonReentrant {
        if (!config.configured) revert NotConfigured();
        if (msg.sender != config.solver) revert NotSolver();
        if (amount == 0) revert InvalidAmount();
        IERC20(usdc).safeTransferFrom(msg.sender, address(this), amount);
        solverBond[msg.sender] += amount;
        if (solverBond[msg.sender] < config.minBond) revert BondTooLow();
        emit SolverRegistered(msg.sender, solverBond[msg.sender]);
    }

    function withdrawBond(uint256 amount) external nonReentrant {
        if (!config.configured) revert NotConfigured();
        if (msg.sender != config.solver) revert NotSolver();
        if (activeAuctionsBySolver[msg.sender] != 0) revert ActiveAuctions();
        if (amount == 0) revert InvalidAmount();
        if (solverBond[msg.sender] < amount || solverBond[msg.sender] - amount < config.minBond) revert MinBond();
        solverBond[msg.sender] -= amount;
        IERC20(usdc).safeTransfer(msg.sender, amount);
        emit BondWithdrawn(msg.sender, amount);
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    function computeAuctionId(uint256 baseChainId_, address market_, uint256 positionId_)
        public
        pure
        returns (uint256)
    {
        return uint256(keccak256(abi.encode(baseChainId_, market_, positionId_)));
    }

    function minNextBid(uint256 auctionId) public view returns (uint256) {
        Auction storage a = auctions[auctionId];
        if (a.state != AuctionState.Open && a.state != AuctionState.None) return 0;
        if (a.highestBid == 0) return a.reservePrice;
        uint256 increment = Math.max(MIN_INCREMENT, Math.mulDiv(a.highestBid, INCREMENT_BPS, BPS));
        return a.highestBid + increment;
    }

    function previewSplit(uint256 auctionId, uint256 bidAmount) public view returns (uint256 fee, uint256 surplus) {
        Auction storage a = auctions[auctionId];
        fee = BidlineMath.solverFee(bidAmount, a.feeBps);
        surplus = BidlineMath.surplus(bidAmount, a.debtAmount, a.penaltyAmount, fee);
    }

    function isExpired(uint256 auctionId) public view returns (bool) {
        Auction storage a = auctions[auctionId];
        return a.state == AuctionState.Open && block.timestamp >= a.deadline;
    }

    function canSlash(uint256 auctionId) public view returns (bool) {
        Auction storage a = auctions[auctionId];
        return a.state == AuctionState.Settled && block.timestamp >= uint256(a.settledAt) + a.settlementTimeout;
    }

    function getAuction(uint256 auctionId) external view returns (Auction memory) {
        return auctions[auctionId];
    }

    // ---------------------------------------------------------------------
    // Admin
    // ---------------------------------------------------------------------

    function setFeeBps(uint256 feeBps_) external onlyOwner {
        if (feeBps_ > 1_000) revert BadFee();
        config.feeBps = feeBps_;
        emit FeeBpsUpdated(feeBps_);
    }

    function setDuration(uint64 duration_) external onlyOwner {
        if (duration_ < 30 || duration_ > 3_600) revert BadDuration();
        config.duration = duration_;
        emit DurationUpdated(duration_);
    }

    function setSettlementTimeout(uint64 timeout_) external onlyOwner {
        if (timeout_ < 30 || timeout_ > 3_600) revert BadTimeout();
        config.settlementTimeout = timeout_;
        emit SettlementTimeoutUpdated(timeout_);
    }

    function setMinBond(uint256 minBond_) external onlyOwner {
        if (minBond_ == 0) revert MinBond();
        config.minBond = minBond_;
        emit MinBondUpdated(minBond_);
    }

    function setTreasury(address treasury_) external onlyOwner {
        if (activeAuctions != 0) revert ActiveAuctions();
        if (treasury_ == address(0)) revert ZeroAddress();
        if (treasury_.code.length != 0) revert InvalidRecipient();
        config.treasury = treasury_;
        emit TreasuryUpdated(treasury_);
    }

    function setSolver(address solver_) external onlyOwner {
        if (activeAuctions != 0) revert ActiveAuctions();
        if (solver_ == address(0)) revert ZeroAddress();
        if (solver_.code.length != 0) revert InvalidRecipient();
        config.solver = solver_;
        emit SolverUpdated(solver_);
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    function _close(Auction storage a) internal {
        if (a.highestBidder != address(0) && a.highestBid >= a.reservePrice) {
            uint256 feeAmount = BidlineMath.solverFee(a.highestBid, a.feeBps);
            uint256 surplus = a.highestBid - a.debtAmount - a.penaltyAmount - feeAmount;
            a.state = AuctionState.Settled;
            a.settledAt = uint64(block.timestamp);
            a.solverFee = feeAmount;
            a.borrowerSurplus = surplus;

            emit AuctionSettled(
                a.auctionId, a.positionId, a.highestBidder, a.highestBid, a.winnerRecipient, feeAmount, surplus
            );
        } else {
            if (a.highestBidder != address(0)) {
                refundable[a.highestBidder] += a.highestBid;
            }
            a.state = AuctionState.Failed;
            _release(a);
            emit AuctionFailed(
                a.auctionId,
                a.positionId,
                a.highestBidder == address(0) ? REASON_NO_BID : REASON_BELOW_RESERVE
            );
        }
    }

    function _slash(Auction storage a) internal {
        a.state = AuctionState.Slashed;
        _release(a);

        refundable[a.highestBidder] += a.highestBid;

        uint256 bond = solverBond[a.solver];
        uint256 compensation = Math.min(a.borrowerSurplus, bond);
        if (compensation != 0) {
            IERC20(usdc).safeTransfer(a.borrowerRecipient, compensation);
        }
        uint256 remainder = bond - compensation;
        if (remainder != 0) {
            IERC20(usdc).safeTransfer(config.treasury, remainder);
        }
        solverBond[a.solver] = 0;

        emit SolverSlashed(a.auctionId, a.positionId, a.solver, bond, a.highestBid, compensation);
        emit AuctionFailed(a.auctionId, a.positionId, REASON_SOLVER_TIMEOUT);
    }

    function _release(Auction storage a) internal {
        activeAuctions -= 1;
        activeAuctionsBySolver[a.solver] -= 1;
    }
}
