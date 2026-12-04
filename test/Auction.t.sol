// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { BaseTest } from "./Base.t.sol";
import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";

contract AuctionTest is BaseTest {
    uint256 internal constant RESERVE = 2_321_608_041;

    function _openWith(
        uint256 positionId,
        address borrower_,
        uint256 debtAmount,
        uint256 penaltyAmount,
        uint256 collateralValue,
        address collateralAsset,
        address debtAsset,
        address recipient,
        uint64 duration
    ) internal returns (uint256 id) {
        id = uint256(keccak256(abi.encode(BASE, address(market), positionId)));
        proxy.execute(
            address(auction),
            abi.encodeWithSignature(
                "openAuction(address,uint256,uint256,address,uint256,uint256,uint256,uint256,address,address,address,uint64)",
                address(0),
                id,
                positionId,
                borrower_,
                debtAmount,
                penaltyAmount,
                COLLATERAL,
                collateralValue,
                collateralAsset,
                debtAsset,
                recipient,
                duration
            )
        );
    }

    function _slashViaCallback(uint256 id) internal {
        proxy.execute(
            address(auction), abi.encodeWithSignature("slashSolver(address,uint256)", address(0), id)
        );
    }

    // 1
    function test_configure_setsTerms() public view {
        (
            address market_,
            uint256 baseChainId_,
            address solver_,
            address treasury_,
            uint256 feeBps_,
            uint256 minBond_,
            uint64 duration_,
            uint64 timeout_,
            bool configured_
        ) = auction.config();
        assertEq(market_, address(market));
        assertEq(baseChainId_, BASE);
        assertEq(solver_, solver);
        assertEq(treasury_, treasury);
        assertEq(feeBps_, FEE_BPS);
        assertEq(minBond_, MIN_BOND);
        assertEq(duration_, DURATION);
        assertEq(timeout_, SETTLE_TIMEOUT);
        assertTrue(configured_);
    }

    // 2
    function test_configure_twice_reverts() public {
        vm.expectRevert(BidlineAuction.AlreadyConfigured.selector);
        auction.configure(address(market), BASE, solver, treasury, FEE_BPS, MIN_BOND, uint64(DURATION), uint64(SETTLE_TIMEOUT));
    }

    // 3a
    function test_openAuction_acceptsSourceChainDebtAsset() public {
        _pending();
        address sourceDebtAsset = makeAddr("base-usdc");
        uint256 id = _openWith(
            1,
            borrower,
            DEBT,
            PENALTY,
            COLLATERAL * INITIAL_PRICE / 1e18,
            address(weth),
            sourceDebtAsset,
            borrower,
            uint64(DURATION)
        );

        BidlineAuction.Auction memory a = auction.getAuction(id);
        assertEq(a.debtAsset, sourceDebtAsset);
        assertEq(a.collateralAsset, address(weth));
        assertEq(a.borrowerRecipient, borrower);
        assertEq(uint8(a.state), uint8(BidlineAuction.AuctionState.Open));
    }

    // 3
    function test_openAuction_setsTerms() public {
        uint256 id = _openAuction();
        BidlineAuction.Auction memory a = auction.getAuction(id);
        assertEq(uint8(a.state), uint8(BidlineAuction.AuctionState.Open));
        assertEq(a.reservePrice, RESERVE);
        assertEq(a.deadline, block.timestamp + DURATION);
        assertEq(a.feeBps, FEE_BPS);
        assertEq(a.settlementTimeout, SETTLE_TIMEOUT);
        assertEq(auction.activeAuctions(), 1);
        assertEq(auction.activeAuctionsBySolver(solver), 1);
    }

    // 4
    function test_open_wrongId_reverts() public {
        _pending();
        uint256 id = market.auctionId(1) + 1;
        vm.expectRevert(BidlineAuction.BadAuctionId.selector);
        proxy.execute(address(auction), _openPayload(id));
    }

    // 5
    function test_open_exists_reverts() public {
        uint256 id = _openAuction();
        vm.expectRevert(BidlineAuction.AuctionExists.selector);
        proxy.execute(address(auction), _openPayload(id));
    }

    // 6
    function test_open_unbonded_reverts() public {
        _pending();
        auction.setMinBond(6_000e6);
        uint256 id = market.auctionId(1);
        vm.expectRevert(BidlineAuction.SolverNotBonded.selector);
        proxy.execute(address(auction), _openPayload(id));
    }

    // 7
    function test_open_solverBusy_reverts() public {
        _openAuction();
        uint256 id2 = uint256(keccak256(abi.encode(BASE, address(market), 2)));
        vm.expectRevert(BidlineAuction.SolverBusy.selector);
        _openWith(2, borrower, DEBT, PENALTY, DROP_PRICE, address(weth), address(usdc), borrower, uint64(DURATION));
    }

    // 8
    function test_open_contractRecipient_reverts() public {
        _pending();
        uint256 id = market.auctionId(1);
        vm.expectRevert(BidlineAuction.InvalidRecipient.selector);
        _openWith(1, borrower, DEBT, PENALTY, DROP_PRICE, address(weth), address(usdc), address(market), uint64(DURATION));
    }

    // 9
    function test_open_badDuration_reverts() public {
        _pending();
        uint256 id = market.auctionId(1);
        vm.expectRevert(BidlineAuction.BadDuration.selector);
        _openWith(1, borrower, DEBT, PENALTY, DROP_PRICE, address(weth), address(usdc), borrower, 61);
    }

    // 10
    function test_bid_belowReserve_reverts() public {
        uint256 id = _openAuction();
        vm.prank(bidder1);
        vm.expectRevert(BidlineAuction.BidTooLow.selector);
        auction.bid(id, RESERVE - 1, bidder1);
    }

    // 11
    function test_minNextBid_increment() public {
        uint256 id = _openAuction();
        assertEq(auction.minNextBid(id), RESERVE);
        _bid(id, bidder1, 2_600e6);
        assertEq(auction.minNextBid(id), 2_626e6);
        vm.prank(bidder2);
        vm.expectRevert(BidlineAuction.BidTooLow.selector);
        auction.bid(id, 2_625e6, bidder2);
        _bid(id, bidder2, 2_626e6);
    }

    // 12
    function test_bid_afterDeadline_reverts() public {
        uint256 id = _openAuction();
        vm.warp(auction.getAuction(id).deadline);
        vm.prank(bidder1);
        vm.expectRevert(BidlineAuction.AuctionExpired.selector);
        auction.bid(id, 2_600e6, bidder1);
    }

    // 13
    function test_close_beforeDeadline_reverts() public {
        uint256 id = _openAuction();
        vm.expectRevert(BidlineAuction.AuctionNotExpired.selector);
        auction.close(id);
    }

    // 14
    function test_close_success() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        BidlineAuction.Auction memory a = auction.getAuction(id);
        assertEq(uint8(a.state), uint8(BidlineAuction.AuctionState.Settled));
        assertEq(a.solverFee, 13e6);
        assertEq(a.borrowerSurplus, 277e6);
        assertEq(a.highestBidder, bidder1);
        assertEq(auction.activeAuctions(), 1);
    }

    // 15
    function test_close_noBids_fails() public {
        uint256 id = _openAuction();
        _close(id);
        BidlineAuction.Auction memory a = auction.getAuction(id);
        assertEq(uint8(a.state), uint8(BidlineAuction.AuctionState.Failed));
        assertEq(auction.activeAuctions(), 0);
        assertEq(auction.activeAuctionsBySolver(solver), 0);
    }

    // 16
    function test_bid_oneWeiBelowReserve_reverts() public {
        uint256 id = _openAuction();
        vm.prank(bidder1);
        vm.expectRevert(BidlineAuction.BidTooLow.selector);
        auction.bid(id, RESERVE - 1, bidder1);
    }

    // 17
    function test_withdrawRefund() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_400e6);
        _bid(id, bidder2, 2_500e6);
        assertEq(auction.refundable(bidder1), 2_400e6);
        uint256 before = usdc.balanceOf(bidder1);
        vm.prank(bidder1);
        auction.withdrawRefund();
        assertEq(usdc.balanceOf(bidder1), before + 2_400e6);
        assertEq(auction.refundable(bidder1), 0);
    }

    // 18
    function test_confirm_paysBoth() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        _settleMarket(id);
        uint256 solverBefore = usdc.balanceOf(solver);
        uint256 borrowerBefore = usdc.balanceOf(borrower);
        _confirm(id);

        assertEq(usdc.balanceOf(solver), solverBefore + 2_323e6);
        assertEq(usdc.balanceOf(borrower), borrowerBefore + 277e6);
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Confirmed));
        assertEq(auction.activeAuctions(), 0);
    }

    // 19
    function test_confirm_wrongPosition_reverts() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        vm.expectRevert(BidlineAuction.BadAuctionId.selector);
        proxy.execute(
            address(auction),
            abi.encodeWithSignature("confirmSettlement(address,uint256,uint256)", address(0), id, 2)
        );
    }

    // 20
    function test_forceSlash_beforeTimeout_reverts() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        vm.expectRevert(BidlineAuction.NotExpired.selector);
        auction.forceSlash(id);
        _slashViaCallback(id);
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Settled));
    }

    // 21
    function test_slash_refundsAndCompensates() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        _settleMarket(id);
        uint256 borrowerBefore = usdc.balanceOf(borrower);
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        vm.warp(block.timestamp + SETTLE_TIMEOUT + 1);
        _slashViaCallback(id);

        assertEq(auction.refundable(bidder1), 2_600e6);
        assertEq(usdc.balanceOf(borrower), borrowerBefore + 277e6);
        assertEq(usdc.balanceOf(treasury), treasuryBefore + 4_723e6);
        assertEq(auction.solverBond(solver), 0);
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Slashed));
    }

    // 22
    function test_forceSlash() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        vm.warp(block.timestamp + SETTLE_TIMEOUT + 1);
        auction.forceSlash(id);
        assertEq(uint8(auction.getAuction(id).state), uint8(BidlineAuction.AuctionState.Slashed));
        assertEq(auction.refundable(bidder1), 2_600e6);
    }

    // 23
    function test_withdrawBond_active_reverts() public {
        _openAuction();
        vm.prank(solver);
        vm.expectRevert(BidlineAuction.ActiveAuctions.selector);
        auction.withdrawBond(1e6);
    }

    // 24
    function test_withdrawBond_afterConfirm() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        _settleMarket(id);
        _confirm(id);

        vm.startPrank(solver);
        auction.registerSolver(1_000e6);
        auction.withdrawBond(1_000e6);
        vm.stopPrank();
        assertEq(auction.solverBond(solver), MIN_BOND);
    }

    // 25
    function test_setSolver_active_reverts() public {
        _openAuction();
        vm.expectRevert(BidlineAuction.ActiveAuctions.selector);
        auction.setSolver(bidder1);
    }

    // 26
    function test_bid_fromContract_allowed() public {
        uint256 id = _openAuction();
        usdc.mint(address(this), 3_000e6);
        usdc.approve(address(auction), type(uint256).max);
        auction.bid(id, 2_400e6, bidder1);
        assertEq(auction.getAuction(id).highestBidder, address(this));

        _bid(id, bidder2, 2_500e6);
        auction.withdrawRefund();
        assertEq(usdc.balanceOf(address(this)), 3_000e6);
    }

    // 27
    function test_reserveMath() public {
        assertEq(BidlineAuction(payable(address(auction))).computeAuctionId(BASE, address(market), 1), market.auctionId(1));
        uint256 id = _openAuction();
        assertEq(auction.getAuction(id).reservePrice, RESERVE);
    }

    // 28
    function test_previewSplit() public {
        uint256 id = _openAuction();
        (uint256 fee, uint256 surplus) = auction.previewSplit(id, 2_600e6);
        assertEq(fee, 13e6);
        assertEq(surplus, 277e6);
        (uint256 fee2, uint256 surplus2) = auction.previewSplit(id, RESERVE);
        assertEq(fee2, 11_608_041);
        assertEq(surplus2, 0);
    }

    // 29
    function test_bid_contractRecipient_reverts() public {
        uint256 id = _openAuction();
        vm.prank(bidder1);
        vm.expectRevert(BidlineAuction.InvalidRecipient.selector);
        auction.bid(id, 2_600e6, address(market));
    }

    // 30
    function test_antiSnipe_extendsThreeTimes() public {
        uint256 id = _openAuction();
        uint64 deadline = auction.getAuction(id).deadline;

        vm.warp(deadline - 10);
        _bid(id, bidder1, 2_400e6);
        assertEq(auction.getAuction(id).deadline, deadline + 30);
        assertEq(auction.getAuction(id).extensions, 1);

        deadline = auction.getAuction(id).deadline;
        vm.warp(deadline - 10);
        _bid(id, bidder2, 2_500e6);
        assertEq(auction.getAuction(id).extensions, 2);

        deadline = auction.getAuction(id).deadline;
        vm.warp(deadline - 10);
        _bid(id, bidder3, 2_600e6);
        assertEq(auction.getAuction(id).extensions, 3);

        deadline = auction.getAuction(id).deadline;
        vm.warp(deadline - 10);
        _bid(id, bidder1, 2_700e6);
        assertEq(auction.getAuction(id).extensions, 3);
        assertEq(auction.getAuction(id).deadline, deadline);
    }

    // 31
    function test_setTreasury_contract_reverts() public {
        vm.expectRevert(BidlineAuction.InvalidRecipient.selector);
        auction.setTreasury(address(market));
    }

    // 32
    function test_configure_contractSolver_reverts() public {
        BidlineAuction fresh = new BidlineAuction(address(this), address(proxy), address(reactive), address(usdc));
        vm.expectRevert(BidlineAuction.InvalidRecipient.selector);
        fresh.configure(address(market), BASE, address(market), treasury, FEE_BPS, MIN_BOND, uint64(DURATION), uint64(SETTLE_TIMEOUT));
    }

    // 33
    function test_setSolver_contract_reverts() public {
        vm.expectRevert(BidlineAuction.InvalidRecipient.selector);
        auction.setSolver(address(market));
    }

    // 34
    function test_open_durationMismatch_reverts() public {
        _pending();
        uint256 id = market.auctionId(1);
        vm.expectRevert(BidlineAuction.BadDuration.selector);
        _openWith(1, borrower, DEBT, PENALTY, DROP_PRICE, address(weth), address(usdc), borrower, 59);
    }

    // 35
    function test_setTreasury_activeAuction_reverts() public {
        _openAuction();
        vm.expectRevert(BidlineAuction.ActiveAuctions.selector);
        auction.setTreasury(bidder1);
    }

    // 36
    function test_registerSolver_belowMin_reverts() public {
        BidlineAuction fresh = new BidlineAuction(address(this), address(proxy), address(reactive), address(usdc));
        fresh.configure(address(market), BASE, solver, treasury, FEE_BPS, 6_000e6, uint64(DURATION), uint64(SETTLE_TIMEOUT));
        vm.startPrank(solver);
        usdc.approve(address(fresh), type(uint256).max);
        vm.expectRevert(BidlineAuction.BondTooLow.selector);
        fresh.registerSolver(5_000e6);
        vm.stopPrank();
    }
}
