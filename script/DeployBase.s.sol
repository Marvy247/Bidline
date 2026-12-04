// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { MockWETH } from "../src/base/MockWETH.sol";
import { MockUSDC } from "../src/base/MockUSDC.sol";
import { MockOracle } from "../src/base/MockOracle.sol";
import { SolverVault } from "../src/base/SolverVault.sol";
import { MockLendingMarket } from "../src/base/MockLendingMarket.sol";

/// @notice Deploy the Base Sepolia stack: mock assets, oracle, vault, market.
/// @dev Requires REACTIVE_ADDRESS, SOLVER_PRIVATE_KEY, SOLVER_ADDRESS, TREASURY_ADDRESS.
contract DeployBase is Script {
    address internal constant BASE_CALLBACK_PROXY = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;

    function run()
        external
        returns (
            MockWETH weth,
            MockUSDC usdc,
            MockOracle oracle,
            SolverVault vault,
            MockLendingMarket market
        )
    {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address owner = vm.envOr("OWNER_ADDRESS", deployer);
        address reactive = vm.envAddress("REACTIVE_ADDRESS");
        address callbackProxy = vm.envOr("BASE_CALLBACK_PROXY", BASE_CALLBACK_PROXY);
        address solver = vm.envAddress("SOLVER_ADDRESS");

        vm.startBroadcast(pk);
        weth = new MockWETH(deployer);
        usdc = new MockUSDC(deployer);
        oracle = new MockOracle(deployer, vm.envOr("INITIAL_PRICE", uint256(3_000e6)), 3_600);
        vault = new SolverVault(address(usdc), solver);
        market = new MockLendingMarket(
            owner,
            address(weth),
            address(usdc),
            address(oracle),
            address(vault),
            callbackProxy,
            reactive,
            vm.envOr("GRACE_PERIOD", uint256(300)),
            vm.envOr("MAX_LTV_BPS", uint256(7_500)),
            vm.envOr("LIQUIDATION_THRESHOLD_BPS", uint256(8_000)),
            vm.envOr("PENALTY_BPS", uint256(500))
        );
        vm.stopBroadcast();

        // The vault owner is the solver, so setMarket must come from the solver key.
        vm.startBroadcast(vm.envUint("SOLVER_PRIVATE_KEY"));
        vault.setMarket(address(market));
        vm.stopBroadcast();

        console2.log("chain=base");
        console2.log("contract=MockWETH", address(weth));
        console2.log("contract=MockUSDC", address(usdc));
        console2.log("contract=MockOracle", address(oracle));
        console2.log("contract=SolverVault", address(vault));
        console2.log("contract=MockLendingMarket", address(market));
        console2.log("reactive=", reactive);
    }
}
