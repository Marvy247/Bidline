// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { BaseTest } from "./Base.t.sol";
import { BidlineReactive } from "../src/reactive/BidlineReactive.sol";
import { MockSystem } from "./mocks/MockSystem.sol";
import { IReactive } from "@reactive/interfaces/IReactive.sol";

contract ReactiveTest is BaseTest {
    event CapacityExceeded(uint256 indexed auctionId, uint256 indexed positionId);
    uint256 internal constant RESERVE = 2_321_608_041;

    // ---------------------------------------------------------------------
    // Log builders
    // ---------------------------------------------------------------------

    function _logUnhealthy(uint256 positionId) internal view returns (IReactive.LogRecord memory log) {
        log.chainId = BASE;
        log.contractAddress = address(market);
        log.topic0 = reactive.POSITION_UNHEALTHY_TOPIC();
        log.topic1 = positionId;
        log.topic2 = uint256(uint160(borrower));
        log.data = abi.encode(DEBT, PENALTY, COLLATERAL, DROP_PRICE, address(weth), address(usdc), borrower);
    }

    function _logOpened(uint256 id, uint256 positionId, uint64 deadline) internal view returns (IReactive.LogRecord memory log) {
        log.chainId = UNICHAIN;
        log.contractAddress = address(auction);
        log.topic0 = reactive.AUCTION_OPENED_TOPIC();
        log.topic1 = id;
        log.topic2 = positionId;
        log.topic3 = uint256(uint160(borrower));
        log.data = abi.encode(RESERVE, DEBT, PENALTY, COLLATERAL, DROP_PRICE, address(weth), address(usdc), borrower, deadline);
    }

    function _logSettled(uint256 id, uint256 positionId) internal view returns (IReactive.LogRecord memory log) {
        log.chainId = UNICHAIN;
        log.contractAddress = address(auction);
        log.topic0 = reactive.AUCTION_SETTLED_TOPIC();
        log.topic1 = id;
        log.topic2 = positionId;
        log.topic3 = uint256(uint160(bidder1));
        log.data = abi.encode(2_600e6, bidder1, 13e6, 277e6);
    }

    function _logFailed(uint256 id, uint256 positionId, uint8 reason) internal view returns (IReactive.LogRecord memory log) {
        log.chainId = UNICHAIN;
        log.contractAddress = address(auction);
        log.topic0 = reactive.AUCTION_FAILED_TOPIC();
        log.topic1 = id;
        log.topic2 = positionId;
        log.data = abi.encode(reason);
    }

    function _logPositionSettled(uint256 id, uint256 positionId) internal view returns (IReactive.LogRecord memory log) {
        log.chainId = BASE;
        log.contractAddress = address(market);
        log.topic0 = reactive.POSITION_SETTLED_TOPIC();
        log.topic1 = positionId;
        log.topic2 = id;
        log.topic3 = uint256(uint160(bidder1));
        log.data = abi.encode(2_600e6, 2_310e6, 13e6, 277e6);
    }

    function _logCron() internal view returns (IReactive.LogRecord memory log) {
        log.chainId = LASNA;
        log.contractAddress = reactive.CRON();
        log.topic0 = reactive.CRON_TOPIC0();
        log.data = "";
    }

    function _id(uint256 positionId) internal view returns (uint256) {
        return uint256(keccak256(abi.encode(BASE, address(market), positionId)));
    }

    function _trackedOpen() internal returns (uint256 id) {
        id = _id(1);
        _fire(_logUnhealthy(1));
        _fire(_logOpened(id, 1, uint64(block.timestamp + DURATION)));
    }

    function _args(bytes memory payload) internal pure returns (bytes memory out) {
        out = new bytes(payload.length - 4);
        for (uint256 i = 0; i < out.length; ++i) out[i] = payload[i + 4];
    }

    // 1
    function test_configure_subscribesFiveEvents() public view {
        assertEq(system.subscriptionCount(), 5);
        (uint256 chain0, address contract0, uint256 topic0,,,) = system.subscriptions(0);
        assertEq(chain0, BASE);
        assertEq(contract0, address(market));
        assertEq(topic0, reactive.POSITION_UNHEALTHY_TOPIC());
        (uint256 chain1,,,,,) = system.subscriptions(1);
        assertEq(chain1, BASE);
        (uint256 chain2,,,,,) = system.subscriptions(2);
        assertEq(chain2, UNICHAIN);
        (uint256 chain3,,,,,) = system.subscriptions(3);
        assertEq(chain3, UNICHAIN);
        (uint256 chain4,,,,,) = system.subscriptions(4);
        assertEq(chain4, UNICHAIN);
    }

    // 2
    function test_configure_twice_reverts() public {
        vm.expectRevert(BidlineReactive.AlreadyConfigured.selector);
        reactive.configure(address(market), address(auction), BASE, UNICHAIN, 60, 90, 30);
    }

    // 3
    function test_react_nonSystem_reverts() public {
        IReactive.LogRecord memory log;
        vm.prank(bidder1);
        vm.expectRevert();
        reactive.react(log);
    }

    // 4
    function test_react_unknownTopic_returns() public {
        uint256 before = system.callbackCount();
        IReactive.LogRecord memory log = _logUnhealthy(1);
        log.topic0 = 123;
        _fire(log);
        assertEq(system.callbackCount(), before);
    }

    // 5
    function test_react_wrongChain_returns() public {
        uint256 before = system.callbackCount();
        IReactive.LogRecord memory log = _logUnhealthy(1);
        log.chainId = 999;
        _fire(log);
        assertEq(system.callbackCount(), before);
    }

    // 6
    function test_react_wrongContract_returns() public {
        uint256 before = system.callbackCount();
        IReactive.LogRecord memory log = _logUnhealthy(1);
        log.contractAddress = bidder1;
        _fire(log);
        assertEq(system.callbackCount(), before);
    }

    // 7
    function test_unhealthy_decodesAndRequestsOpen() public {
        uint256 before = system.callbackCount();
        _fire(_logUnhealthy(1));
        assertEq(system.callbackCount(), before + 1);

        MockSystem.Callback memory cb = system.lastCallback();
        assertEq(cb.chainId, UNICHAIN);
        assertEq(cb.recipient, address(auction));
        assertEq(cb.gasLimit, reactive.OPEN_GAS());
        (
            address placeholder,
            uint256 auctionId,
            uint256 positionId,
            address borrower_,
            uint256 debt,
            uint256 penalty,
            uint256 collateral,
            uint256 value,
            address collateralAsset,
            address debtAsset,
            address recipient,
            uint64 duration
        ) = abi.decode(
            _args(cb.payload),
            (address, uint256, uint256, address, uint256, uint256, uint256, uint256, address, address, address, uint64)
        );
        assertEq(placeholder, address(0));
        assertEq(auctionId, _id(1));
        assertEq(positionId, 1);
        assertEq(borrower_, borrower);
        assertEq(debt, DEBT);
        assertEq(penalty, PENALTY);
        assertEq(collateral, COLLATERAL);
        assertEq(value, DROP_PRICE);
        assertEq(collateralAsset, address(weth));
        assertEq(debtAsset, address(usdc));
        assertEq(recipient, borrower);
        assertEq(uint256(duration), DURATION);
        assertEq(reactive.activeCount(), 1);
        assertEq(uint8(reactive.getTracked(_id(1)).stage), uint8(BidlineReactive.Stage.OpenRequested));
    }

    // 8
    function test_unhealthy_duplicate_idempotent() public {
        _fire(_logUnhealthy(1));
        uint256 afterFirst = system.callbackCount();
        _fire(_logUnhealthy(1));
        assertEq(system.callbackCount(), afterFirst);
        assertEq(reactive.activeCount(), 1);
    }

    // 9
    function test_auctionOpened_setsStage() public {
        uint256 id = _trackedOpen();
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.Open));
        assertEq(uint256(reactive.getTracked(id).deadline), block.timestamp + DURATION);
        assertEq(reactive.getTracked(id).reservePrice, RESERVE);
        assertEq(reactive.activeCount(), 1);
    }

    // 10
    function test_auctionSettled_requestsSettle() public {
        uint256 id = _trackedOpen();
        uint256 before = system.callbackCount();
        _fire(_logSettled(id, 1));
        assertEq(system.callbackCount(), before + 1);
        MockSystem.Callback memory cb = system.lastCallback();
        assertEq(cb.chainId, BASE);
        assertEq(cb.recipient, address(market));
        (address placeholder, uint256 positionId, uint256 auctionId, address winner, address recipient, uint256 amount, uint256 fee, uint256 surplus) =
            abi.decode(_args(cb.payload), (address, uint256, uint256, address, address, uint256, uint256, uint256));
        assertEq(placeholder, address(0));
        assertEq(positionId, 1);
        assertEq(auctionId, id);
        assertEq(winner, bidder1);
        assertEq(recipient, bidder1);
        assertEq(amount, 2_600e6);
        assertEq(fee, 13e6);
        assertEq(surplus, 277e6);
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.Settled));
    }

    // 11
    function test_auctionFailed_requestsFallback() public {
        uint256 id = _trackedOpen();
        uint256 before = system.callbackCount();
        _fire(_logFailed(id, 1, 0));
        assertEq(system.callbackCount(), before + 1);
        MockSystem.Callback memory cb = system.lastCallback();
        assertEq(cb.chainId, BASE);
        (address placeholder, uint256 positionId, uint256 auctionId) =
            abi.decode(_args(cb.payload), (address, uint256, uint256));
        assertEq(placeholder, address(0));
        assertEq(positionId, 1);
        assertEq(auctionId, id);
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.Failed));
        assertEq(reactive.activeCount(), 0);
    }

    // 12
    function test_positionSettled_requestsConfirm() public {
        uint256 id = _trackedOpen();
        uint256 before = system.callbackCount();
        _fire(_logPositionSettled(id, 1));
        assertEq(system.callbackCount(), before + 1);
        MockSystem.Callback memory cb = system.lastCallback();
        assertEq(cb.chainId, UNICHAIN);
        assertEq(cb.recipient, address(auction));
        (address placeholder, uint256 auctionId, uint256 positionId) =
            abi.decode(_args(cb.payload), (address, uint256, uint256));
        assertEq(placeholder, address(0));
        assertEq(auctionId, id);
        assertEq(positionId, 1);
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.ConfirmRequested));
    }

    // 13
    function test_cron_retriesOpenOnce() public {
        _fire(_logUnhealthy(1));
        uint256 before = system.callbackCount();
        vm.warp(block.timestamp + 31);
        _fire(_logCron());
        assertEq(system.callbackCount(), before + 1);
        assertEq(reactive.getTracked(_id(1)).openAttempts, 2);
    }

    // 14
    function test_cron_stopsAfterTwoUnansweredOpens() public {
        _fire(_logUnhealthy(1));
        vm.warp(block.timestamp + 31);
        _fire(_logCron());
        uint256 afterRetry = system.callbackCount();
        vm.warp(block.timestamp + 31);
        _fire(_logCron());
        assertEq(system.callbackCount(), afterRetry);
        assertEq(reactive.activeCount(), 0);
        assertEq(reactive.getTracked(_id(1)).openAttempts, 2);
    }

    // 15
    function test_cron_closesExpiredAuction() public {
        uint256 id = _trackedOpen();
        uint256 before = system.callbackCount();
        vm.warp(block.timestamp + DURATION + reactive.CLOSE_BUFFER() + 1);
        _fire(_logCron());
        assertEq(system.callbackCount(), before + 1);
        MockSystem.Callback memory cb = system.lastCallback();
        assertEq(cb.chainId, UNICHAIN);
        (address placeholder, uint256 auctionId) = abi.decode(_args(cb.payload), (address, uint256));
        assertEq(placeholder, address(0));
        assertEq(auctionId, id);
        assertEq(reactive.activeCount(), 0);
    }

    // 16
    function test_cron_slashesAfterTimeout() public {
        uint256 id = _trackedOpen();
        _fire(_logSettled(id, 1));
        uint256 before = system.callbackCount();
        vm.warp(block.timestamp + SETTLE_TIMEOUT + 1);
        _fire(_logCron());
        assertEq(system.callbackCount(), before + 1);
        MockSystem.Callback memory cb = system.lastCallback();
        assertEq(cb.chainId, UNICHAIN);
        (address placeholder, uint256 auctionId) = abi.decode(_args(cb.payload), (address, uint256));
        assertEq(placeholder, address(0));
        assertEq(auctionId, id);
        assertEq(reactive.activeCount(), 0);
    }

    // 17
    function test_cron_stopsWhenActiveEmpty() public {
        uint256 id = _trackedOpen();
        uint256 before = system.unsubscriptionCount();
        _fire(_logFailed(id, 1, 0));
        assertEq(reactive.activeCount(), 0);
        assertGt(system.unsubscriptionCount(), before);
    }

    // 18
    function test_pause_unsubscribesAll() public {
        reactive.pause();
        assertFalse(reactive.active());
        assertEq(system.unsubscriptionCount(), 5);
    }

    // 19
    function test_resume_resubscribesAll() public {
        reactive.pause();
        reactive.resume();
        assertTrue(reactive.active());
        assertEq(system.subscriptionCount(), 10);
    }

    // 20
    function test_retry_routesByStage() public {
        _fire(_logUnhealthy(1));
        uint256 before = system.callbackCount();
        reactive.retry(_id(1));
        assertEq(system.callbackCount(), before + 1);
        assertEq(reactive.getTracked(_id(1)).openAttempts, 1);
    }

    // 21
    function test_capacityExceeded() public {
        for (uint256 i = 100; i < 108; ++i) {
            _fire(_logUnhealthy(i));
        }
        assertEq(reactive.activeCount(), 8);
        uint256 before = system.callbackCount();
        uint256 ninth = _id(108);
        vm.expectEmit(false, false, false, true, address(reactive));
        emit CapacityExceeded(ninth, 108);
        _fire(_logUnhealthy(108));
        assertEq(system.callbackCount(), before);
        assertEq(reactive.activeCount(), 8);
    }

    // 22
    function test_coverDebt() public {
        vm.deal(address(reactive), 2 ether);
        system.setDebt(address(reactive), 1 ether);
        uint256 before = SYSTEM.balance;
        reactive.coverDebt();
        assertEq(SYSTEM.balance, before + 1 ether);
        assertEq(SYSTEM.balance, before + 1 ether);
    }

    // 23
    function test_withdraw_debtOutstanding_reverts() public {
        system.setDebt(address(reactive), 1 ether);
        vm.expectRevert(BidlineReactive.DebtOutstanding.selector);
        reactive.withdraw(payable(bidder1), 0);

        system.setDebt(address(reactive), 0);
        vm.deal(address(reactive), 1 ether);
        uint256 before = bidder1.balance;
        reactive.withdraw(payable(bidder1), 1 ether);
        assertEq(bidder1.balance, before + 1 ether);
    }
}
