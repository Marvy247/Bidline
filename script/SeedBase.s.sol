// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { MockWETH } from "../src/base/MockWETH.sol";
import { MockUSDC } from "../src/base/MockUSDC.sol";
import { SolverVault } from "../src/base/SolverVault.sol";
import { MockLendingMarket } from "../src/base/MockLendingMarket.sol";

/// @notice Seed Base: market liquidity, solver inventory, borrower position.
/// @dev After this, drop the oracle to 2,700e6 to make position 1 liquidatable.
contract SeedBase is Script {
    function run() external {
        uint256 deployerPk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        uint256 solverPk = vm.envUint("SOLVER_PRIVATE_KEY");
        uint256 borrowerPk = vm.envUint("BORROWER_PRIVATE_KEY");

        address weth = vm.envAddress("BASE_WETH");
        address usdc = vm.envAddress("BASE_USDC");
        address vault = vm.envAddress("BASE_VAULT");
        address market = vm.envAddress("BASE_MARKET");
        address borrower = vm.addr(borrowerPk);
        address solver = vm.addr(solverPk);

        uint256 marketLiquidity = vm.envOr("MARKET_LIQUIDITY", uint256(100_000e6));
        uint256 solverInventory = vm.envOr("SOLVER_INVENTORY", uint256(10_000e6));
        uint256 collateral = vm.envOr("COLLATERAL_AMOUNT", uint256(1e18));
        uint256 debt = vm.envOr("DEBT_AMOUNT", uint256(2_200e6));

        vm.startBroadcast(deployerPk);
        MockUSDC(usdc).mint(market, marketLiquidity);
        MockUSDC(usdc).mint(solver, solverInventory);
        MockWETH(weth).mint(borrower, collateral);
        vm.stopBroadcast();

        vm.startBroadcast(solverPk);
        MockUSDC(usdc).approve(vault, solverInventory);
        SolverVault(vault).deposit(solverInventory);
        vm.stopBroadcast();

        vm.startBroadcast(borrowerPk);
        MockWETH(weth).approve(market, collateral);
        MockLendingMarket(payable(market)).openPosition(collateral, debt, borrower);
        vm.stopBroadcast();

        console2.log("seeded market liquidity=", marketLiquidity);
        console2.log("seeded vault inventory=", solverInventory);
        console2.log("position collateral=", collateral);
        console2.log("position debt=", debt);
    }
}
