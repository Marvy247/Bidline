// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script } from "forge-std/Script.sol";
import { console2 } from "forge-std/console2.sol";

interface IMockOracleLike {
    function setPrice(uint256 newPrice) external;
}

interface IMarketLike {
    function checkHealth(uint256 positionId) external;
    function liquidate(uint256 positionId) external;
}

/// @notice Admin-side demo actions on Base: drop the oracle, flag the position, or liquidate.
/// @dev Usage:
///      ACTION=drop    forge script script/DemoActions.s.sol --rpc-url $BASE_RPC --broadcast ...
///      ACTION=pending ...
///      ACTION=liquidate ...
contract DemoActions is Script {
    function run() external {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address oracle = vm.envAddress("BASE_ORACLE");
        address market = vm.envAddress("BASE_MARKET");
        uint256 positionId = vm.envOr("POSITION_ID", uint256(1));
        uint256 price = vm.envOr("DEMO_PRICE", uint256(2_700e6));
        string memory action = vm.envOr("ACTION", string("drop"));

        vm.startBroadcast(pk);
        if (_eq(action, "drop") || _eq(action, "pending")) {
            IMockOracleLike(oracle).setPrice(price);
        }
        if (_eq(action, "pending")) {
            IMarketLike(market).checkHealth(positionId);
        }
        if (_eq(action, "liquidate")) {
            IMarketLike(market).liquidate(positionId);
        }
        vm.stopBroadcast();

        console2.log("action=", action);
        console2.log("position=", positionId);
        console2.log("price=", price);
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
