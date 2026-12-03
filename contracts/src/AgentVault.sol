// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta, BalanceDeltaLibrary} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {CustomRevert} from "v4-core/src/libraries/CustomRevert.sol";

import {MandateRegistry} from "./MandateRegistry.sol";

interface IERC20Minimal {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title AgentVault
/// @notice The agent's only execution path to CapGuard pools, and the place
/// refusal receipts persist.
///
/// Why the vault exists:
/// 1. Events emitted inside a reverted transaction roll back, so a bare hook
///    revert erases its own evidence. The vault catches the hook's revert
///    inside the unlock callback and emits SwapRefused in a transaction that
///    succeeds — the refusal is on the record permanently.
/// 2. Funds stay in the vault. An attacker holding the agent's key can only
///    swap within the mandate; proceeds land back in the vault and only the
///    Mandate Owner can withdraw. The key is not the mandate, and it is not
///    the money either.
/// 3. Identity: the hook asks trusted routers IMsgSender.msgSender(). The
///    vault answers with the agent currently executing, set only for the
///    duration of executeSwaps.
///
/// v1 scope: ERC20 currencies only (no native ETH pools). Exact-output swaps
/// require the agent's vault balance to cover the per-trade cap, since the
/// realized spend is only known after execution and settlement must not fail.
contract AgentVault is IUnlockCallback {
    using PoolIdLibrary for PoolKey;
    using BalanceDeltaLibrary for BalanceDelta;

    struct SwapRequest {
        PoolKey key;
        SwapParams params;
    }

    IPoolManager public immutable poolManager;
    MandateRegistry public immutable registry;
    address public immutable capGuardHook;
    address public owner;

    mapping(address agent => bool) public authorizedAgents;
    mapping(address agent => mapping(Currency currency => uint256)) public balances;

    address private _currentAgent;
    bool private _executing;

    event Deposited(address indexed agent, Currency indexed currency, uint256 amount);
    event Withdrawn(address indexed agent, Currency indexed currency, uint256 amount, address to);
    event AgentAuthorizationSet(address indexed agent, bool authorized);
    event SwapExecuted(
        address indexed agent, PoolId indexed poolId, Currency currencyIn, uint256 spent, Currency currencyOut, uint256 received
    );
    event SwapRefused(
        address indexed agent, PoolId indexed poolId, bytes4 reason, int256 amountSpecified, bytes32 mandateHash
    );

    error NotOwner();
    error NotAuthorizedAgent(address caller);
    error OnlyPoolManager();
    error Reentrant();
    error InsufficientBalance(address agent, Currency currency, uint256 needed, uint256 available);
    error NativeCurrencyUnsupported();
    error TransferFailed();

    // Vault-level refusal reasons (emitted, not reverted, per swap).
    bytes4 internal constant REASON_INSUFFICIENT_BALANCE = bytes4(keccak256("InsufficientBalance"));
    bytes4 internal constant REASON_UNGUARDED_POOL = bytes4(keccak256("UnguardedPool"));
    bytes4 internal constant REASON_NATIVE_UNSUPPORTED = bytes4(keccak256("NativeCurrencyUnsupported"));
    bytes4 internal constant REASON_UNKNOWN = bytes4(keccak256("UnknownRevert"));

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(IPoolManager _poolManager, MandateRegistry _registry, address _capGuardHook, address _owner) {
        poolManager = _poolManager;
        registry = _registry;
        capGuardHook = _capGuardHook;
        owner = _owner;
    }

    // ------------------------------------------------------------------ funds

    function setAgentAuthorization(address agent, bool authorized) external onlyOwner {
        authorizedAgents[agent] = authorized;
        emit AgentAuthorizationSet(agent, authorized);
    }

    function deposit(address agent, Currency currency, uint256 amount) external {
        address token = Currency.unwrap(currency);
        if (token == address(0)) revert NativeCurrencyUnsupported();
        if (!IERC20Minimal(token).transferFrom(msg.sender, address(this), amount)) revert TransferFailed();
        balances[agent][currency] += amount;
        emit Deposited(agent, currency, amount);
    }

    /// @notice Only the Mandate Owner can move funds out. The agent key
    /// cannot withdraw, which is what makes a stolen agent key survivable.
    function withdraw(address agent, Currency currency, uint256 amount, address to) external onlyOwner {
        uint256 available = balances[agent][currency];
        if (amount > available) revert InsufficientBalance(agent, currency, amount, available);
        balances[agent][currency] = available - amount;
        if (!IERC20Minimal(Currency.unwrap(currency)).transfer(to, amount)) revert TransferFailed();
        emit Withdrawn(agent, currency, amount, to);
    }

    // -------------------------------------------------------------- execution

    /// @notice IMsgSender for the hook: the agent on whose behalf the vault
    /// is currently executing. Zero outside executeSwaps (fail-closed: the
    /// hook treats address(0) as an unconfigured mandate).
    function msgSender() external view returns (address) {
        return _currentAgent;
    }

    /// @notice Execute a batch of swaps for the calling agent. Each swap is
    /// attempted independently: a hook refusal produces a SwapRefused receipt
    /// and does not roll back the rest of the batch.
    function executeSwaps(SwapRequest[] calldata requests) external returns (bool[] memory succeeded) {
        if (!authorizedAgents[msg.sender]) revert NotAuthorizedAgent(msg.sender);
        if (_executing) revert Reentrant();
        _executing = true;
        _currentAgent = msg.sender;

        bytes memory result = poolManager.unlock(abi.encode(msg.sender, requests));
        succeeded = abi.decode(result, (bool[]));

        _currentAgent = address(0);
        _executing = false;
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        (address agent, SwapRequest[] memory requests) = abi.decode(data, (address, SwapRequest[]));
        bool[] memory succeeded = new bool[](requests.length);

        for (uint256 i = 0; i < requests.length; i++) {
            succeeded[i] = _executeOne(agent, requests[i]);
        }
        return abi.encode(succeeded);
    }

    function _executeOne(address agent, SwapRequest memory req) internal returns (bool) {
        PoolId poolId = req.key.toId();
        (Currency currencyIn, Currency currencyOut) =
            req.params.zeroForOne ? (req.key.currency0, req.key.currency1) : (req.key.currency1, req.key.currency0);
        bytes32 mandateHash = registry.mandateHash(agent, currencyIn);

        if (address(req.key.hooks) != capGuardHook) {
            emit SwapRefused(agent, poolId, REASON_UNGUARDED_POOL, req.params.amountSpecified, mandateHash);
            return false;
        }
        if (Currency.unwrap(currencyIn) == address(0) || Currency.unwrap(currencyOut) == address(0)) {
            emit SwapRefused(agent, poolId, REASON_NATIVE_UNSUPPORTED, req.params.amountSpecified, mandateHash);
            return false;
        }

        // Balance pre-check so settlement can never fail mid-unlock.
        uint256 needed;
        if (req.params.amountSpecified < 0) {
            needed = uint256(-req.params.amountSpecified);
        } else {
            (uint256 perTradeCap,) = registry.capsOf(agent, currencyIn);
            needed = perTradeCap;
        }
        if (balances[agent][currencyIn] < needed) {
            emit SwapRefused(agent, poolId, REASON_INSUFFICIENT_BALANCE, req.params.amountSpecified, mandateHash);
            return false;
        }

        try poolManager.swap(req.key, req.params, "") returns (BalanceDelta delta) {
            uint256 spent = _settle(agent, req.key, delta);
            uint256 received = _take(agent, req.key, delta);
            emit SwapExecuted(agent, poolId, currencyIn, spent, currencyOut, received);
            return true;
        } catch (bytes memory err) {
            emit SwapRefused(agent, poolId, _refusalReason(err), req.params.amountSpecified, mandateHash);
            return false;
        }
    }

    /// @notice Pay what the swap owes the pool; returns the input amount paid.
    function _settle(address agent, PoolKey memory key, BalanceDelta delta) internal returns (uint256 paid) {
        int128 a0 = delta.amount0();
        int128 a1 = delta.amount1();
        if (a0 < 0) paid += _pay(agent, key.currency0, uint256(uint128(-a0)));
        if (a1 < 0) paid += _pay(agent, key.currency1, uint256(uint128(-a1)));
    }

    function _pay(address agent, Currency currency, uint256 amount) internal returns (uint256) {
        balances[agent][currency] -= amount;
        poolManager.sync(currency);
        if (!IERC20Minimal(Currency.unwrap(currency)).transfer(address(poolManager), amount)) revert TransferFailed();
        poolManager.settle();
        return amount;
    }

    /// @notice Collect what the pool owes the swapper into the vault.
    function _take(address agent, PoolKey memory key, BalanceDelta delta) internal returns (uint256 received) {
        int128 a0 = delta.amount0();
        int128 a1 = delta.amount1();
        if (a0 > 0) received += _collect(agent, key.currency0, uint256(uint128(a0)));
        if (a1 > 0) received += _collect(agent, key.currency1, uint256(uint128(a1)));
    }

    function _collect(address agent, Currency currency, uint256 amount) internal returns (uint256) {
        poolManager.take(currency, address(this), amount);
        balances[agent][currency] += amount;
        return amount;
    }

    /// @notice Extract the hook's typed-error selector from PoolManager's
    /// WrappedError so receipts name the exact refusal reason.
    function _refusalReason(bytes memory err) internal pure returns (bytes4) {
        if (err.length < 4) return REASON_UNKNOWN;
        bytes4 selector;
        assembly {
            selector := mload(add(err, 32))
        }
        if (selector == CustomRevert.WrappedError.selector && err.length >= 4 + 32 * 4) {
            // WrappedError(address target, bytes4 selector, bytes reason, bytes details)
            bytes memory reason;
            assembly {
                // skip selector(4) + target(32) + selector(32) + offset to reason(32)
                let reasonOffset := mload(add(err, 100))
                let reasonPtr := add(add(err, 36), reasonOffset)
                let reasonLen := mload(reasonPtr)
                reason := mload(0x40)
                mstore(reason, reasonLen)
                let src := add(reasonPtr, 32)
                let dst := add(reason, 32)
                for { let j := 0 } lt(j, reasonLen) { j := add(j, 32) } { mstore(add(dst, j), mload(add(src, j))) }
                mstore(0x40, add(dst, and(add(reasonLen, 31), not(31))))
            }
            if (reason.length >= 4) {
                bytes4 inner;
                assembly {
                    inner := mload(add(reason, 32))
                }
                return inner;
            }
        }
        return selector;
    }
}
