// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

interface ISolverVault {
    function pay(uint256 positionId, uint256 amount) external;
    function available() external view returns (uint256);
}
