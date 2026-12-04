// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";

import { BaseTest } from "./Base.t.sol";
import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";
import { MockLendingMarket } from "../src/base/MockLendingMarket.sol";
import { MockUSDC } from "../src/base/MockUSDC.sol";
import { MockWETH } from "../src/base/MockWETH.sol";
import { MockCallbackProxy } from "./mocks/MockCallbackProxy.sol";

/// @notice Stateful handler for the Bidline invariants. Every action is best-effort: invalid
///         transitions revert inside the handler and are swallowed, so the fuzzer keeps exploring.
contract AuctionHandler is Test {
    BidlineAuction public immutable auction;
    MockLendingMarket public immutable market;
    MockUSDC public immutable usdc;
    MockWETH public immutable weth;
    MockCallbackProxy public immutable proxy;

    address[] public bidders;
    uint256 public immutable auctionId;
    uint256 public constant POSITION_ID = 1;

    constructor(
        BidlineAuction auction_,
        MockLendingMarket market_,
        MockUSDC usdc_,
        MockWETH weth_,
        MockCallbackProxy proxy_,
        uint256 auctionId_,
        address[3] memory bidders_
    ) {
        auction = auction_;
        market = market_;
        usdc = usdc_;
        weth = weth_;
        proxy = proxy_;
        auctionId = auctionId_;
        bidders = bidders_;
    }

    function bidderCount() external view returns (uint256) {
        return bidders.length;
    }

    function bid(uint256 amountSeed, uint256 bidderSeed) external {
        uint256 min = auction.minNextBid(auctionId);
        if (min == 0) return;
        address bidder = bidders[bound(bidderSeed, 0, bidders.length - 1)];
        uint256 amount = bound(amountSeed, min, min + 3_000e6);
        vm.prank(bidder);
        try auction.bid(auctionId, amount, bidder) {} catch {}
    }

    function advance(uint64 seconds_) external {
        vm.warp(block.timestamp + bound(seconds_, 1, 120));
    }

    function close() external {
        try auction.close(auctionId) {} catch {}
    }

    function settleBase() external {
        BidlineAuction.Auction memory a = auction.getAuction(auctionId);
        if (a.state != BidlineAuction.AuctionState.Settled) return;
        try proxy.execute(
            address(market),
            abi.encodeWithSignature(
                "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
                address(0),
                POSITION_ID,
                auctionId,
                a.highestBidder,
                a.winnerRecipient,
                a.highestBid,
                a.solverFee,
                a.borrowerSurplus
            )
        ) {} catch {}
    }

    function confirm() external {
        try proxy.execute(
            address(auction),
            abi.encodeWithSignature(
                "confirmSettlement(address,uint256,uint256)", address(0), auctionId, POSITION_ID
            )
        ) {} catch {}
    }

    function slash() external {
        try auction.forceSlash(auctionId) {} catch {}
    }

    function withdrawRefund(uint256 bidderSeed) external {
        address bidder = bidders[bound(bidderSeed, 0, bidders.length - 1)];
        vm.prank(bidder);
        try auction.withdrawRefund() {} catch {}
    }
}

contract InvariantsTest is BaseTest {
    AuctionHandler internal handler;
    uint256 internal id;

    function setUp() public override {
        super.setUp();
        id = _openAuction();
        handler = new AuctionHandler(
            auction, market, usdc, weth, proxy, id, [bidder1, bidder2, bidder3]
        );

        bytes4[] memory selectors = new bytes4[](7);
        selectors[0] = AuctionHandler.bid.selector;
        selectors[1] = AuctionHandler.advance.selector;
        selectors[2] = AuctionHandler.close.selector;
        selectors[3] = AuctionHandler.settleBase.selector;
        selectors[4] = AuctionHandler.confirm.selector;
        selectors[5] = AuctionHandler.slash.selector;
        selectors[6] = AuctionHandler.withdrawRefund.selector;
        targetSelector(FuzzSelector({ addr: address(handler), selectors: selectors }));
        targetContract(address(handler));
    }

    /// @dev I1: every USDC unit in the auction is backed by a refund, live escrow, or bond.
    function invariant_fundConservation() public view {
        uint256 liabilities = auction.solverBond(solver);
        for (uint256 i = 0; i < handler.bidderCount(); ++i) {
            liabilities += auction.refundable(handler.bidders(i));
        }
        BidlineAuction.Auction memory a = auction.getAuction(id);
        if (a.state == BidlineAuction.AuctionState.Open || a.state == BidlineAuction.AuctionState.Settled) {
            liabilities += a.highestBid;
        }
        assertGe(usdc.balanceOf(address(auction)), liabilities);
    }

    /// @dev I2: the market pulls the vault at most once per position.
    function invariant_singleSettlement() public view {
        uint256 vaultBalance = usdc.balanceOf(address(vault));
        MockLendingMarket.Position memory p = market.getPosition(1);
        if (p.state == MockLendingMarket.PositionState.Settled) {
            assertEq(vaultBalance, 7_690e6);
            assertTrue(vault.paid(1));
        } else {
            assertEq(vaultBalance, 10_000e6);
            assertFalse(vault.paid(1));
        }
    }

    /// @dev I3: no WETH is created or destroyed outside the borrower's initial mint.
    function invariant_collateralConservation() public view {
        uint256 sum = weth.balanceOf(address(market)) + weth.balanceOf(borrower);
        for (uint256 i = 0; i < handler.bidderCount(); ++i) {
            sum += weth.balanceOf(handler.bidders(i));
        }
        assertEq(sum, weth.totalSupply());
        assertEq(sum, 10e18);
    }

    /// @dev I9: a settled bid splits exactly into debt, penalty, fee, and borrower surplus.
    function invariant_surplusConservation() public view {
        BidlineAuction.Auction memory a = auction.getAuction(id);
        if (
            a.state == BidlineAuction.AuctionState.Settled
                || a.state == BidlineAuction.AuctionState.Confirmed
        ) {
            assertEq(a.highestBid, a.debtAmount + a.penaltyAmount + a.solverFee + a.borrowerSurplus);
        }
    }
}
