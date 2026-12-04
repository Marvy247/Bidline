// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { MockUSDC } from "../src/base/MockUSDC.sol";
import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";

/// @notice Bond the solver and fund three bidders on Unichain.
contract SeedAuction is Script {
    function run() external {
        uint256 deployerPk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        uint256 solverPk = vm.envUint("SOLVER_PRIVATE_KEY");

        address usdc = vm.envAddress("UNI_USDC");
        address auction = vm.envAddress("AUCTION_ADDRESS");
        address solver = vm.addr(solverPk);

        uint256 bond = vm.envOr("MIN_BOND", uint256(5_000e6));
        uint256 bidderFunds = vm.envOr("BIDDER_FUNDS", uint256(10_000e6));

        address[3] memory bidders = [
            vm.envAddress("BIDDER1_ADDRESS"),
            vm.envAddress("BIDDER2_ADDRESS"),
            vm.envAddress("BIDDER3_ADDRESS")
        ];

        vm.startBroadcast(deployerPk);
        MockUSDC(usdc).mint(solver, bond);
        for (uint256 i = 0; i < bidders.length; ++i) {
            MockUSDC(usdc).mint(bidders[i], bidderFunds);
        }
        vm.stopBroadcast();

        vm.startBroadcast(solverPk);
        MockUSDC(usdc).approve(auction, bond);
        BidlineAuction(payable(auction)).registerSolver(bond);
        vm.stopBroadcast();

        for (uint256 i = 0; i < bidders.length; ++i) {
            vm.startBroadcast(vm.envUint(i == 0 ? "BIDDER1_PRIVATE_KEY" : i == 1 ? "BIDDER2_PRIVATE_KEY" : "BIDDER3_PRIVATE_KEY"));
            MockUSDC(usdc).approve(auction, type(uint256).max);
            vm.stopBroadcast();
        }

        console2.log("solver bond=", bond);
        console2.log("bidder funds each=", bidderFunds);
    }
}
