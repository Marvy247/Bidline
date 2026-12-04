// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { BidlineReactive } from "../src/reactive/BidlineReactive.sol";

/// @notice Deploy the coordinator on Reactive Lasna.
/// @dev Run: forge script script/DeployReactive.s.sol:DeployReactive \
///      --rpc-url $LASNA_RPC_URL --broadcast --private-key $DEPLOYER_PRIVATE_KEY
contract DeployReactive is Script {
    function run() external returns (BidlineReactive reactive) {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address owner = vm.envOr("OWNER_ADDRESS", deployer);

        vm.startBroadcast(pk);
        reactive = new BidlineReactive(owner);
        vm.stopBroadcast();

        console2.log("chain=lasna");
        console2.log("contract=BidlineReactive");
        console2.log("address=", address(reactive));
        console2.log("owner=", owner);
    }
}
