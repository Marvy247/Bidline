// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";

/// @notice Configure the auction on Unichain. Run after DeployBase.
contract ConfigureAuction is Script {
    function run() external {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address auction = vm.envAddress("AUCTION_ADDRESS");
        address market = vm.envAddress("BASE_MARKET");
        address solver = vm.envAddress("SOLVER_ADDRESS");
        address treasury = vm.envAddress("TREASURY_ADDRESS");

        vm.startBroadcast(pk);
        BidlineAuction(payable(auction)).configure(
            market,
            vm.envOr("BASE_CHAIN_ID", uint256(84_532)),
            solver,
            treasury,
            vm.envOr("FEE_BPS", uint256(50)),
            vm.envOr("MIN_BOND", uint256(5_000e6)),
            uint64(vm.envOr("AUCTION_DURATION", uint256(60))),
            uint64(vm.envOr("SETTLEMENT_TIMEOUT", uint256(90)))
        );
        vm.stopBroadcast();

        console2.log("configured auction=", auction);
        console2.log("market=", market);
    }
}
