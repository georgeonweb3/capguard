// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CapGuardPool, IERC20Hts} from "./CapGuardPool.sol";

/// @title HederaGuard
/// @notice The Hedera-side mandate enforcer: the same spend mandate as the
/// Uniswap hook, expressed as an execution wrapper for Hedera EVM. The agent
/// routes every swap through here; over-cap attempts revert with typed
/// errors and are caught by the caller-facing `trySwap`, which emits a
/// persistent Refused receipt (the agent anchors receipts to HCS).
///
/// Enforcement is deterministic and key-independent: caps bind the agent
/// account, not the key that signed. The Mandate Owner sets caps; the agent
/// can only tighten or pause itself. Daily accounting uses the same
/// lazy-epoch model as the Sepolia registry.
contract HederaGuard {
    struct Caps {
        uint256 perTradeCap;
        uint256 dailyCap;
    }

    struct DaySpend {
        uint256 epoch;
        uint256 spent;
    }

    address public immutable owner;
    CapGuardPool public immutable pool;

    bool public configured;
    bool public paused;
    uint32 public cooldownSeconds;
    uint256 public lastSwapAt;

    mapping(address token => Caps) public capsOf;
    mapping(address token => DaySpend) internal _daySpend;
    mapping(address agent => bool) public authorizedAgents;

    event Allowed(address indexed agent, address indexed tokenIn, uint256 amountIn, uint256 amountOut, uint256 spentToday);
    event Refused(address indexed agent, address indexed tokenIn, uint256 amountIn, bytes4 reason);
    event CapsSet(address indexed token, uint256 perTradeCap, uint256 dailyCap);
    event PausedSet(bool paused);
    event AgentAuthorizationSet(address indexed agent, bool authorized);

    error NotOwner();
    error NotAuthorizedAgent(address caller);
    error NotConfigured();
    error MandatePaused();
    error PerTradeCapExceeded(uint256 amount, uint256 cap);
    error DailyCapExceeded(uint256 projected, uint256 cap);
    error CooldownActive(uint256 availableAt);
    error TransferFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(CapGuardPool _pool, address _owner) {
        pool = _pool;
        owner = _owner;
    }

    // ------------------------------------------------------------------ admin

    function configure(uint32 _cooldownSeconds) external onlyOwner {
        configured = true;
        cooldownSeconds = _cooldownSeconds;
    }

    function setCaps(address token, uint256 perTradeCap, uint256 dailyCap) external {
        if (msg.sender != owner) {
            // Agents may only tighten.
            if (!authorizedAgents[msg.sender]) revert NotOwner();
            Caps memory cur = capsOf[token];
            if (perTradeCap > cur.perTradeCap || dailyCap > cur.dailyCap) revert NotOwner();
        }
        capsOf[token] = Caps({perTradeCap: perTradeCap, dailyCap: dailyCap});
        emit CapsSet(token, perTradeCap, dailyCap);
    }

    function setPaused(bool _paused) external {
        if (msg.sender != owner && !(authorizedAgents[msg.sender] && _paused)) revert NotOwner();
        paused = _paused;
        emit PausedSet(_paused);
    }

    function setAgentAuthorization(address agent, bool authorized) external onlyOwner {
        authorizedAgents[agent] = authorized;
        emit AgentAuthorizationSet(agent, authorized);
    }

    // -------------------------------------------------------------- execution

    function spentToday(address token) public view returns (uint256) {
        DaySpend memory d = _daySpend[token];
        return d.epoch == block.timestamp / 86400 ? d.spent : 0;
    }

    /// @notice Attempt a guarded swap. Returns (true, amountOut) on success.
    /// On refusal, emits Refused with the typed reason and returns
    /// (false, 0) without reverting, so the receipt persists.
    function trySwap(address tokenIn, uint256 amountIn, uint256 minOut) external returns (bool ok, uint256 amountOut) {
        if (!authorizedAgents[msg.sender]) revert NotAuthorizedAgent(msg.sender);
        try this.executeSwap(msg.sender, tokenIn, amountIn, minOut) returns (uint256 out) {
            return (true, out);
        } catch (bytes memory err) {
            emit Refused(msg.sender, tokenIn, amountIn, _selector(err));
            return (false, 0);
        }
    }

    /// @notice The enforcing path. External so trySwap can catch its reverts;
    /// restricted to self-calls.
    function executeSwap(address agent, address tokenIn, uint256 amountIn, uint256 minOut)
        external
        returns (uint256 amountOut)
    {
        if (msg.sender != address(this)) revert NotOwner();
        if (!configured) revert NotConfigured();
        if (paused) revert MandatePaused();
        if (cooldownSeconds > 0 && lastSwapAt != 0 && block.timestamp < lastSwapAt + cooldownSeconds) {
            revert CooldownActive(lastSwapAt + cooldownSeconds);
        }

        Caps memory caps = capsOf[tokenIn];
        if (amountIn > caps.perTradeCap) revert PerTradeCapExceeded(amountIn, caps.perTradeCap);
        uint256 projected = spentToday(tokenIn) + amountIn;
        if (projected > caps.dailyCap) revert DailyCapExceeded(projected, caps.dailyCap);

        IERC20Hts token = IERC20Hts(tokenIn);
        if (!token.transferFrom(agent, address(this), amountIn)) revert TransferFailed();
        if (!token.approve(address(pool), amountIn)) revert TransferFailed();
        amountOut = pool.swap(tokenIn, amountIn, minOut, agent);

        DaySpend storage d = _daySpend[tokenIn];
        uint256 epoch = block.timestamp / 86400;
        if (d.epoch != epoch) {
            d.epoch = epoch;
            d.spent = 0;
        }
        d.spent += amountIn;
        lastSwapAt = block.timestamp;

        emit Allowed(agent, tokenIn, amountIn, amountOut, d.spent);
    }

    function _selector(bytes memory err) internal pure returns (bytes4 sel) {
        if (err.length < 4) return bytes4(0);
        assembly {
            sel := mload(add(err, 32))
        }
    }
}
