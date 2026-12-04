// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";

/// @title MockOracle
/// @notice Owner-set USDC-per-WETH price with a staleness window. Testnet only.
contract MockOracle is Ownable {
    uint256 public price;
    uint256 public updatedAt;
    uint256 public maxStaleness;

    event PriceUpdated(uint256 price, uint256 updatedAt);
    event MaxStalenessUpdated(uint256 maxStaleness);

    error InvalidPrice();
    error InvalidStaleness();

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
        emit MaxStalenessUpdated(newMax);
    }
}
