// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title SolverVault
/// @notice Pre-funded Base inventory. The market pulls exactly one settlement per position.
contract SolverVault is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    address public immutable usdc;
    address public market;
    bool public marketSet;
    uint256 public minBalance;
    mapping(uint256 => bool) public paid;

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
}
