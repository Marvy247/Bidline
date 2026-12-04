// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { BaseTest } from "./Base.t.sol";
import { MockLendingMarket } from "../src/base/MockLendingMarket.sol";
import { MockERC20 } from "../src/base/MockERC20.sol";
import { MockOracle } from "../src/base/MockOracle.sol";

contract MarketTest is BaseTest {
    function test_openPosition_transfers() public view {
        assertEq(weth.balanceOf(address(market)), COLLATERAL);
        assertEq(usdc.balanceOf(borrower), DEBT);
        MockLendingMarket.Position memory p = market.getPosition(1);
        assertEq(p.borrower, borrower);
        assertEq(p.collateralAmount, COLLATERAL);
        assertEq(p.debtAmount, DEBT);
        assertEq(uint8(p.state), uint8(MockLendingMarket.PositionState.Healthy));
    }

    function test_openPosition_aboveLTV_reverts() public {
        weth.mint(address(this), 1e18);
        weth.approve(address(market), type(uint256).max);
        vm.expectRevert(MockLendingMarket.AboveMaxLTV.selector);
        market.openPosition(1e18, 2_251e6, borrower);
    }

    function test_openPosition_zeroRecipient_reverts() public {
        weth.mint(address(this), 1e18);
        weth.approve(address(market), type(uint256).max);
        vm.expectRevert(MockLendingMarket.ZeroAddress.selector);
        market.openPosition(1e18, 1_000e6, address(0));
    }

    function test_openPosition_contractRecipient_reverts() public {
        weth.mint(address(this), 1e18);
        weth.approve(address(market), type(uint256).max);
        vm.expectRevert(MockLendingMarket.InvalidRecipient.selector);
        market.openPosition(1e18, 1_000e6, address(market));
    }

    function test_repay_reducesDebt() public {
        vm.startPrank(borrower);
        usdc.approve(address(market), type(uint256).max);
        market.repay(1, 200e6);
        vm.stopPrank();
        assertEq(market.getPosition(1).debtAmount, 2_000e6);
        assertEq(usdc.balanceOf(borrower), 2_000e6);
    }

    function test_repay_pending_reverts() public {
        _pending();
        vm.prank(borrower);
        vm.expectRevert(MockLendingMarket.InvalidState.selector);
        market.repay(1, 1e6);
    }

    function test_addCollateral() public {
        weth.mint(borrower, 0.5e18);
        vm.startPrank(borrower);
        weth.approve(address(market), type(uint256).max);
        market.addCollateral(1, 0.5e18);
        vm.stopPrank();
        assertEq(market.getPosition(1).collateralAmount, 1.5e18);
    }

    function test_withdrawCollateral_healthCheck() public {
        vm.prank(borrower);
        vm.expectRevert(MockLendingMarket.AboveMaxLTV.selector);
        market.withdrawCollateral(1, 0.3e18);
    }

    function test_checkHealth_healthy_reverts() public {
        vm.expectRevert(MockLendingMarket.HealthyPosition.selector);
        market.checkHealth(1);
    }

    function test_checkHealth_freezesTerms() public {
        _pending();
        MockLendingMarket.Position memory p = market.getPosition(1);
        assertEq(p.auctionDebt, DEBT);
        assertEq(p.auctionPenalty, PENALTY);
        assertEq(p.auctionCollateral, COLLATERAL);
        assertEq(p.auctionCollateralValue, 2_700e6);
        assertEq(p.pendingGracePeriod, 300);
        assertEq(uint8(p.state), uint8(MockLendingMarket.PositionState.Pending));
    }

    function test_checkHealth_staleOracle_reverts() public {
        vm.warp(block.timestamp + 3_601);
        vm.expectRevert(MockLendingMarket.StalePrice.selector);
        market.checkHealth(1);
    }

    function test_settleAuction_pullsVault() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        uint256 before = usdc.balanceOf(address(market));
        _settleMarket(id);

        assertEq(usdc.balanceOf(address(vault)), 7_690e6);
        assertEq(usdc.balanceOf(address(market)), before + 2_310e6);
        assertEq(market.reserve(), PENALTY);
        assertEq(weth.balanceOf(bidder1), COLLATERAL);
        MockLendingMarket.Position memory p = market.getPosition(1);
        assertEq(uint8(p.state), uint8(MockLendingMarket.PositionState.Settled));
        assertEq(p.debtAmount, 0);
    }

    function test_settleAuction_badSplit_reverts() public {
        uint256 id = _openAuction();
        _bid(id, bidder1, 2_600e6);
        _close(id);
        bytes memory payload = abi.encodeWithSignature(
            "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
            address(0),
            1,
            id,
            bidder1,
            bidder1,
            2_600e6,
            12e6,
            277e6
        );
        vm.expectRevert(MockLendingMarket.BadSplit.selector);
        proxy.execute(address(market), payload);
    }

    function test_settleAuction_wrongId_reverts() public {
        _pending();
        bytes memory payload = abi.encodeWithSignature(
            "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
            address(0),
            1,
            123,
            bidder1,
            bidder1,
            2_600e6,
            13e6,
            277e6
        );
        vm.expectRevert(MockLendingMarket.BadAuctionId.selector);
        proxy.execute(address(market), payload);
    }

    function test_settleAuction_healthy_noop() public {
        bytes memory payload = abi.encodeWithSignature(
            "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
            address(0),
            1,
            market.auctionId(1),
            bidder1,
            bidder1,
            2_600e6,
            13e6,
            277e6
        );
        proxy.execute(address(market), payload);
        assertEq(uint8(market.getPosition(1).state), uint8(MockLendingMarket.PositionState.Healthy));
    }

    function test_settleAuction_contractRecipient_reverts() public {
        uint256 id = _openAuction();
        bytes memory payload = abi.encodeWithSignature(
            "settleAuction(address,uint256,uint256,address,address,uint256,uint256,uint256)",
            address(0),
            1,
            id,
            bidder1,
            address(market),
            2_600e6,
            13e6,
            277e6
        );
        vm.expectRevert(MockLendingMarket.InvalidRecipient.selector);
        proxy.execute(address(market), payload);
    }

    function test_fallbackLiquidate_onlyUnlocks() public {
        uint256 id = _openAuction();
        uint256 before = usdc.balanceOf(address(market));
        proxy.execute(
            address(market),
            abi.encodeWithSignature("fallbackLiquidate(address,uint256,uint256)", address(0), 1, id)
        );
        MockLendingMarket.Position memory p = market.getPosition(1);
        assertEq(uint8(p.state), uint8(MockLendingMarket.PositionState.Fallback));
        assertEq(usdc.balanceOf(address(market)), before);
        assertEq(weth.balanceOf(address(market)), COLLATERAL);
    }

    function test_liquidate_beforeGrace_reverts() public {
        _pending();
        vm.expectRevert(MockLendingMarket.NotLiquidatable.selector);
        market.liquidate(1);
    }

    function test_liquidate_afterGrace() public {
        _pending();
        usdc.mint(address(this), 2_310e6);
        usdc.approve(address(market), type(uint256).max);
        vm.warp(block.timestamp + 301);
        market.liquidate(1);

        assertEq(weth.balanceOf(address(this)), COLLATERAL);
        assertEq(usdc.balanceOf(address(this)), 0);
        assertEq(market.reserve(), PENALTY);
        assertEq(uint8(market.getPosition(1).state), uint8(MockLendingMarket.PositionState.Liquidated));
    }

    function test_liquidate_fallback_immediately() public {
        uint256 id = _openAuction();
        proxy.execute(
            address(market),
            abi.encodeWithSignature("fallbackLiquidate(address,uint256,uint256)", address(0), 1, id)
        );
        usdc.mint(address(this), 2_310e6);
        usdc.approve(address(market), type(uint256).max);
        market.liquidate(1);
        assertEq(weth.balanceOf(address(this)), COLLATERAL);
    }

    function test_withdrawReserve_capped() public {
        _pending();
        usdc.mint(address(this), 2_310e6);
        usdc.approve(address(market), type(uint256).max);
        vm.warp(block.timestamp + 301);
        market.liquidate(1);

        uint256 before = usdc.balanceOf(owner);
        market.withdrawReserve(owner, PENALTY);
        assertEq(usdc.balanceOf(owner), before + PENALTY);
        vm.expectRevert(MockLendingMarket.InvalidAmount.selector);
        market.withdrawReserve(owner, 1);
    }

    function test_rescueToken_guards() public {
        vm.expectRevert(MockLendingMarket.CannotRescue.selector);
        market.rescueToken(address(weth), owner, 1);

        MockERC20 other = new MockERC20("Other", "OTH", 18, address(this));
        other.mint(address(market), 5e18);
        market.rescueToken(address(other), owner, 5e18);
        assertEq(other.balanceOf(owner), 5e18);
    }

    function test_setRiskParams_guards() public {
        vm.expectRevert(MockLendingMarket.RiskParams.selector);
        market.setRiskParams(8_000, 7_000, 500);
        market.setRiskParams(7_000, 8_000, 400);
        assertEq(market.maxLTVBps(), 7_000);
    }
}
