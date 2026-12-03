// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PoolManager} from "v4-core/src/PoolManager.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta, BalanceDeltaLibrary} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {V4Quoter} from "v4-periphery/src/lens/V4Quoter.sol";
import {IV4Quoter} from "v4-periphery/src/interfaces/IV4Quoter.sol";

import {CapGuardHook} from "../src/CapGuardHook.sol";
import {MandateRegistry} from "../src/MandateRegistry.sol";
import {AgentVault} from "../src/AgentVault.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {PoolSeeder} from "../src/PoolSeeder.sol";

/// @notice Minimal swap router that does NOT implement msgSender().
contract UntrustedRouter is IUnlockCallback {
    using BalanceDeltaLibrary for BalanceDelta;

    IPoolManager public immutable poolManager;

    constructor(IPoolManager _pm) {
        poolManager = _pm;
    }

    function swap(PoolKey calldata key, SwapParams calldata params) external returns (BalanceDelta) {
        return abi.decode(poolManager.unlock(abi.encode(msg.sender, key, params)), (BalanceDelta));
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        (address user, PoolKey memory key, SwapParams memory params) =
            abi.decode(data, (address, PoolKey, SwapParams));
        BalanceDelta delta = poolManager.swap(key, params, "");
        _settle(user, key.currency0, delta.amount0());
        _settle(user, key.currency1, delta.amount1());
        return abi.encode(delta);
    }

    function _settle(address user, Currency currency, int128 amount) internal {
        if (amount < 0) {
            poolManager.sync(currency);
            MockERC20(Currency.unwrap(currency)).transferFrom(user, address(poolManager), uint256(uint128(-amount)));
            poolManager.settle();
        } else if (amount > 0) {
            poolManager.take(currency, user, uint256(uint128(amount)));
        }
    }
}

/// @notice Router that reports a fixed agent via msgSender(), standing in
/// for the Universal Router path.
contract TrustedTestRouter is UntrustedRouter {
    address public reportedAgent;

    constructor(IPoolManager _pm) UntrustedRouter(_pm) {}

    function setReportedAgent(address agent) external {
        reportedAgent = agent;
    }

    function msgSender() external view returns (address) {
        return reportedAgent;
    }
}

