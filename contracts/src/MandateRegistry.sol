// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Currency} from "v4-core/src/types/Currency.sol";
import {PoolId} from "v4-core/src/types/PoolId.sol";

/// @title MandateRegistry
/// @notice Holds the spend mandate for each trading agent: per-currency caps,
/// pool/currency allowlists, pause switch, cooldown, expiry, and the daily
/// spend accounting the CapGuardHook enforces against.
///
/// Roles:
/// - Mandate Owner (contract owner): sets policy. Raising a cap is
///   timelocked; lowering is immediate.
/// - Agent: may only tighten its own mandate (lower caps, pause itself).
///   It can never loosen.
/// - Hook: the only address allowed to record spend / swap timestamps.
///
/// Daily accounting uses a lazy epoch reset: epoch = block.timestamp / 86400.
/// Known edge (documented in README): spending the full cap at 23:59 and
/// again at 00:01 allows 2x the daily cap across the boundary. A token-bucket
/// refill is the v2 fix.
contract MandateRegistry {
    struct Mandate {
        bool configured;
        bool paused;
        uint64 expiresAt; // 0 = no expiry
        uint32 cooldownSeconds;
        uint16 maxSlippageBps; // enforced in the hook as a max tick move (1 tick ~= 1 bp)
    }

    struct Caps {
        uint256 perTradeCap; // 0 = no swaps allowed in this currency
        uint256 dailyCap; // 0 = no swaps allowed in this currency
    }

    struct DaySpend {
        uint256 epoch;
        uint256 spent;
    }

    struct PendingRaise {
        uint256 perTradeCap;
        uint256 dailyCap;
        uint64 executeAfter;
        bool exists;
    }

    address public owner;
    address public hook;
    uint256 public immutable raiseTimelock;

    mapping(address agent => Mandate) public mandates;
    mapping(address agent => mapping(Currency currency => Caps)) public capsOf;
    mapping(address agent => mapping(PoolId poolId => bool)) public poolAllowed;
    mapping(address agent => mapping(Currency currency => bool)) public currencyAllowed;
    mapping(address agent => mapping(Currency currency => DaySpend)) internal _daySpend;
    mapping(address agent => uint256) public lastSwapAt;
    mapping(address agent => mapping(Currency currency => PendingRaise)) public pendingRaises;

    event MandateSet(address indexed agent, uint64 expiresAt, uint32 cooldownSeconds, uint16 maxSlippageBps);
    event CapsSet(address indexed agent, Currency indexed currency, uint256 perTradeCap, uint256 dailyCap);
    event CapRaiseProposed(
        address indexed agent, Currency indexed currency, uint256 perTradeCap, uint256 dailyCap, uint64 executeAfter
    );
    event CapRaiseExecuted(address indexed agent, Currency indexed currency, uint256 perTradeCap, uint256 dailyCap);
    event PoolAllowedSet(address indexed agent, PoolId indexed poolId, bool allowed);
    event CurrencyAllowedSet(address indexed agent, Currency indexed currency, bool allowed);
    event PausedSet(address indexed agent, bool paused);
    event HookSet(address indexed hook);
    event SpendRecorded(address indexed agent, Currency indexed currency, uint256 amount, uint256 spentToday);

    error NotOwner();
    error NotHook();
    error NotAgentOrOwner();
    error RaiseMustBeTimelocked();
    error NoPendingRaise();
    error RaiseNotReady(uint64 executeAfter);
    error ZeroAddress();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier onlyHook() {
        if (msg.sender != hook) revert NotHook();
        _;
    }

    constructor(address _owner, uint256 _raiseTimelock) {
        if (_owner == address(0)) revert ZeroAddress();
        owner = _owner;
        raiseTimelock = _raiseTimelock;
    }

    // ------------------------------------------------------------------ admin

    function setHook(address _hook) external onlyOwner {
        if (_hook == address(0)) revert ZeroAddress();
        hook = _hook;
        emit HookSet(_hook);
    }

    function setMandate(address agent, uint64 expiresAt, uint32 cooldownSeconds, uint16 maxSlippageBps)
        external
        onlyOwner
    {
        mandates[agent] = Mandate({
            configured: true,
            paused: mandates[agent].paused,
            expiresAt: expiresAt,
            cooldownSeconds: cooldownSeconds,
            maxSlippageBps: maxSlippageBps
        });
        emit MandateSet(agent, expiresAt, cooldownSeconds, maxSlippageBps);
    }

    function setPoolAllowed(address agent, PoolId poolId, bool allowed) external onlyOwner {
        poolAllowed[agent][poolId] = allowed;
        emit PoolAllowedSet(agent, poolId, allowed);
    }

    function setCurrencyAllowed(address agent, Currency currency, bool allowed) external onlyOwner {
        currencyAllowed[agent][currency] = allowed;
        emit CurrencyAllowedSet(agent, currency, allowed);
    }

    function setPaused(address agent, bool paused) external {
        if (msg.sender != owner && msg.sender != agent) revert NotAgentOrOwner();
        // An agent may pause itself but never unpause itself.
        if (msg.sender == agent && !paused) revert NotOwner();
        mandates[agent].paused = paused;
        emit PausedSet(agent, paused);
    }

    // ------------------------------------------------------------------- caps

    /// @notice Set caps. Decreases (or first configuration from zero) apply
    /// immediately; any increase over the current value must go through the
    /// timelock. The agent itself may only decrease.
    function setCaps(address agent, Currency currency, uint256 perTradeCap, uint256 dailyCap) external {
        if (msg.sender != owner && msg.sender != agent) revert NotAgentOrOwner();
        Caps memory cur = capsOf[agent][currency];
        bool isRaise = perTradeCap > cur.perTradeCap || dailyCap > cur.dailyCap;
        if (isRaise) {
            // Initial establishment from zero caps is immediate for the owner:
            // the mandate cannot trade until caps exist, and the timelock
            // exists to delay increases to a live mandate. The agent itself
            // can never raise, including from zero.
            bool initial = cur.perTradeCap == 0 && cur.dailyCap == 0;
            if (!initial || msg.sender != owner) revert RaiseMustBeTimelocked();
        }
        capsOf[agent][currency] = Caps({perTradeCap: perTradeCap, dailyCap: dailyCap});
        emit CapsSet(agent, currency, perTradeCap, dailyCap);
    }

    function proposeCapRaise(address agent, Currency currency, uint256 perTradeCap, uint256 dailyCap)
        external
        onlyOwner
    {
        uint64 executeAfter = uint64(block.timestamp + raiseTimelock);
        pendingRaises[agent][currency] =
            PendingRaise({perTradeCap: perTradeCap, dailyCap: dailyCap, executeAfter: executeAfter, exists: true});
        emit CapRaiseProposed(agent, currency, perTradeCap, dailyCap, executeAfter);
    }

    function executeCapRaise(address agent, Currency currency) external onlyOwner {
        PendingRaise memory p = pendingRaises[agent][currency];
        if (!p.exists) revert NoPendingRaise();
        if (block.timestamp < p.executeAfter) revert RaiseNotReady(p.executeAfter);
        delete pendingRaises[agent][currency];
        capsOf[agent][currency] = Caps({perTradeCap: p.perTradeCap, dailyCap: p.dailyCap});
        emit CapRaiseExecuted(agent, currency, p.perTradeCap, p.dailyCap);
        emit CapsSet(agent, currency, p.perTradeCap, p.dailyCap);
    }

    // ------------------------------------------------------------- accounting

    function currentEpoch() public view returns (uint256) {
        return block.timestamp / 86400;
    }

    function spentToday(address agent, Currency currency) public view returns (uint256) {
        DaySpend memory d = _daySpend[agent][currency];
        return d.epoch == currentEpoch() ? d.spent : 0;
    }

    /// @notice Called by the hook from afterSwap with the realized spend.
    function recordSpend(address agent, Currency currency, uint256 amount) external onlyHook {
        DaySpend storage d = _daySpend[agent][currency];
        uint256 epoch = currentEpoch();
        if (d.epoch != epoch) {
            d.epoch = epoch;
            d.spent = 0;
        }
        d.spent += amount;
        lastSwapAt[agent] = block.timestamp;
        emit SpendRecorded(agent, currency, amount, d.spent);
    }

    /// @notice Hash of the agent's current mandate state, used in refusal
    /// receipts so a refusal can be tied to the exact policy that produced it.
    function mandateHash(address agent, Currency currency) external view returns (bytes32) {
        Mandate memory m = mandates[agent];
        Caps memory c = capsOf[agent][currency];
        return keccak256(
            abi.encode(
                agent, m.configured, m.paused, m.expiresAt, m.cooldownSeconds, m.maxSlippageBps, c.perTradeCap, c.dailyCap
            )
        );
    }
}
