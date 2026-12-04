// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { BaseTest } from "./Base.t.sol";
import { MockCallbackProxy } from "./mocks/MockCallbackProxy.sol";
import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";
import { MockLendingMarket } from "../src/base/MockLendingMarket.sol";
import { BidlineReactive } from "../src/reactive/BidlineReactive.sol";
import { IReactive } from "@reactive/interfaces/IReactive.sol";

contract IntegrationTest is BaseTest {
    function _logCron() internal view returns (IReactive.LogRecord memory log) {
        log.chainId = LASNA;
        log.contractAddress = reactive.CRON();
        log.topic0 = reactive.CRON_TOPIC0();
        log.data = "";
    }

    function _startAuction() internal returns (uint256 id) {
        vm.recordLogs();
        _pending();
        IReactive.LogRecord memory unhealthy =
            _logFromLastEvent(reactive.POSITION_UNHEALTHY_TOPIC(), BASE, address(market));
        _fire(unhealthy);

        id = market.auctionId(1);
        vm.recordLogs();
        _deliverLast();
        IReactive.LogRecord memory opened =
            _logFromLastEvent(reactive.AUCTION_OPENED_TOPIC(), UNICHAIN, address(auction));
        _fire(opened);
    }

    function _closeAndAnnounce(uint256 id) internal {
        _bid(id, bidder1, 2_600e6);
        vm.warp(auction.getAuction(id).deadline);
        vm.recordLogs();
        auction.close(id);
        IReactive.LogRecord memory settled =
            _logFromLastEvent(reactive.AUCTION_SETTLED_TOPIC(), UNICHAIN, address(auction));
        _fire(settled);
    }

    function _confirmLoop(uint256 id) internal {
        vm.recordLogs();
        _deliverLast(); // settle on Base
        IReactive.LogRecord memory positionSettled =
            _logFromLastEvent(reactive.POSITION_SETTLED_TOPIC(), BASE, address(market));
        _fire(positionSettled);
        _deliverLast(); // confirm on Unichain
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Confirmed));
    }

    function test_integration_successLoop() public {
        uint256 id = _startAuction();
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Open));

        _closeAndAnnounce(id);
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.Settled));

        _confirmLoop(id);

        MockLendingMarket.Position memory p = market.getPosition(1);
        assertEq(uint8(p.state), uint8(MockLendingMarket.PositionState.Settled));
        assertEq(weth.balanceOf(bidder1), COLLATERAL);
        assertEq(market.reserve(), PENALTY);
        assertEq(usdc.balanceOf(borrower), DEBT + 277e6);
        assertEq(usdc.balanceOf(solver), 5_000e6 + 2_323e6);
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.ConfirmRequested));
    }

    function test_integration_fallbackLoop() public {
        uint256 id = _startAuction();
        vm.warp(auction.getAuction(id).deadline);
        vm.recordLogs();
        auction.close(id);
        IReactive.LogRecord memory failed = _logFromLastEvent(reactive.AUCTION_FAILED_TOPIC(), UNICHAIN, address(auction));
        _fire(failed);
        _deliverLast();

        assertEq(uint8(market.getPosition(1).state), uint8(MockLendingMarket.PositionState.Fallback));
        assertEq(weth.balanceOf(address(market)), COLLATERAL);

        usdc.mint(address(this), 2_310e6);
        usdc.approve(address(market), type(uint256).max);
        market.liquidate(1);
        assertEq(weth.balanceOf(address(this)), COLLATERAL);
    }

    function test_integration_slashLoop() public {
        uint256 id = _startAuction();
        _closeAndAnnounce(id);
        _deliverLast(); // Base settlement succeeds
        assertEq(uint8(market.getPosition(1).state), uint8(MockLendingMarket.PositionState.Settled));

        uint256 borrowerBefore = usdc.balanceOf(borrower);
        vm.warp(block.timestamp + SETTLE_TIMEOUT + 1);
        _fire(_logCron());
        _deliverLast(); // Unichain slash

        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Slashed));
        assertEq(auction.refundable(bidder1), 2_600e6);
        assertEq(usdc.balanceOf(borrower), borrowerBefore + 277e6);
    }

    function test_integration_auth() public {
        uint256 id = market.auctionId(1);
        vm.expectRevert();
        market.fallbackLiquidate(address(reactive), 1, id);

        _pending();
        MockCallbackProxy evil = new MockCallbackProxy(makeAddr("attacker"));
        bytes memory payload =
            abi.encodeWithSignature("fallbackLiquidate(address,uint256,uint256)", address(0), 1, id);
        vm.expectRevert();
        evil.execute(address(market), payload);
    }

    function test_integration_idempotentReplay() public {
        uint256 id = _startAuction();
        _closeAndAnnounce(id);
        _confirmLoop(id);

        uint256 solverBefore = usdc.balanceOf(solver);
        uint256 borrowerBefore = usdc.balanceOf(borrower);
        _confirm(id);
        _settleMarket(id);
        assertEq(usdc.balanceOf(solver), solverBefore);
        assertEq(usdc.balanceOf(borrower), borrowerBefore);
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Confirmed));
    }

    function test_integration_missedOpenedLog() public {
        vm.recordLogs();
        _pending();
        IReactive.LogRecord memory unhealthy =
            _logFromLastEvent(reactive.POSITION_UNHEALTHY_TOPIC(), BASE, address(market));
        _fire(unhealthy);

        uint256 id = market.auctionId(1);
        _deliverLast(); // auction opens, but we deliberately do not fire AuctionOpened
        assertEq(uint8(reactive.getTracked(id).stage), uint8(BidlineReactive.Stage.OpenRequested));

        _bid(id, bidder1, 2_600e6);
        vm.warp(auction.getAuction(id).deadline);
        vm.recordLogs();
        auction.close(id);
        IReactive.LogRecord memory settled =
            _logFromLastEvent(reactive.AUCTION_SETTLED_TOPIC(), UNICHAIN, address(auction));
        _fire(settled);
        _confirmLoop(id);

        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Confirmed));
    }
}
