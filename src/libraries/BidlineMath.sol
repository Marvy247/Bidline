// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";

/// @title BidlineMath
/// @notice Pure auction and health math shared by the contracts and tests.
library BidlineMath {
    uint256 internal constant BPS = 10_000;

    /// @notice Reserve that leaves enough room to pay the solver fee out of the winning bid.
    /// @dev R = ceil((debt + penalty) * BPS / (BPS - feeBps)).
    function reserve(uint256 debtPlusPenalty, uint256 feeBps) internal pure returns (uint256) {
        if (feeBps == 0) return debtPlusPenalty;
        return Math.mulDiv(debtPlusPenalty, BPS, BPS - feeBps, Math.Rounding.Ceil);
    }

    /// @notice Solver fee charged on the winning bid, rounded up in the protocol's favour.
    function solverFee(uint256 bid, uint256 feeBps) internal pure returns (uint256) {
        if (feeBps == 0) return 0;
        return Math.mulDiv(bid, feeBps, BPS, Math.Rounding.Ceil);
    }

    /// @notice Borrower surplus after debt, penalty, and fee are carved out.
    function surplus(uint256 bid, uint256 debt, uint256 penalty, uint256 feeAmount) internal pure returns (uint256) {
        uint256 floor = debt + penalty + feeAmount;
        return bid > floor ? bid - floor : 0;
    }

    /// @notice Minimum next bid: max(1 USDC, 1% of the current bid).
    function minNextBid(uint256 highestBid, uint256 incrementBps, uint256 minIncrement)
        internal
        pure
        returns (uint256)
    {
        if (highestBid == 0) return 0;
        uint256 increment = Math.max(minIncrement, Math.mulDiv(highestBid, incrementBps, BPS));
        return highestBid + increment;
    }

    /// @notice Health factor with 1e18 = 1.0.
    function healthFactor(uint256 collateralValue_, uint256 liquidationThresholdBps, uint256 debt)
        internal
        pure
        returns (uint256)
    {
        if (debt == 0) return type(uint256).max;
        uint256 riskAdjusted = Math.mulDiv(collateralValue_, liquidationThresholdBps, BPS);
        return Math.mulDiv(riskAdjusted, 1e18, debt);
    }
}
