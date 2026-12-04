// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @notice Mirrors the callback proxy's address injection into the first ABI word.
contract MockCallbackProxy {
    address public immutable reactive;
    mapping(address => uint256) public debtOf;

    constructor(address reactive_) {
        reactive = reactive_;
    }

    function execute(address target, bytes calldata payload) external {
        bytes memory patched = payload;
        address sender = reactive;
        // payload = 4-byte selector + first ABI word. The proxy replaces the 160-bit
        // address field in that first word, i.e. memory bytes [36, 68).
        assembly {
            mstore(add(patched, 36), sender)
        }
        (bool ok, bytes memory ret) = target.call(patched);
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
    }

    function debt(address c) external view returns (uint256) {
        return debtOf[c];
    }

    function setDebt(address c, uint256 amount) external {
        debtOf[c] = amount;
    }

    function pay(uint256) external payable {}

    receive() external payable {}
}
