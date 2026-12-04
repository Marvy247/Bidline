// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IReactive } from "@reactive/interfaces/IReactive.sol";
import { ISystemContract } from "@reactive/interfaces/ISystemContract.sol";

interface ICallbackProxy {
    function execute(address target, bytes calldata payload) external;
}

/// @notice Minimal Reactive system for local tests. Etch its code at 0x8888.
contract MockSystem {
    struct Callback {
        uint256 chainId;
        address recipient;
        uint64 gasLimit;
        bytes payload;
    }

    struct Subscription {
        uint256 chainId;
        address contractAddress;
        uint256 topic0;
        uint256 topic1;
        uint256 topic2;
        uint256 topic3;
    }

    Callback[] public callbacks;
    Subscription[] public subscriptions;
    Subscription[] public unsubscriptions;
    mapping(address => uint256) public debtOf;
    uint256 public received;

    receive() external payable {
        received += msg.value;
    }

    function subscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external {
        subscriptions.push(Subscription(chainId_, contract_, topic0_, topic1_, topic2_, topic3_));
    }

    function unsubscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external {
        unsubscriptions.push(Subscription(chainId_, contract_, topic0_, topic1_, topic2_, topic3_));
    }

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory c) external {
        callbacks.push(Callback(c.chainId, c.recipient, c.gasLimit, c.payload));
    }

    function callbackCount() external view returns (uint256) {
        return callbacks.length;
    }

    function subscriptionCount() external view returns (uint256) {
        return subscriptions.length;
    }

    function unsubscriptionCount() external view returns (uint256) {
        return unsubscriptions.length;
    }

    function lastCallback() external view returns (Callback memory) {
        return callbacks[callbacks.length - 1];
    }

    function callbackAt(uint256 i) external view returns (Callback memory) {
        return callbacks[i];
    }

    /// @notice Deliver a recorded callback through the mock proxy.
    function deliver(uint256 index, address proxy) external {
        Callback memory c = callbacks[index];
        ICallbackProxy(proxy).execute(c.recipient, c.payload);
    }

    /// @notice Fire a log into a reactive contract. msg.sender becomes this system.
    function fire(address reactive, IReactive.LogRecord calldata log_) external {
        IReactive(payable(reactive)).react(log_);
    }

    function setDebt(address account, uint256 amount) external {
        debtOf[account] = amount;
    }

    function debt(address account) external view returns (uint256) {
        return debtOf[account];
    }

    function depositTo(address) external payable {
        received += msg.value;
    }
}