contract CapGuardHookTest is Test {
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;

    uint256 internal constant USDC = 1e6; // 1 mUSDC (6 decimals) = $1 of demo numeraire
    uint256 internal constant TOK = 1e18;

    PoolManager internal manager;
    MandateRegistry internal registry;
    CapGuardHook internal hook;
    AgentVault internal vault;
    PoolSeeder internal seeder;
    MockERC20 internal usdc;
    MockERC20 internal tok;
    V4Quoter internal quoter;
    UntrustedRouter internal untrustedRouter;
    TrustedTestRouter internal trustedRouter;

    address internal owner = address(0x0A11CE);
    address internal agent = address(0xA6E17);
    address internal agent2 = address(0xA6E18);

    PoolKey internal key;
    PoolId internal poolId;
    bool internal usdcIs0;

    function setUp() public {
        manager = new PoolManager(address(this));
        registry = new MandateRegistry(owner, 1 hours);

        uint160 flags = uint160(Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG);
        address hookAddress = address(uint160(0x4444 << 144) | flags);
        deployCodeTo("CapGuardHook.sol", abi.encode(IPoolManager(address(manager)), registry, owner), hookAddress);
        hook = CapGuardHook(hookAddress);

        vm.prank(owner);
        registry.setHook(address(hook));

        vault = new AgentVault(IPoolManager(address(manager)), registry, address(hook), owner);
        seeder = new PoolSeeder(IPoolManager(address(manager)));
        quoter = new V4Quoter(IPoolManager(address(manager)));
        untrustedRouter = new UntrustedRouter(IPoolManager(address(manager)));
        trustedRouter = new TrustedTestRouter(IPoolManager(address(manager)));

        usdc = new MockERC20("Mock USDC", "mUSDC", 6);
        tok = new MockERC20("Mock Token", "mTOK", 18);
        usdcIs0 = address(usdc) < address(tok);
        (Currency c0, Currency c1) =
            usdcIs0 ? (Currency.wrap(address(usdc)), Currency.wrap(address(tok))) : (Currency.wrap(address(tok)), Currency.wrap(address(usdc)));

        key = PoolKey({currency0: c0, currency1: c1, fee: 3000, tickSpacing: 60, hooks: hook});
        poolId = key.toId();
        manager.initialize(key, _sqrtPrice1to1());

        _seed(key, 1e21);

        vm.startPrank(owner);
        hook.setRouterTrust(address(vault), true);
        hook.setQuoterTrust(address(quoter), true);
        vault.setAgentAuthorization(agent, true);
        vault.setAgentAuthorization(agent2, true);
        vm.stopPrank();

        _configureMandate(agent, 100 * USDC, 250 * USDC, 0, 500);
        _fundVault(agent, 10_000 * USDC, 10_000 * TOK);
    }

    // -------------------------------------------------------------- helpers

    function _sqrtPrice1to1() internal view returns (uint160) {
        // 1 mUSDC (1e6 raw) = 1 mTOK (1e18 raw).
        if (usdcIs0) return uint160(1e6 * (uint256(1) << 96)); // price = 1e12
        return uint160((uint256(1) << 96) / 1e6); // price = 1e-12
    }

    function _seed(PoolKey memory k, int256 liquidity) internal {
        usdc.mint(address(this), 1e15 * USDC);
        tok.mint(address(this), 1e15 * TOK);
        usdc.approve(address(seeder), type(uint256).max);
        tok.approve(address(seeder), type(uint256).max);
        (int24 lo, int24 hi) = usdcIs0 ? (int24(240000), int24(312000)) : (int24(-312000), int24(-240000));
        seeder.addLiquidity(k, lo, hi, liquidity);
    }

    function _configureMandate(address who, uint256 perTrade, uint256 daily, uint32 cooldown, uint16 slippageBps)
        internal
    {
        vm.startPrank(owner);
        registry.setMandate(who, 0, cooldown, slippageBps);
        registry.setCaps(who, Currency.wrap(address(usdc)), perTrade, daily);
        registry.setCaps(who, Currency.wrap(address(tok)), perTrade * 1e12, daily * 1e12);
        registry.setPoolAllowed(who, poolId, true);
        registry.setCurrencyAllowed(who, Currency.wrap(address(usdc)), true);
        registry.setCurrencyAllowed(who, Currency.wrap(address(tok)), true);
        vm.stopPrank();
    }

    function _fundVault(address who, uint256 usdcAmount, uint256 tokAmount) internal {
        usdc.mint(address(this), usdcAmount);
        tok.mint(address(this), tokAmount);
        usdc.approve(address(vault), usdcAmount);
        tok.approve(address(vault), tokAmount);
        vault.deposit(who, Currency.wrap(address(usdc)), usdcAmount);
        vault.deposit(who, Currency.wrap(address(tok)), tokAmount);
    }

    function _exactInUsdc(uint256 amount) internal view returns (SwapParams memory) {
        return SwapParams({
            zeroForOne: usdcIs0,
            amountSpecified: -int256(amount),
            sqrtPriceLimitX96: usdcIs0 ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
        });
    }

    function _exactOutTok(uint256 amount) internal view returns (SwapParams memory) {
        return SwapParams({
            zeroForOne: usdcIs0,
            amountSpecified: int256(amount),
            sqrtPriceLimitX96: usdcIs0 ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
        });
    }

    function _swapAs(address who, SwapParams memory params) internal returns (bool) {
        AgentVault.SwapRequest[] memory reqs = new AgentVault.SwapRequest[](1);
        reqs[0] = AgentVault.SwapRequest({key: key, params: params});
        vm.prank(who);
        bool[] memory ok = vault.executeSwaps(reqs);
        return ok[0];
    }

    function _spentUsdc(address who) internal view returns (uint256) {
        return registry.spentToday(who, Currency.wrap(address(usdc)));
    }

    // ---------------------------------------------------------------- tests

    function test_underCapExactIn_passesAndRecordsSpend() public {
        uint256 balBefore = vault.balances(agent, Currency.wrap(address(tok)));
        assertTrue(_swapAs(agent, _exactInUsdc(50 * USDC)));
        assertEq(_spentUsdc(agent), 50 * USDC);
        assertGt(vault.balances(agent, Currency.wrap(address(tok))), balBefore);
    }

    function test_overCapExactIn_refusedPerTradeCap() public {
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent,
            poolId,
            CapGuardHook.PerTradeCapExceeded.selector,
            -int256(500 * USDC),
            registry.mandateHash(agent, Currency.wrap(address(usdc)))
        );
        assertFalse(_swapAs(agent, _exactInUsdc(500 * USDC)));
        assertEq(_spentUsdc(agent), 0);
        assertEq(vault.balances(agent, Currency.wrap(address(usdc))), 10_000 * USDC);
    }

    function test_dailyCapCrossing_refusedEarlierSwapsStand() public {
        _configureMandate(agent, 100 * USDC, 150 * USDC, 0, 500);
        assertTrue(_swapAs(agent, _exactInUsdc(100 * USDC)));
        assertFalse(_swapAs(agent, _exactInUsdc(100 * USDC))); // projected 200 > 150
        assertTrue(_swapAs(agent, _exactInUsdc(50 * USDC))); // exactly at cap
        assertFalse(_swapAs(agent, _exactInUsdc(1 * USDC)));
        assertEq(_spentUsdc(agent), 150 * USDC);
    }

    function test_exactOutputOverCap_refusedInAfterSwap() public {
        // Per-trade cap 50 USDC; asking for 100 TOK out costs ~100 USDC.
        // beforeSwap cannot know the spend; afterSwap must refuse on the
        // realized amount and unwind.
        _configureMandate(agent, 50 * USDC, 250 * USDC, 0, 500);
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent,
            poolId,
            CapGuardHook.PerTradeCapExceeded.selector,
            int256(100 * TOK),
            registry.mandateHash(agent, Currency.wrap(address(usdc)))
        );
        assertFalse(_swapAs(agent, _exactOutTok(100 * TOK)));
        assertEq(_spentUsdc(agent), 0);
    }

    function test_exactOutputUnderCap_passes() public {
        assertTrue(_swapAs(agent, _exactOutTok(10 * TOK)));
        uint256 spent = _spentUsdc(agent);
        assertGt(spent, 9 * USDC);
        assertLt(spent, 11 * USDC);
    }

    function test_partialFill_accountsRealizedOnly() public {
        (uint160 sqrtPrice,,,) = IPoolManager(address(manager)).getSlot0(poolId);
        // Price limit ~1e-8 relative past spot: at this pool's depth a full
        // 100 USDC fill moves price ~1e-7 relative, so the limit binds and
        // only part of the input is consumed.
        uint256 delta = uint256(sqrtPrice) / 100_000_000;
        uint160 limit = usdcIs0 ? uint160(uint256(sqrtPrice) - delta) : uint160(uint256(sqrtPrice) + delta);
        SwapParams memory params = _exactInUsdc(100 * USDC);
        params.sqrtPriceLimitX96 = limit;
        assertTrue(_swapAs(agent, params));
        uint256 spent = _spentUsdc(agent);
        assertGt(spent, 0);
        assertLt(spent, 100 * USDC);
        // Vault balance fell by exactly the realized spend.
        assertEq(vault.balances(agent, Currency.wrap(address(usdc))), 10_000 * USDC - spent);
    }

    function test_splitDrain_sameBatchDailyCapStops() public {
        AgentVault.SwapRequest[] memory reqs = new AgentVault.SwapRequest[](5);
        for (uint256 i = 0; i < 5; i++) {
            reqs[i] = AgentVault.SwapRequest({key: key, params: _exactInUsdc(100 * USDC)});
        }
        vm.prank(agent);
        bool[] memory ok = vault.executeSwaps(reqs);
        assertTrue(ok[0]);
        assertTrue(ok[1]);
        assertFalse(ok[2]); // daily cap 250 reached
        assertFalse(ok[3]);
        assertFalse(ok[4]);
        assertEq(_spentUsdc(agent), 200 * USDC);
        assertTrue(_swapAs(agent, _exactInUsdc(50 * USDC)));
        assertEq(_spentUsdc(agent), 250 * USDC);
    }

    function test_dayRollover_resetsDaily() public {
        assertTrue(_swapAs(agent, _exactInUsdc(100 * USDC)));
        assertTrue(_swapAs(agent, _exactInUsdc(100 * USDC)));
        assertTrue(_swapAs(agent, _exactInUsdc(50 * USDC)));
        assertFalse(_swapAs(agent, _exactInUsdc(1 * USDC)));
        vm.warp(block.timestamp + 86400);
        assertEq(_spentUsdc(agent), 0);
        assertTrue(_swapAs(agent, _exactInUsdc(100 * USDC)));
    }

    function test_untrustedRouter_reverts() public {
        usdc.mint(address(this), 100 * USDC);
        usdc.approve(address(untrustedRouter), type(uint256).max);
        vm.expectRevert();
        untrustedRouter.swap(key, _exactInUsdc(10 * USDC));
    }

    function test_trustedRouter_reportsAgent() public {
        vm.prank(owner);
        hook.setRouterTrust(address(trustedRouter), true);
        trustedRouter.setReportedAgent(agent);
        usdc.mint(address(this), 100 * USDC);
        usdc.approve(address(trustedRouter), type(uint256).max);
        trustedRouter.swap(key, _exactInUsdc(10 * USDC));
        assertEq(_spentUsdc(agent), 10 * USDC);
    }

    function test_directHookCall_reverts() public {
        vm.expectRevert();
        hook.beforeSwap(address(this), key, _exactInUsdc(1 * USDC), "");
    }

    function test_secondAgentUnaffected() public {
        _configureMandate(agent2, 100 * USDC, 250 * USDC, 0, 500);
        _fundVault(agent2, 1_000 * USDC, 1_000 * TOK);
        assertTrue(_swapAs(agent, _exactInUsdc(100 * USDC)));
        assertTrue(_swapAs(agent, _exactInUsdc(100 * USDC)));
        assertTrue(_swapAs(agent, _exactInUsdc(50 * USDC)));
        assertFalse(_swapAs(agent, _exactInUsdc(1 * USDC))); // agent at daily cap
        assertTrue(_swapAs(agent2, _exactInUsdc(100 * USDC))); // agent2 untouched
        assertEq(_spentUsdc(agent2), 100 * USDC);
    }

    function test_pauseBlocks_andAgentCannotUnpause() public {
        vm.prank(agent);
        registry.setPaused(agent, true);
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent,
            poolId,
            CapGuardHook.MandatePaused.selector,
            -int256(10 * USDC),
            registry.mandateHash(agent, Currency.wrap(address(usdc)))
        );
        assertFalse(_swapAs(agent, _exactInUsdc(10 * USDC)));

        vm.prank(agent);
        vm.expectRevert(MandateRegistry.NotOwner.selector);
        registry.setPaused(agent, false);

        vm.prank(owner);
        registry.setPaused(agent, false);
        assertTrue(_swapAs(agent, _exactInUsdc(10 * USDC)));
    }

    function test_quoterDoesNotConsumeQuota() public {
        (uint256 amountOut,) = quoter.quoteExactInputSingle(
            IV4Quoter.QuoteExactSingleParams({poolKey: key, zeroForOne: usdcIs0, exactAmount: uint128(10 * USDC), hookData: ""})
        );
        assertGt(amountOut, 0);
        assertEq(_spentUsdc(agent), 0);
    }

    function test_untrustedQuoter_quoteReverts() public {
        vm.prank(owner);
        hook.setQuoterTrust(address(quoter), false);
        vm.expectRevert();
        quoter.quoteExactInputSingle(
            IV4Quoter.QuoteExactSingleParams({poolKey: key, zeroForOne: usdcIs0, exactAmount: uint128(10 * USDC), hookData: ""})
        );
    }

    function test_cooldownBlocks() public {
        _configureMandate(agent, 100 * USDC, 250 * USDC, 3600, 500);
        assertTrue(_swapAs(agent, _exactInUsdc(10 * USDC)));
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent,
            poolId,
            CapGuardHook.CooldownActive.selector,
            -int256(10 * USDC),
            registry.mandateHash(agent, Currency.wrap(address(usdc)))
        );
        assertFalse(_swapAs(agent, _exactInUsdc(10 * USDC)));
        vm.warp(block.timestamp + 3601);
        assertTrue(_swapAs(agent, _exactInUsdc(10 * USDC)));
    }

    function test_poolNotAllowed() public {
        PoolKey memory key2 = PoolKey({
            currency0: key.currency0,
            currency1: key.currency1,
            fee: 500,
            tickSpacing: 10,
            hooks: hook
        });
        manager.initialize(key2, _sqrtPrice1to1());
        _seed(key2, 1e21);
        AgentVault.SwapRequest[] memory reqs = new AgentVault.SwapRequest[](1);
        reqs[0] = AgentVault.SwapRequest({key: key2, params: _exactInUsdc(10 * USDC)});
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent,
            key2.toId(),
            CapGuardHook.PoolNotAllowed.selector,
            -int256(10 * USDC),
            registry.mandateHash(agent, Currency.wrap(address(usdc)))
        );
        vm.prank(agent);
        bool[] memory ok = vault.executeSwaps(reqs);
        assertFalse(ok[0]);
    }

    function test_currencyNotAllowed() public {
        vm.prank(owner);
        registry.setCurrencyAllowed(agent, Currency.wrap(address(tok)), false);
        assertFalse(_swapAs(agent, _exactInUsdc(10 * USDC)));
    }

    function test_expiredMandate() public {
        vm.prank(owner);
        registry.setMandate(agent, uint64(block.timestamp + 100), 0, 500);
        assertTrue(_swapAs(agent, _exactInUsdc(10 * USDC)));
        vm.warp(block.timestamp + 101);
        assertFalse(_swapAs(agent, _exactInUsdc(10 * USDC)));
    }

    function test_unconfiguredAgent_failClosed() public {
        // agent2 is vault-authorized but has no mandate configured.
        _fundVault(agent2, 1_000 * USDC, 1_000 * TOK);
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent2,
            poolId,
            CapGuardHook.MandateNotConfigured.selector,
            -int256(10 * USDC),
            registry.mandateHash(agent2, Currency.wrap(address(usdc)))
        );
        assertFalse(_swapAs(agent2, _exactInUsdc(10 * USDC)));
    }

    function test_agentCanTightenNotLoosen() public {
        Currency usdcCur = Currency.wrap(address(usdc));
        vm.prank(agent);
        registry.setCaps(agent, usdcCur, 50 * USDC, 100 * USDC); // tighten: ok
        (uint256 perTrade,) = registry.capsOf(agent, usdcCur);
        assertEq(perTrade, 50 * USDC);

        vm.prank(agent);
        vm.expectRevert(MandateRegistry.RaiseMustBeTimelocked.selector);
        registry.setCaps(agent, usdcCur, 60 * USDC, 100 * USDC);

        // Owner raise must wait out the timelock.
        vm.prank(owner);
        registry.proposeCapRaise(agent, usdcCur, 200 * USDC, 500 * USDC);
        vm.prank(owner);
        vm.expectRevert();
        registry.executeCapRaise(agent, usdcCur);
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(owner);
        registry.executeCapRaise(agent, usdcCur);
        (perTrade,) = registry.capsOf(agent, usdcCur);
        assertEq(perTrade, 200 * USDC);
    }

    function test_stolenKey_cannotWithdraw() public {
        vm.prank(agent);
        vm.expectRevert(AgentVault.NotOwner.selector);
        vault.withdraw(agent, Currency.wrap(address(usdc)), 1 * USDC, agent);

        vm.prank(owner);
        vault.withdraw(agent, Currency.wrap(address(usdc)), 1 * USDC, owner);
        assertEq(usdc.balanceOf(owner), 1 * USDC);
    }

    function test_slippageBound_refuses() public {
        // Thin guarded pool: at L=1e15 a 100 USDC swap moves price ~2000
        // ticks, far past the mandate's 500-tick bound.
        PoolKey memory thinKey = PoolKey({
            currency0: key.currency0,
            currency1: key.currency1,
            fee: 10000,
            tickSpacing: 200,
            hooks: hook
        });
        manager.initialize(thinKey, _sqrtPrice1to1());
        seeder.addLiquidity(thinKey, -887200, 887200, 1e15);
        vm.prank(owner);
        registry.setPoolAllowed(agent, thinKey.toId(), true);

        AgentVault.SwapRequest[] memory reqs = new AgentVault.SwapRequest[](1);
        reqs[0] = AgentVault.SwapRequest({key: thinKey, params: _exactInUsdc(100 * USDC)});
        vm.expectEmit(true, true, false, true, address(vault));
        emit AgentVault.SwapRefused(
            agent,
            thinKey.toId(),
            CapGuardHook.SlippageExceeded.selector,
            -int256(100 * USDC),
            registry.mandateHash(agent, Currency.wrap(address(usdc)))
        );
        vm.prank(agent);
        bool[] memory ok = vault.executeSwaps(reqs);
        assertFalse(ok[0]);
        assertEq(_spentUsdc(agent), 0);
    }

    function test_unguardedPool_refusedByVault() public {
        PoolKey memory plainKey = PoolKey({
            currency0: key.currency0,
            currency1: key.currency1,
            fee: 10000,
            tickSpacing: 200,
            hooks: IHooks(address(0))
        });
        manager.initialize(plainKey, _sqrtPrice1to1());
        AgentVault.SwapRequest[] memory reqs = new AgentVault.SwapRequest[](1);
        reqs[0] = AgentVault.SwapRequest({key: plainKey, params: _exactInUsdc(10 * USDC)});
        vm.prank(agent);
        bool[] memory ok = vault.executeSwaps(reqs);
        assertFalse(ok[0]);
    }

    function test_gasOverhead() public {
        // Guarded swap through the vault.
        uint256 g0 = gasleft();
        assertTrue(_swapAs(agent, _exactInUsdc(10 * USDC)));
        uint256 guardedGas = g0 - gasleft();

        // Plain pool, no hook, through the bare router.
        PoolKey memory plainKey = PoolKey({
            currency0: key.currency0,
            currency1: key.currency1,
            fee: 10000,
            tickSpacing: 200,
            hooks: IHooks(address(0))
        });
        manager.initialize(plainKey, _sqrtPrice1to1());
        _seed(plainKey, 1e21);
        usdc.mint(address(this), 100 * USDC);
        usdc.approve(address(untrustedRouter), type(uint256).max);
        uint256 g1 = gasleft();
        untrustedRouter.swap(plainKey, _exactInUsdc(10 * USDC));
        uint256 plainGas = g1 - gasleft();

        emit log_named_uint("guarded swap gas (vault+hook)", guardedGas);
        emit log_named_uint("plain swap gas (bare router)", plainGas);
        emit log_named_uint("overhead", guardedGas - plainGas);
        assertLt(guardedGas - plainGas, 250_000);
    }
}
