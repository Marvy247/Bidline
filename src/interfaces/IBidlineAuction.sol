// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

interface IBidlineAuction {
    struct AuctionView {
        uint256 auctionId;
        uint256 positionId;
        address market;
        address borrower;
        address collateralAsset;
        address debtAsset;
        address borrowerRecipient;
        address solver;
        uint256 debtAmount;
        uint256 penaltyAmount;
        uint256 feeBps;
        uint256 collateralAmount;
        uint256 collateralValue;
        uint256 reservePrice;
        uint256 highestBid;
        address highestBidder;
        address winnerRecipient;
        uint256 solverFee;
        uint256 borrowerSurplus;
        uint64 deadline;
        uint64 settledAt;
        uint64 settlementTimeout;
        uint8 extensions;
        uint8 state;
    }

    function auctions(uint256 auctionId) external view returns (AuctionView memory);
    function minNextBid(uint256 auctionId) external view returns (uint256);
    function previewSplit(uint256 auctionId, uint256 bid) external view returns (uint256 fee, uint256 surplus);
    function isExpired(uint256 auctionId) external view returns (bool);
    function canSlash(uint256 auctionId) external view returns (bool);
}
