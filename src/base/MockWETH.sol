// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { MockERC20 } from "./MockERC20.sol";

/// @title MockWETH
/// @notice 18-decimal demo collateral. The demo mints it; no real ETH is wrapped.
contract MockWETH is MockERC20 {
    constructor(address owner_) MockERC20("Mock Wrapped Ether", "mWETH", 18, owner_) {}
}
