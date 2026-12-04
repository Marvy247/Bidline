// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

interface IMockOracle {
    function latestPrice() external view returns (uint256 price, uint256 updatedAt);
    function isFresh() external view returns (bool);
}
