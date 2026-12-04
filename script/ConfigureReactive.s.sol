// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { BidlineReactive } from "../src/reactive/BidlineReactive.sol";

/// @notice Configure the Lasna coordinator. Run after both side chains are deployed.
contract ConfigureReactive is Script {
    function run() external {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address reactive = vm.envAddress("REACTIVE_ADDRESS");
        address market = vm.envAddress("BASE_MARKET");
        address auction = vm.envAddress("AUCTION_ADDRESS");

        vm.startBroadcast(pk);
        BidlineReactive(payable(reactive)).configure(
            market,
            auction,
            vm.envOr("BASE_CHAIN_ID", uint256(84_532)),
            vm.envOr("UNI_CHAIN_ID", uint256(1_301)),
            uint64(vm.envOr("AUCTION_DURATION", uint256(60))),
            uint64(vm.envOr("SETTLEMENT_TIMEOUT", uint256(90))),
            uint64(vm.envOr("OPEN_RETRY_DELAY", uint256(30)))
        );
        vm.stopBroadcast();

        console2.log("configured reactive=", reactive);
        console2.log("market=", market);
        console2.log("auction=", auction);
    }
}
