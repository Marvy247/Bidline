// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

import { MockUSDC } from "../src/base/MockUSDC.sol";
import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";

/// @notice Deploy the Unichain Sepolia USDC and auction.
/// @dev Requires REACTIVE_ADDRESS. UNI_USDC may point at an existing token.
contract DeployAuction is Script {
    address internal constant UNI_CALLBACK_PROXY = 0x775c9B990ADe401060B78D0e98684eEf8d2466C1;

    function run() external returns (MockUSDC usdc, BidlineAuction auction) {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address owner = vm.envOr("OWNER_ADDRESS", deployer);
        address reactive = vm.envAddress("REACTIVE_ADDRESS");
        address callbackProxy = vm.envOr("UNI_CALLBACK_PROXY", UNI_CALLBACK_PROXY);

        // Reuse an existing test USDC when UNI_USDC is set; otherwise deploy a fresh mock.
        address existingUsdc = vm.envOr("UNI_USDC", address(0));

        vm.startBroadcast(pk);
        usdc = existingUsdc == address(0) ? new MockUSDC(deployer) : MockUSDC(existingUsdc);
        auction = new BidlineAuction(owner, callbackProxy, reactive, address(usdc));
        vm.stopBroadcast();

        console2.log("chain=unichain");
        console2.log("contract=MockUSDC", address(usdc));
        console2.log("contract=BidlineAuction", address(auction));
        console2.log("reactive=", reactive);
    }
}
