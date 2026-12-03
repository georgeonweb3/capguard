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

/// @notice Refuse-only completion if DemoSwaps broadcast landed the allow
/// swap but not the refuse swap.
contract DemoRefuse is Script {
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

        AgentVault.SwapRequest[] memory refuseReq = new AgentVault.SwapRequest[](1);
        refuseReq[0] = AgentVault.SwapRequest({
            key: key,
            params: SwapParams({
                zeroForOne: usdcIs0,
                amountSpecified: -int256(500 * USDC),
                sqrtPriceLimitX96: usdcIs0 ? TickMath.MIN_SQRT_PRICE + 1 : TickMath.MAX_SQRT_PRICE - 1
            })
        });
        bool[] memory refuseOk = vault.executeSwaps(refuseReq);
        console.log("refuse swap succeeded (want false):", refuseOk[0]);

        vm.stopBroadcast();
    }
}
