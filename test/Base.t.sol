// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";
import { Vm } from "forge-std/Vm.sol";

import { MockSystem } from "./mocks/MockSystem.sol";
import { MockCallbackProxy } from "./mocks/MockCallbackProxy.sol";

import { MockWETH } from "../src/base/MockWETH.sol";
import { MockUSDC } from "../src/base/MockUSDC.sol";
import { MockOracle } from "../src/base/MockOracle.sol";
import { SolverVault } from "../src/base/SolverVault.sol";
import { MockLendingMarket } from "../src/base/MockLendingMarket.sol";
import { BidlineAuction } from "../src/unichain/BidlineAuction.sol";
import { BidlineReactive } from "../src/reactive/BidlineReactive.sol";
import { IReactive } from "@reactive/interfaces/IReactive.sol";

/// @notice Shared fixture for the three-chain system on a single EVM.
abstract contract BaseTest is Test {
    uint256 internal constant LASNA = 5_318_007;
    uint256 internal constant BASE = 84_532;
    uint256 internal constant UNICHAIN = 1_301;
    address internal constant SYSTEM = 0x8888888888888888888888888888888888888888;

    address internal owner;
    address internal borrower = makeAddr("borrower");
    address internal solver = makeAddr("solver");
    address internal treasury = makeAddr("treasury");
    address internal bidder1 = makeAddr("bidder1");
    address internal bidder2 = makeAddr("bidder2");
    address internal bidder3 = makeAddr("bidder3");

    MockSystem internal system;
    MockCallbackProxy internal proxy;
    MockWETH internal weth;
    MockUSDC internal usdc;
    MockOracle internal oracle;
    SolverVault internal vault;
    MockLendingMarket internal market;
    BidlineAuction internal auction;
    BidlineReactive internal reactive;

    uint256 internal constant INITIAL_PRICE = 3_000e6;
    uint256 internal constant DROP_PRICE = 2_700e6;
    uint256 internal constant DEBT = 2_200e6;
    uint256 internal constant PENALTY = 110e6;
    uint256 internal constant COLLATERAL = 1e18;
    uint256 internal constant FEE_BPS = 50;
    uint256 internal constant MIN_BOND = 5_000e6;
    uint256 internal constant DURATION = 60;
    uint256 internal constant SETTLE_TIMEOUT = 90;

    function setUp() public virtual {
        owner = address(this);
        vm.chainId(LASNA);
        reactive = new BidlineReactive(owner);

        MockSystem systemImpl = new MockSystem();
        vm.etch(SYSTEM, address(systemImpl).code);
        system = MockSystem(payable(SYSTEM));

        vm.chainId(BASE);
        weth = new MockWETH(owner);
        usdc = new MockUSDC(owner);
        oracle = new MockOracle(owner, INITIAL_PRICE, 3_600);
        proxy = new MockCallbackProxy(address(reactive));
        vault = new SolverVault(address(usdc), solver);

        market = new MockLendingMarket(
            owner,
            address(weth),
            address(usdc),
            address(oracle),
            address(vault),
            address(proxy),
            address(reactive),
            300,
            7_500,
            8_000,
            500
        );
        auction = new BidlineAuction(owner, address(proxy), address(reactive), address(usdc));

        vm.prank(solver);
        vault.setMarket(address(market));
        vm.prank(solver);
        vault.setMinBalance(5_000e6);

        auction.configure(
            address(market),
            BASE,
            solver,
            treasury,
            FEE_BPS,
            MIN_BOND,
            uint64(DURATION),
            uint64(SETTLE_TIMEOUT)
        );
        reactive.configure(
            address(market), address(auction), BASE, UNICHAIN, uint64(DURATION), uint64(SETTLE_TIMEOUT), 30
        );

        // Seed the market and the demo actors.
        usdc.mint(owner, 1_000_000e6);
        usdc.approve(address(market), type(uint256).max);
        market.depositLiquidity(1_000_000e6);

        usdc.mint(solver, 20_000e6);
        vm.startPrank(solver);
        usdc.approve(address(vault), type(uint256).max);
        vault.deposit(10_000e6);
        usdc.approve(address(auction), type(uint256).max);
        auction.registerSolver(MIN_BOND);
        vm.stopPrank();

        weth.mint(borrower, 10e18);
        vm.startPrank(borrower);
        weth.approve(address(market), type(uint256).max);
        usdc.approve(address(market), type(uint256).max);
        market.openPosition(COLLATERAL, DEBT, borrower);
        vm.stopPrank();

        usdc.mint(bidder1, 100_000e6);
        usdc.mint(bidder2, 100_000e6);
        usdc.mint(bidder3, 100_000e6);
        vm.prank(bidder1);
        usdc.approve(address(auction), type(uint256).max);
        vm.prank(bidder2);
        usdc.approve(address(auction), type(uint256).max);
        vm.prank(bidder3);
        usdc.approve(address(auction), type(uint256).max);
    }

    // ---------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------

    function _pending() internal {
        vm.warp(block.timestamp + 1);
        oracle.setPrice(DROP_PRICE);
        market.checkHealth(1);
    }

    function _openPayload(uint256 auctionId_) internal view returns (bytes memory) {
        return abi.encodeWithSignature(
            "openAuction(address,uint256,uint256,address,uint256,uint256,uint256,uint256,address,address,address,uint64)",
            address(0),
            auctionId_,
            1,
            borrower,
            DEBT,
            PENALTY,
            COLLATERAL,
            DROP_PRICE,
            address(weth),
            address(usdc),
            borrower,
            uint64(DURATION)
        );
    }

    function _openAuction() internal returns (uint256 id) {
        _pending();
        id = market.auctionId(1);
        proxy.execute(address(auction), _openPayload(id));
    }

    function _bid(uint256 id, address bidder, uint256 amount) internal {
        vm.prank(bidder);
        auction.bid(id, amount, bidder);
    }

    function _close(uint256 id) internal {
        vm.warp(block.timestamp + DURATION + 1);
        auction.close(id);
    }

    function _slash(uint256 id) internal {
        vm.warp(block.timestamp + SETTLE_TIMEOUT + 1);
        auction.forceSlash(id);
    }

    function _settleMarket(uint256 id) internal {
        BidlineAuction.Auction memory a = auction.getAuction(id);
        proxy.execute(
            address(market),
            abi.encodeWithSignature(
                "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
                address(0),
                1,
                id,
                a.highestBidder,
                a.winnerRecipient,
                a.highestBid,
                a.solverFee,
                a.borrowerSurplus
            )
        );
    }

    function _confirm(uint256 id) internal {
        proxy.execute(
            address(auction), abi.encodeWithSignature("confirmSettlement(address,uint256,uint256)", address(0), id, 1)
        );
    }

    function _logFromLastEvent(uint256 signature, uint256 chainId_, address contract_)
        internal
        returns (IReactive.LogRecord memory r)
    {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i = logs.length; i > 0; --i) {
            if (uint256(logs[i - 1].topics[0]) == signature) {
                Vm.Log memory l = logs[i - 1];
                r.chainId = chainId_;
                r.contractAddress = contract_;
                r.topic0 = uint256(l.topics[0]);
                if (l.topics.length > 1) r.topic1 = uint256(l.topics[1]);
                if (l.topics.length > 2) r.topic2 = uint256(l.topics[2]);
                if (l.topics.length > 3) r.topic3 = uint256(l.topics[3]);
                r.data = l.data;
                return r;
            }
        }
        revert("log not found");
    }

    function _fire(IReactive.LogRecord memory log_) internal {
        system.fire(address(reactive), log_);
    }

    function _deliverLast() internal {
        system.deliver(system.callbackCount() - 1, address(proxy));
    }
}
