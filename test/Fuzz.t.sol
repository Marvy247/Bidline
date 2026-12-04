// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { BaseTest } from "./Base.t.sol";
import { BidlineMath } from "../src/libraries/BidlineMath.sol";

contract FuzzTest is BaseTest {
    uint256 internal constant BPS = 10_000;

    /// R = ceil(S * BPS / (BPS - fee)), and reserve always covers S plus the fee on R.
    function testFuzz_reserveCoversFee(uint256 debt, uint256 penalty, uint256 feeBps) public pure {
        debt = bound(debt, 1e6, 1_000_000e6);
        penalty = bound(penalty, 1, debt);
        feeBps = bound(feeBps, 0, 1_000);

        uint256 net = debt + penalty;
        uint256 reserve = BidlineMath.reserve(net, feeBps);
        uint256 fee = BidlineMath.solverFee(reserve, feeBps);

        assertGe(reserve, net + fee);
        assertEq(reserve, net + fee);
    }

    /// The next bid is always strictly above the current bid.
    function testFuzz_minNextBidAlwaysRises(uint256 highest, uint256 incrementBps, uint256 minIncrement) public pure {
        highest = bound(highest, 1e6, 1_000_000e6);
        incrementBps = bound(incrementBps, 1, 1_000);
        minIncrement = bound(minIncrement, 1, 1_000e6);

        uint256 next = BidlineMath.minNextBid(highest, incrementBps, minIncrement);
        assertGt(next, highest);
        assertLe(next, highest + highest / 10 + 1_000e6);
    }

    /// Health factor is below 1 exactly when the risk-adjusted value is below the debt.
    function testFuzz_healthFactorThreshold(uint256 collateral, uint256 price, uint256 debt) public pure {
        collateral = bound(collateral, 1, 1_000_000e18);
        price = bound(price, 1, 10_000e6);
        debt = bound(debt, 1, 10_000_000e6);
        uint256 thresholdBps = 8_000;

        uint256 collateralValue = collateral * price / 1e18;
        uint256 hf = BidlineMath.healthFactor(collateralValue, thresholdBps, debt);
        uint256 riskAdjusted = collateralValue * thresholdBps / BPS;

        assertEq(hf < 1e18, riskAdjusted < debt);
    }

    /// Anti-snipe extensions are bounded by MAX_EXTENSIONS and never exceed 90 seconds total.
    function testFuzz_antiSnipeBounded(uint8 bids) public {
        uint256 id = _openAuction();
        uint64 originalDeadline = auction.getAuction(id).deadline;
        uint8 n = uint8(bound(bids, 0, 5));

        for (uint256 i = 0; i < n; ++i) {
            vm.warp(uint256(auction.getAuction(id).deadline) - 10);
            uint256 amount = auction.minNextBid(id);
            vm.prank(bidder1);
            try auction.bid(id, amount, bidder1) {} catch {
                break;
            }
        }

        assertLe(auction.getAuction(id).extensions, 3);
        assertLe(auction.getAuction(id).deadline, originalDeadline + 90);
        assertGe(auction.getAuction(id).deadline, originalDeadline);
    }

    /// Fee + surplus + debt + penalty reconstructs the winning bid exactly.
    function testFuzz_splitReconciles(uint256 bid) public {
        uint256 id = _openAuction();
        uint256 reserve = auction.getAuction(id).reservePrice;
        bid = bound(bid, reserve, 1_000_000e6);

        (uint256 fee, uint256 surplus) = auction.previewSplit(id, bid);
        assertEq(fee + surplus + DEBT + PENALTY, bid);
        assertLe(fee, bid * FEE_BPS / BPS + 1);
    }
}
