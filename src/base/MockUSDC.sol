// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { MockERC20 } from "./MockERC20.sol";

/// @title MockUSDC
/// @notice 6-decimal demo debt and bid asset.
contract MockUSDC is MockERC20 {
    constructor(address owner_) MockERC20("Mock USD Coin", "mUSDC", 6, owner_) {}
}
