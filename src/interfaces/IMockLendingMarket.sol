// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

interface IMockLendingMarket {
    function auctionId(uint256 positionId) external view returns (uint256);
    function checkHealth(uint256 positionId) external;
    function healthFactor(uint256 positionId) external view returns (uint256);
    function collateralValue(uint256 positionId) external view returns (uint256);
    function gracePeriod() external view returns (uint256);
}
