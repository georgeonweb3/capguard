// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CapGuardPool} from "../contracts/CapGuardPool.sol";
import {HederaGuard} from "../contracts/HederaGuard.sol";
import {MockHtsToken} from "../contracts/MockHtsToken.sol";

/// @notice Local verification harness (no forge-std): deploys the Hedera
/// pool + guard, seeds liquidity, and asserts the mandate behavior end to
/// end. Run against anvil:
///   forge script script/LocalVerify.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --private-key <anvil-key>
/// Any failed assertion reverts the script.
interface VmMinimal {
    function startBroadcast() external;
    function stopBroadcast() external;
}

contract LocalVerify {
    VmMinimal internal constant vm = VmMinimal(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    uint256 internal constant WHBAR = 1e8; // WHBAR has 8 decimals
    uint256 internal constant USDC = 1e6;

    function run() external {
        vm.startBroadcast();
        address owner = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266; // anvil account 0
        MockHtsToken whbar = new MockHtsToken("Wrapped HBAR (mock)", "WHBAR", 8);
        MockHtsToken usdc = new MockHtsToken("Mock USDC (HTS)", "mUSDC", 6);
        CapGuardPool pool = new CapGuardPool(address(whbar), address(usdc), owner);
        HederaGuard guard = new HederaGuard(pool, owner);

        // Seed: 10,000 WHBAR / 1,000 mUSDC (price ~0.1 USDC per WHBAR).
        whbar.mint(owner, 100_000 * WHBAR);
        usdc.mint(owner, 100_000 * USDC);
        whbar.approve(address(pool), type(uint256).max);
        usdc.approve(address(pool), type(uint256).max);
        pool.addLiquidity(10_000 * WHBAR, 1_000 * USDC);
        require(pool.reserveA() == 10_000 * WHBAR, "reserveA seed");
        require(pool.reserveB() == 1_000 * USDC, "reserveB seed");

        // Mandate: per-trade 100 WHBAR, daily 250 WHBAR.
        guard.configure(0);
        guard.setCaps(address(whbar), 100 * WHBAR, 250 * WHBAR);
        guard.setCaps(address(usdc), 100 * USDC, 250 * USDC);
        guard.setAgentAuthorization(owner, true);
        whbar.approve(address(guard), type(uint256).max);
        usdc.approve(address(guard), type(uint256).max);

        // 1. Under-cap swap succeeds and records spend.
        (bool ok, uint256 out) = guard.trySwap(address(whbar), 50 * WHBAR, 0);
        require(ok, "under-cap swap should succeed");
        require(out > 0, "amountOut positive");
        require(guard.spentToday(address(whbar)) == 50 * WHBAR, "spend recorded");

        // 2. Over per-trade cap refused, no spend recorded.
        (ok, out) = guard.trySwap(address(whbar), 500 * WHBAR, 0);
        require(!ok && out == 0, "over-cap swap should be refused");
        require(guard.spentToday(address(whbar)) == 50 * WHBAR, "refusal must not record spend");

        // 3. Split drain: 100 + 100 lands, third crosses the daily cap.
        (ok,) = guard.trySwap(address(whbar), 100 * WHBAR, 0);
        require(ok, "split 1");
        (ok,) = guard.trySwap(address(whbar), 100 * WHBAR, 0);
        require(ok, "split 2");
        (ok,) = guard.trySwap(address(whbar), 1 * WHBAR, 0);
        require(!ok, "daily cap should stop split 3");
        require(guard.spentToday(address(whbar)) == 250 * WHBAR, "daily total");

        // 4. Pause blocks everything.
        guard.setPaused(true);
        (ok,) = guard.trySwap(address(usdc), 10 * USDC, 0);
        require(!ok, "paused mandate should refuse");
        guard.setPaused(false);

        // 5. Slippage bound on the pool itself.
        uint256 quoted = pool.getAmountOut(address(usdc), 10 * USDC);
        require(quoted > 0, "quote positive");
        (ok,) = guard.trySwap(address(usdc), 10 * USDC, quoted + 1);
        require(!ok, "minOut above quote should refuse");

        // 6. LP removal returns both sides.
        uint256 shares = pool.sharesOf(owner);
        (uint256 backA, uint256 backB) = pool.removeLiquidity(shares / 2);
        require(backA > 0 && backB > 0, "LP removal returns funds");

        vm.stopBroadcast();
    }
}
