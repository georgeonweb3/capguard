// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";

import {CapGuardHook} from "../src/CapGuardHook.sol";
import {AgentVault} from "../src/AgentVault.sol";

/// @notice Runs the Dec 3 gate on Sepolia: one allowed swap (50 mUSDC) and
/// one refused swap (500 mUSDC, over the 100 mUSDC per-trade cap). The
/// refusal lands as a SwapRefused receipt in a successful vault tx.
contract DemoSwaps is Script {
    uint256 internal constant USDC = 1e6;

    function run() external {
        string memory json = vm.readFile("./deployments/sepolia.json");
        address hook = vm.parseJsonAddress(json, ".hook");
        address vaultAddr = vm.parseJsonAddress(json, ".vault");
        address usdc = vm.parseJsonAddress(json, ".usdc");
        address tok = vm.parseJsonAddress(json, ".tok");
        bool usdcIs0 = vm.parseJsonBool(json, ".usdcIs0");

        (Currency c0, Currency c1) =
            usdcIs0 ? (Currency.wrap(usdc), Currency.wrap(tok)) : (Currency.wrap(tok), Currency.wrap(usdc));
        PoolKey memory key = PoolKey({currency0: c0, currency1: c1, fee: 3000, tickSpacing: 60, hooks: CapGuardHook(hook)});
        AgentVault vault = AgentVault(vaultAddr);

        uint256 pk = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(pk);

        AgentVault.SwapRequest[] memory allowReq = new AgentVault.SwapRequest[](1);
        allowReq[0] = AgentVault.SwapRequest({key: key, params: _exactIn(usdcIs0, 50 * USDC)});
        bool[] memory allowOk = vault.executeSwaps(allowReq);
        console.log("allow swap succeeded:", allowOk[0]);

        AgentVault.SwapRequest[] memory refuseReq = new AgentVault.SwapRequest[](1);
        refuseReq[0] = AgentVault.SwapRequest({key: key, params: _exactIn(usdcIs0, 500 * USDC)});
        bool[] memory refuseOk = vault.executeSwaps(refuseReq);
        console.log("refuse swap succeeded (want false):", refuseOk[0]);

        vm.stopBroadcast();
    }

    function _exactIn(bool usdcIs0, uint256 amount) internal pure returns (SwapParams memory) {
        return SwapParams({
            zeroForOne: usdcIs0,
            amountSpecified: -int256(amount),
            sqrtPriceLimitX96: usdcIs0 ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
        });
    }
}
