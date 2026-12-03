// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {PoolManager} from "v4-core/src/PoolManager.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";

import {CapGuardHook} from "../src/CapGuardHook.sol";
import {MandateRegistry} from "../src/MandateRegistry.sol";
import {AgentVault} from "../src/AgentVault.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {PoolSeeder} from "../src/PoolSeeder.sol";

/// @notice Replays eval/parity-vectors.json (generated from the TypeScript
/// mandate checker) against the deployed hook. Cap, cooldown, pause and
/// expiry verdicts must match exactly, including the refusal reason.
/// Slippage verdicts are the one documented divergence: tick move is
/// path-dependent on-chain, so a TS SlippageExceeded may be an on-chain
/// allow when the pool is deep; slippage parity is covered by unit tests
/// on both sides instead.
contract ParityTest is Test {
    using PoolIdLibrary for PoolKey;

    uint256 internal constant SCALE = 1e6; // vector units -> mUSDC raw units

    PoolManager internal manager;
    MandateRegistry internal registry;
    CapGuardHook internal hook;
    AgentVault internal vault;
    MockERC20 internal usdc;
    MockERC20 internal tok;
    PoolKey internal key;
    PoolId internal poolId;
    bool internal usdcIs0;

    address internal owner = address(0x0A11CE);
    address internal agent = address(0xA6E17);

    // forge-std JSON decoding mirrors eval/gen-parity-vectors.ts output.
    struct Step {
        string spend;
        int256 tickMove;
        bool hasTickMove;
        uint256 dtSeconds;
        bool allowed;
        string reason;
    }

    struct Vector {
        uint256 id;
        string perTradeCap;
        string dailyCap;
        uint256 cooldownSeconds;
        uint256 maxSlippageBps;
        bool paused;
        uint256 expiresAt;
        Step[] sequence;
    }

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
        PoolSeeder seeder = new PoolSeeder(IPoolManager(address(manager)));
        usdc = new MockERC20("Mock USDC", "mUSDC", 6);
        tok = new MockERC20("Mock Token", "mTOK", 18);
        usdcIs0 = address(usdc) < address(tok);
        (Currency c0, Currency c1) = usdcIs0
            ? (Currency.wrap(address(usdc)), Currency.wrap(address(tok)))
            : (Currency.wrap(address(tok)), Currency.wrap(address(usdc)));
        key = PoolKey({currency0: c0, currency1: c1, fee: 3000, tickSpacing: 60, hooks: hook});
        poolId = key.toId();
        uint160 sqrtPrice = usdcIs0 ? uint160(1e6 * (uint256(1) << 96)) : uint160((uint256(1) << 96) / 1e6);
        manager.initialize(key, sqrtPrice);

        usdc.mint(address(this), 1e15 * SCALE);
        tok.mint(address(this), 1e15 * 1e18);
        usdc.approve(address(seeder), type(uint256).max);
        tok.approve(address(seeder), type(uint256).max);
        (int24 lo, int24 hi) = usdcIs0 ? (int24(240000), int24(312000)) : (int24(-312000), int24(-240000));
        seeder.addLiquidity(key, lo, hi, 1e24); // deep: tick move ~0 for vector-sized swaps

        vm.prank(owner);
        hook.setRouterTrust(address(vault), true);
        usdc.approve(address(vault), type(uint256).max);
        tok.approve(address(vault), type(uint256).max);
    }

    /// @notice Fresh agent per vector so daily-spend state never carries over.
    function _freshAgent(uint256 v) internal returns (address who) {
        who = address(uint160(0xA6000 + v));
        vm.prank(owner);
        vault.setAgentAuthorization(who, true);
        vault.deposit(who, Currency.wrap(address(usdc)), 1_000_000 * SCALE);
        vault.deposit(who, Currency.wrap(address(tok)), 1_000_000 * 1e18);
    }

    function test_parityVectors() public {
        string memory json = vm.readFile("../eval/parity-vectors.json");
        Vector[] memory vectors = abi.decode(vm.parseJson(json, ".vectors"), (Vector[]));
        uint256 exact = 0;
        uint256 total = 0;

        for (uint256 v = 0; v < vectors.length; v++) {
            (uint256 vExact, uint256 vTotal) = _runVector(vectors[v], v);
            exact += vExact;
            total += vTotal;
        }
        emit log_named_uint("parity steps exact", exact);
        emit log_named_uint("parity steps total", total);
        assertGt(exact, total * 9 / 10);
    }

    function _runVector(Vector memory vec, uint256 v) internal returns (uint256 exact, uint256 total) {
        agent = _freshAgent(v);
        _configure(vec);
        for (uint256 s = 0; s < vec.sequence.length; s++) {
            total++;
            if (_checkStep(vec, vec.sequence[s], v, s)) exact++;
        }
    }

    /// @return exactMatch false only for the documented slippage divergence.
    function _checkStep(Vector memory vec, Step memory step, uint256 v, uint256 s)
        internal
        returns (bool exactMatch)
    {
        vm.warp(block.timestamp + step.dtSeconds);
        (bool ok, bytes4 reason) = _runStep(step);
        if (_isSlippageStep(vec, step)) {
            // Documented divergence: accept allow or SlippageExceeded.
            assertTrue(ok || reason == CapGuardHook.SlippageExceeded.selector, "slippage step");
            return false;
        }
        if (ok != step.allowed) {
            emit log_named_uint("diverging vector", v);
            emit log_named_uint("diverging step", s);
            emit log_named_bytes32("onchain reason", bytes32(reason));
            emit log_named_string("expected reason", step.reason);
        }
        assertEq(ok, step.allowed, "parity verdict mismatch");
        if (!step.allowed) {
            assertEq(reason, _selectorFor(step.reason), "parity reason mismatch");
        }
        return true;
    }

    function _configure(Vector memory vec) internal {
        vm.warp(1_700_000_000);
        vm.startPrank(owner);
        registry.setMandate(agent, uint64(vec.expiresAt), uint32(vec.cooldownSeconds), uint16(vec.maxSlippageBps));
        // Reset caps via owner path: lower freely, raise via timelock is
        // impractical per-vector; deploy fresh registry state by setting
        // caps down first then proposing+executing raises when needed.
        _setCaps(Currency.wrap(address(usdc)), vm.parseUint(vec.perTradeCap) * SCALE, vm.parseUint(vec.dailyCap) * SCALE);
        _setCaps(Currency.wrap(address(tok)), vm.parseUint(vec.perTradeCap) * 1e18, vm.parseUint(vec.dailyCap) * 1e18);
        registry.setPoolAllowed(agent, poolId, true);
        registry.setCurrencyAllowed(agent, Currency.wrap(address(usdc)), true);
        registry.setCurrencyAllowed(agent, Currency.wrap(address(tok)), true);
        registry.setPaused(agent, vec.paused);
        vm.stopPrank();
    }

    function _setCaps(Currency currency, uint256 perTrade, uint256 daily) internal {
        (uint256 curPerTrade, uint256 curDaily) = registry.capsOf(agent, currency);
        if (perTrade > curPerTrade || daily > curDaily) {
            registry.proposeCapRaise(agent, currency, perTrade, daily);
            vm.warp(block.timestamp + 1 hours + 1);
            registry.executeCapRaise(agent, currency);
            vm.warp(1_700_000_000);
        } else {
            registry.setCaps(agent, currency, perTrade, daily);
        }
    }

    function _runStep(Step memory step) internal returns (bool ok, bytes4 reason) {
        uint256 spend = vm.parseUint(step.spend) * SCALE;
        AgentVault.SwapRequest[] memory reqs = new AgentVault.SwapRequest[](1);
        reqs[0] = AgentVault.SwapRequest({
            key: key,
            params: SwapParams({
                zeroForOne: usdcIs0,
                amountSpecified: -int256(spend),
                sqrtPriceLimitX96: usdcIs0 ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
            })
        });
        vm.recordLogs();
        vm.prank(agent);
        bool[] memory results = vault.executeSwaps(reqs);
        ok = results[0];
        if (!ok) {
            Vm.Log[] memory logs = vm.getRecordedLogs();
            for (uint256 i = 0; i < logs.length; i++) {
                if (logs[i].topics[0] == AgentVault.SwapRefused.selector) {
                    (reason,,) = abi.decode(logs[i].data, (bytes4, int256, bytes32));
                }
            }
        }
    }

    function _isSlippageStep(Vector memory vec, Step memory step) internal pure returns (bool) {
        return vec.maxSlippageBps > 0 && _eq(step.reason, "SlippageExceeded");
    }

    function _selectorFor(string memory reason) internal pure returns (bytes4) {
        if (_eq(reason, "PerTradeCapExceeded")) return CapGuardHook.PerTradeCapExceeded.selector;
        if (_eq(reason, "DailyCapExceeded")) return CapGuardHook.DailyCapExceeded.selector;
        if (_eq(reason, "CooldownActive")) return CapGuardHook.CooldownActive.selector;
        if (_eq(reason, "MandatePaused")) return CapGuardHook.MandatePaused.selector;
        if (_eq(reason, "MandateExpired")) return CapGuardHook.MandateExpired.selector;
        if (_eq(reason, "SlippageExceeded")) return CapGuardHook.SlippageExceeded.selector;
        return bytes4(0);
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
