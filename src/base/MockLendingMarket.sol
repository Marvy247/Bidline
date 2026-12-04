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
import { IMockOracle } from "../interfaces/IMockOracle.sol";
import { ISolverVault } from "../interfaces/ISolverVault.sol";

/// @title MockLendingMarket
/// @notice Reference lending market for Bidline. It freezes liquidation terms, blocks local
///         liquidation during a grace window, settles an auction through a bonded solver, and
///         falls back to local liquidation after the window.
contract MockLendingMarket is AbstractCallback, Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    enum PositionState {
        None,
        Healthy,
        Pending,
        Settled,
        Fallback,
        Liquidated
    }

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
        uint256 pendingGracePeriod;
        PositionState state;
    }

    address public immutable collateral;
    address public immutable debt;
    address public immutable oracle;
    address public immutable vault;

    uint256 public maxLTVBps;
    uint256 public liquidationThresholdBps;
    uint256 public penaltyBps;
    uint256 public gracePeriod;

    uint256 public nextPositionId = 1;
    uint256 public reserve;
    mapping(uint256 => Position) public positions;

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
    event FallbackEnabled(uint256 indexed positionId, uint256 indexed auctionId);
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
    event BorrowerRecipientSet(uint256 indexed positionId, address indexed recipient);
    event LiquidityDeposited(address indexed from, uint256 amount);
    event ReserveWithdrawn(address indexed to, uint256 amount);
    event RiskParamsUpdated(uint256 maxLTVBps, uint256 liquidationThresholdBps, uint256 penaltyBps);
    event GracePeriodUpdated(uint256 gracePeriod);
    event TokenRescued(address indexed token, address indexed to, uint256 amount);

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
    error GracePeriodError();
    error CannotRescue();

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
    ) Ownable(owner_) AbstractCallback(IPayable(payable(callbackProxy_)), reactive_) {
        if (
            collateral_ == address(0) || debt_ == address(0) || oracle_ == address(0) || vault_ == address(0)
                || callbackProxy_ == address(0) || reactive_ == address(0)
        ) revert ZeroAddress();
        if (gracePeriod_ < 30 || gracePeriod_ > 3_600) revert GracePeriodError();
        if (maxLTVBps_ == 0 || maxLTVBps_ > liquidationThresholdBps_ || liquidationThresholdBps_ > 9_500) {
            revert RiskParams();
        }
        if (penaltyBps_ > 2_000) revert RiskParams();

        collateral = collateral_;
        debt = debt_;
        oracle = oracle_;
        vault = vault_;
        gracePeriod = gracePeriod_;
        maxLTVBps = maxLTVBps_;
        liquidationThresholdBps = liquidationThresholdBps_;
        penaltyBps = penaltyBps_;
    }

    // ---------------------------------------------------------------------
    // Borrower actions
    // ---------------------------------------------------------------------

    function openPosition(uint256 collateralAmount, uint256 debtAmount, address borrowerRecipient)
        external
        nonReentrant
        returns (uint256 positionId)
    {
        if (collateralAmount == 0 || debtAmount == 0) revert InvalidAmount();
        if (borrowerRecipient == address(0)) revert ZeroAddress();
        if (borrowerRecipient.code.length != 0) revert InvalidRecipient();

        uint256 price = _freshPrice();
        uint256 value = _collateralValue(collateralAmount, price);
        if (debtAmount > Math.mulDiv(value, maxLTVBps, BidlineMath.BPS)) revert AboveMaxLTV();
        if (IERC20(debt).balanceOf(address(this)) < debtAmount) revert InsufficientLiquidity();

        IERC20(collateral).safeTransferFrom(msg.sender, address(this), collateralAmount);
        IERC20(debt).safeTransfer(msg.sender, debtAmount);

        positionId = nextPositionId++;
        positions[positionId] = Position({
            borrower: msg.sender,
            borrowerRecipient: borrowerRecipient,
            collateralAmount: collateralAmount,
            debtAmount: debtAmount,
            auctionDebt: 0,
            auctionPenalty: 0,
            auctionCollateral: 0,
            auctionCollateralValue: 0,
            pendingSince: 0,
            pendingGracePeriod: 0,
            state: PositionState.Healthy
        });

        emit PositionOpened(positionId, msg.sender, collateralAmount, debtAmount, borrowerRecipient);
    }

    function repay(uint256 positionId, uint256 amount) external nonReentrant {
        Position storage p = positions[positionId];
        if (p.state != PositionState.Healthy) revert InvalidState();
        if (amount == 0 || amount > p.debtAmount) revert InvalidAmount();
        IERC20(debt).safeTransferFrom(msg.sender, address(this), amount);
        p.debtAmount -= amount;
        emit Repaid(positionId, msg.sender, amount);
    }

    function addCollateral(uint256 positionId, uint256 amount) external nonReentrant {
        Position storage p = positions[positionId];
        if (p.borrower != msg.sender) revert NotBorrower();
        if (p.state != PositionState.Healthy) revert InvalidState();
        if (amount == 0) revert InvalidAmount();
        IERC20(collateral).safeTransferFrom(msg.sender, address(this), amount);
        p.collateralAmount += amount;
        emit CollateralAdded(positionId, amount);
    }

    function withdrawCollateral(uint256 positionId, uint256 amount) external nonReentrant {
        Position storage p = positions[positionId];
        if (p.borrower != msg.sender) revert NotBorrower();
        if (p.state != PositionState.Healthy) revert InvalidState();
        if (amount == 0 || amount > p.collateralAmount) revert InvalidAmount();

        p.collateralAmount -= amount;
        if (p.debtAmount > 0 && healthFactor(positionId) < 1e18) revert AboveMaxLTV();
        IERC20(collateral).safeTransfer(msg.sender, amount);
        emit CollateralWithdrawn(positionId, amount);
    }

    function setBorrowerRecipient(uint256 positionId, address recipient) external {
        Position storage p = positions[positionId];
        if (p.borrower != msg.sender) revert NotBorrower();
        if (p.state != PositionState.Healthy) revert InvalidState();
        if (recipient == address(0)) revert ZeroAddress();
        if (recipient.code.length != 0) revert InvalidRecipient();
        p.borrowerRecipient = recipient;
        emit BorrowerRecipientSet(positionId, recipient);
    }

    // ---------------------------------------------------------------------
    // Health and auction lifecycle
    // ---------------------------------------------------------------------

    function checkHealth(uint256 positionId) external {
        Position storage p = positions[positionId];
        if (p.state != PositionState.Healthy) revert InvalidState();
        uint256 price = _freshPrice();
        if (_healthFactor(p, price) >= 1e18) revert HealthyPosition();

        p.auctionDebt = p.debtAmount;
        p.auctionPenalty = Math.mulDiv(p.debtAmount, penaltyBps, BidlineMath.BPS);
        p.auctionCollateral = p.collateralAmount;
        p.auctionCollateralValue = _collateralValue(p.collateralAmount, price);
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

    function settleAuction(
        address reactive_,
        uint256 positionId,
        uint256 auctionId_,
        address winner,
        address winnerRecipient,
        uint256 bidAmount,
        uint256 solverFee,
        uint256 borrowerSurplus
    ) external onlyServiceProvider onlyCallbackSender(reactive_) nonReentrant {
        Position storage p = positions[positionId];
        if (p.state != PositionState.Pending) return;
        if (auctionId_ != _auctionId(positionId)) revert BadAuctionId();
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
            positionId, auctionId_, winner, bidAmount, debtAmount + penaltyAmount, solverFee, borrowerSurplus
        );
    }

    function fallbackLiquidate(address reactive_, uint256 positionId, uint256 auctionId_)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
    {
        Position storage p = positions[positionId];
        if (p.state != PositionState.Pending) return;
        if (auctionId_ != _auctionId(positionId)) revert BadAuctionId();
        p.state = PositionState.Fallback;
        p.pendingSince = 0;
        p.pendingGracePeriod = 0;
        emit FallbackEnabled(positionId, auctionId_);
    }

    function liquidate(uint256 positionId) external nonReentrant {
        Position storage p = positions[positionId];
        bool graceExpired =
            p.state == PositionState.Pending && block.timestamp > p.pendingSince + p.pendingGracePeriod;
        if (!graceExpired && p.state != PositionState.Fallback) revert NotLiquidatable();
        if (p.auctionDebt == 0) revert InvalidState();

        uint256 cost = p.auctionDebt + p.auctionPenalty;
        IERC20(debt).safeTransferFrom(msg.sender, address(this), cost);

        p.debtAmount = 0;
        p.state = PositionState.Liquidated;
        p.pendingSince = 0;
        p.pendingGracePeriod = 0;
        reserve += p.auctionPenalty;

        uint256 seized = p.auctionCollateral;
        p.collateralAmount = 0;
        IERC20(collateral).safeTransfer(msg.sender, seized);

        emit Liquidated(positionId, msg.sender, p.auctionDebt, p.auctionPenalty, seized);
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    function healthFactor(uint256 positionId) public view returns (uint256) {
        Position storage p = positions[positionId];
        if (p.debtAmount == 0) return type(uint256).max;
        uint256 price = _freshPrice();
        return _healthFactor(p, price);
    }

    function collateralValue(uint256 positionId) public view returns (uint256) {
        return _collateralValue(positions[positionId].collateralAmount, _freshPrice());
    }

    function auctionId(uint256 positionId) public view returns (uint256) {
        return _auctionId(positionId);
    }

    function getPosition(uint256 positionId) external view returns (Position memory) {
        return positions[positionId];
    }

    // ---------------------------------------------------------------------
    // Admin
    // ---------------------------------------------------------------------

    function setRiskParams(uint256 maxLTVBps_, uint256 liquidationThresholdBps_, uint256 penaltyBps_)
        external
        onlyOwner
    {
        if (maxLTVBps_ == 0 || maxLTVBps_ > liquidationThresholdBps_ || liquidationThresholdBps_ > 9_500) {
            revert RiskParams();
        }
        if (penaltyBps_ > 2_000) revert RiskParams();
        maxLTVBps = maxLTVBps_;
        liquidationThresholdBps = liquidationThresholdBps_;
        penaltyBps = penaltyBps_;
        emit RiskParamsUpdated(maxLTVBps_, liquidationThresholdBps_, penaltyBps_);
    }

    function setGracePeriod(uint256 gracePeriod_) external onlyOwner {
        if (gracePeriod_ < 30 || gracePeriod_ > 3_600) revert GracePeriodError();
        gracePeriod = gracePeriod_;
        emit GracePeriodUpdated(gracePeriod_);
    }

    function depositLiquidity(uint256 amount) external nonReentrant {
        if (amount == 0) revert InvalidAmount();
        IERC20(debt).safeTransferFrom(msg.sender, address(this), amount);
        emit LiquidityDeposited(msg.sender, amount);
    }

    function withdrawReserve(address to, uint256 amount) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0 || amount > reserve) revert InvalidAmount();
        reserve -= amount;
        IERC20(debt).safeTransfer(to, amount);
        emit ReserveWithdrawn(to, amount);
    }

    function rescueToken(address token, address to, uint256 amount) external onlyOwner nonReentrant {
        if (token == collateral || token == debt) revert CannotRescue();
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0) revert InvalidAmount();
        IERC20(token).safeTransfer(to, amount);
        emit TokenRescued(token, to, amount);
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    function _freshPrice() internal view returns (uint256) {
        if (!IMockOracle(oracle).isFresh()) revert StalePrice();
        (uint256 price,) = IMockOracle(oracle).latestPrice();
        if (price == 0) revert InvalidPrice();
        return price;
    }

    function _collateralValue(uint256 amount, uint256 price) internal pure returns (uint256) {
        return Math.mulDiv(amount, price, 1e18);
    }

    function _healthFactor(Position storage p, uint256 price) internal view returns (uint256) {
        return BidlineMath.healthFactor(_collateralValue(p.collateralAmount, price), liquidationThresholdBps, p.debtAmount);
    }

    function _auctionId(uint256 positionId) internal view returns (uint256) {
        return uint256(keccak256(abi.encode(block.chainid, address(this), positionId)));
    }
}
