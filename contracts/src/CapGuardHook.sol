// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta, BalanceDeltaLibrary} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {StateLibrary} from "v4-core/src/libraries/StateLibrary.sol";
import {IMsgSender} from "v4-periphery/src/interfaces/IMsgSender.sol";

import {MandateRegistry} from "./MandateRegistry.sol";

/// @title CapGuardHook
/// @notice A Uniswap v4 hook that enforces an agent's spend mandate inside
/// the swap path. The pool itself refuses over-cap swaps: there is no route
/// around the check for any swap executed on a CapGuard pool.
///
/// Enforcement split:
/// - beforeSwap: identity, mandate state, allowlists, cooldown, and (for
///   exact-input swaps, where spend is known up front) per-trade + daily caps.
/// - afterSwap: authoritative accounting on the *realized* spend from the
///   BalanceDelta. Exact-output swaps and price-limit partial fills only
///   reveal their true spend here; checking caps solely on amountSpecified
///   in beforeSwap undercounts both. A revert in afterSwap still unwinds
///   the swap before settlement (v4 flash accounting settles at unlock end).
///
/// Identity: `sender` in a hook is the router, not the agent, and hookData
/// is spoofable, so identity comes only from owner-trusted routers that
/// implement IMsgSender.msgSender() (the AgentVault, Universal Router).
/// Untrusted senders revert. Quoter contracts are exempted: their
/// simulations always revert, so exempting them cannot leak a real swap,
/// and quotes never consume quota.
///
/// Permissions: beforeSwap + afterSwap only, no return-delta. CapGuard
/// blocks or allows; it never takes a cut of the swap.
contract CapGuardHook is IHooks {
    using PoolIdLibrary for PoolKey;
    using BalanceDeltaLibrary for BalanceDelta;
    using StateLibrary for IPoolManager;

    IPoolManager public immutable poolManager;
    MandateRegistry public immutable registry;
    address public owner;

    mapping(address router => bool) public trustedRouters;
    mapping(address quoter => bool) public trustedQuoters;

    event SwapAllowed(
        address indexed agent,
        PoolId indexed poolId,
        Currency currencyIn,
        uint256 spent,
        Currency currencyOut,
        uint256 received,
        uint256 spentToday
    );
    event RouterTrustSet(address indexed router, bool trusted);
    event QuoterTrustSet(address indexed quoter, bool trusted);

    error NotOwner();
    error OnlyPoolManager();
    error HookNotImplemented();
    error UntrustedRouter(address sender);
    error MandateNotConfigured(address agent);
    error MandatePaused(address agent);
    error MandateExpired(address agent);
    error PoolNotAllowed(PoolId poolId);
    error CurrencyNotAllowed(Currency currency);
    error PerTradeCapExceeded(uint256 amount, uint256 cap);
    error DailyCapExceeded(uint256 projected, uint256 cap);
    error CooldownActive(uint256 availableAt);
    error SlippageExceeded(int256 tickMove, uint256 maxTicks);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier onlyPoolManager() {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        _;
    }

    constructor(IPoolManager _poolManager, MandateRegistry _registry, address _owner) {
        poolManager = _poolManager;
        registry = _registry;
        owner = _owner;
        Hooks.validateHookPermissions(IHooks(address(this)), getHookPermissions());
    }

    function getHookPermissions() public pure returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: false,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    // ------------------------------------------------------------------ admin

    function setRouterTrust(address router, bool trusted) external onlyOwner {
        trustedRouters[router] = trusted;
        emit RouterTrustSet(router, trusted);
    }

    function setQuoterTrust(address quoter, bool trusted) external onlyOwner {
        trustedQuoters[quoter] = trusted;
        emit QuoterTrustSet(quoter, trusted);
    }

    // ------------------------------------------------------------------ hooks

    function beforeSwap(address sender, PoolKey calldata key, SwapParams calldata params, bytes calldata)
        external
        onlyPoolManager
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        if (trustedQuoters[sender]) {
            return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
        }

        address agent = _resolveAgent(sender);
        PoolId poolId = key.toId();
        (Currency currencyIn, Currency currencyOut) =
            params.zeroForOne ? (key.currency0, key.currency1) : (key.currency1, key.currency0);

        _checkMandateLive(agent);
        if (!registry.poolAllowed(agent, poolId)) revert PoolNotAllowed(poolId);
        if (!registry.currencyAllowed(agent, currencyIn)) revert CurrencyNotAllowed(currencyIn);
        if (!registry.currencyAllowed(agent, currencyOut)) revert CurrencyNotAllowed(currencyOut);

        MandateRegistry.Mandate memory mandate = _mandate(agent);
        if (mandate.cooldownSeconds > 0) {
            uint256 last = registry.lastSwapAt(agent);
            if (last != 0 && block.timestamp < last + mandate.cooldownSeconds) {
                revert CooldownActive(last + mandate.cooldownSeconds);
            }
        }

        // Exact-input: spend is known now, reject early. Exact-output spend
        // is only known after execution and is enforced in _afterSwap.
        if (params.amountSpecified < 0) {
            uint256 spend = uint256(-params.amountSpecified);
            _checkCaps(agent, currencyIn, spend);
        }

        // Remember the pre-swap tick for the slippage bound in afterSwap.
        (, int24 tickBefore,,) = poolManager.getSlot0(poolId);
        _tstoreTick(poolId, tickBefore);

        return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    function afterSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata
    ) external onlyPoolManager returns (bytes4, int128) {
        if (trustedQuoters[sender]) {
            return (IHooks.afterSwap.selector, 0);
        }

        address agent = _resolveAgent(sender);
        PoolId poolId = key.toId();
        (Currency currencyIn, Currency currencyOut) =
            params.zeroForOne ? (key.currency0, key.currency1) : (key.currency1, key.currency0);

        int128 inDelta = params.zeroForOne ? delta.amount0() : delta.amount1();
        int128 outDelta = params.zeroForOne ? delta.amount1() : delta.amount0();
        // Negative delta on the input side = amount the swapper paid.
        uint256 spent = inDelta < 0 ? uint256(uint128(-inDelta)) : 0;
        uint256 received = outDelta > 0 ? uint256(uint128(outDelta)) : 0;

        if (spent > 0) {
            // Authoritative check on realized spend. Reverting here unwinds
            // the whole swap before any balances settle.
            _checkCaps(agent, currencyIn, spent);

            MandateRegistry.Mandate memory mandate = _mandate(agent);
            if (mandate.maxSlippageBps > 0) {
                (, int24 tickAfter,,) = poolManager.getSlot0(poolId);
                int256 tickMove = int256(tickAfter) - int256(_tloadTick(poolId));
                if (tickMove < 0) tickMove = -tickMove;
                if (uint256(tickMove) > mandate.maxSlippageBps) {
                    revert SlippageExceeded(tickMove, mandate.maxSlippageBps);
                }
            }

            registry.recordSpend(agent, currencyIn, spent);
        }

        emit SwapAllowed(agent, poolId, currencyIn, spent, currencyOut, received, registry.spentToday(agent, currencyIn));
        return (IHooks.afterSwap.selector, 0);
    }

    // ---------------------------------------------------------- unused hooks
    // Flags for these are off, so PoolManager never calls them.

    function beforeInitialize(address, PoolKey calldata, uint160) external pure returns (bytes4) {
        revert HookNotImplemented();
    }

    function afterInitialize(address, PoolKey calldata, uint160, int24) external pure returns (bytes4) {
        revert HookNotImplemented();
    }

    function beforeAddLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        revert HookNotImplemented();
    }

    function afterAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure returns (bytes4, BalanceDelta) {
        revert HookNotImplemented();
    }

    function beforeRemoveLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        revert HookNotImplemented();
    }

    function afterRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure returns (bytes4, BalanceDelta) {
        revert HookNotImplemented();
    }

    function beforeDonate(address, PoolKey calldata, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        revert HookNotImplemented();
    }

    function afterDonate(address, PoolKey calldata, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        revert HookNotImplemented();
    }

    // --------------------------------------------------------------- internal

    function _resolveAgent(address sender) internal view returns (address agent) {
        if (!trustedRouters[sender]) revert UntrustedRouter(sender);
        agent = IMsgSender(sender).msgSender();
        if (agent == address(0)) revert UntrustedRouter(sender);
    }

    function _mandate(address agent) internal view returns (MandateRegistry.Mandate memory) {
        (bool configured, bool paused, uint64 expiresAt, uint32 cooldownSeconds, uint16 maxSlippageBps) =
            registry.mandates(agent);
        return MandateRegistry.Mandate(configured, paused, expiresAt, cooldownSeconds, maxSlippageBps);
    }

    function _checkMandateLive(address agent) internal view {
        MandateRegistry.Mandate memory mandate = _mandate(agent);
        if (!mandate.configured) revert MandateNotConfigured(agent);
        if (mandate.paused) revert MandatePaused(agent);
        if (mandate.expiresAt != 0 && block.timestamp > mandate.expiresAt) revert MandateExpired(agent);
    }

    function _checkCaps(address agent, Currency currencyIn, uint256 spend) internal view {
        (uint256 perTradeCap, uint256 dailyCap) = registry.capsOf(agent, currencyIn);
        if (spend > perTradeCap) revert PerTradeCapExceeded(spend, perTradeCap);
        uint256 projected = registry.spentToday(agent, currencyIn) + spend;
        if (projected > dailyCap) revert DailyCapExceeded(projected, dailyCap);
    }

    // Transient storage for the pre-swap tick. Swaps execute atomically
    // (beforeSwap -> swap -> afterSwap) inside PoolManager.swap, so a
    // per-pool slot cannot be interleaved by another swap of the same pool.
    function _tickSlot(PoolId poolId) internal pure returns (bytes32) {
        return keccak256(abi.encode("capguard.tickBefore", poolId));
    }

    function _tstoreTick(PoolId poolId, int24 tick) internal {
        bytes32 slot = _tickSlot(poolId);
        assembly {
            tstore(slot, tick)
        }
    }

    function _tloadTick(PoolId poolId) internal view returns (int24 tick) {
        bytes32 slot = _tickSlot(poolId);
        assembly {
            tick := tload(slot)
        }
    }
}
