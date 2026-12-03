// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {HookMiner} from "v4-periphery/test/shared/HookMiner.sol";

import {CapGuardHook} from "../src/CapGuardHook.sol";
import {MandateRegistry} from "../src/MandateRegistry.sol";
import {AgentVault} from "../src/AgentVault.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {PoolSeeder} from "../src/PoolSeeder.sol";

/// @notice Deploys CapGuard to Ethereum Sepolia: registry, mined hook,
/// vault, demo pool with seeded liquidity, mandate for the deployer-as-agent.
/// Writes deployments/sepolia.json for DemoSwaps.s.sol and the demo page.
contract Deploy is Script {
    using PoolIdLibrary for PoolKey;

    // Uniswap v4 canonical deployments, Ethereum Sepolia (11155111).
    address internal constant POOL_MANAGER = 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543;
    // Verified 2026-12-03 against Uniswap docs v4 deployments (Sepolia):
    // Universal Router 0x3A9D48AB9751398BbFa63ad67599Bb04e4BdF98b,
    // UR 2.1.2 0x7E4f6c5e954Da5c61B3423D81E2277431Ac043f3,
    // Quoter 0x68aFa8b853cAa7a2D40B0F6AEE5C4DbC147C8244. Env can override.
    address internal constant UNIVERSAL_ROUTER = 0x3A9D48AB9751398BbFa63ad67599Bb04e4BdF98b;
    address internal constant UNIVERSAL_ROUTER_212 = 0x7E4f6c5e954Da5c61B3423D81E2277431Ac043f3;
    address internal constant V4_QUOTER = 0x68aFa8b853cAa7a2D40B0F6AEE5C4DbC147C8244;
    address internal constant CREATE2_PROXY = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    uint256 internal constant USDC = 1e6;
    uint256 internal constant TOK = 1e18;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        require(POOL_MANAGER.code.length > 0, "PoolManager not found on this chain");

        vm.startBroadcast(pk);

        MandateRegistry registry = new MandateRegistry(deployer, 1 hours);

        uint160 flags = uint160(Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG);
        bytes memory constructorArgs = abi.encode(IPoolManager(POOL_MANAGER), registry, deployer);
        (address hookAddress, bytes32 salt) =
            HookMiner.find(CREATE2_PROXY, flags, type(CapGuardHook).creationCode, constructorArgs);
        CapGuardHook hook = _deployHook(salt, constructorArgs);
        require(address(hook) == hookAddress, "hook address mismatch");
        registry.setHook(address(hook));

        AgentVault vault = new AgentVault(IPoolManager(POOL_MANAGER), registry, address(hook), deployer);
        PoolSeeder seeder = new PoolSeeder(IPoolManager(POOL_MANAGER));
        MockERC20 usdc = new MockERC20("Mock USDC", "mUSDC", 6);
        MockERC20 tok = new MockERC20("Mock Token", "mTOK", 18);

        hook.setRouterTrust(address(vault), true);
        address universalRouter = vm.envOr("UNIVERSAL_ROUTER_SEPOLIA", UNIVERSAL_ROUTER);
        if (universalRouter != address(0) && universalRouter.code.length > 0) {
            hook.setRouterTrust(universalRouter, true);
        }
        if (UNIVERSAL_ROUTER_212.code.length > 0) hook.setRouterTrust(UNIVERSAL_ROUTER_212, true);
        address quoter = vm.envOr("V4_QUOTER_SEPOLIA", V4_QUOTER);
        if (quoter != address(0) && quoter.code.length > 0) hook.setQuoterTrust(quoter, true);

        bool usdcIs0 = address(usdc) < address(tok);
        (Currency c0, Currency c1) =
            usdcIs0 ? (Currency.wrap(address(usdc)), Currency.wrap(address(tok))) : (Currency.wrap(address(tok)), Currency.wrap(address(usdc)));
        PoolKey memory key = PoolKey({currency0: c0, currency1: c1, fee: 3000, tickSpacing: 60, hooks: hook});
        uint160 sqrtPrice = usdcIs0 ? uint160(1e6 * (uint256(1) << 96)) : uint160((uint256(1) << 96) / 1e6);
        IPoolManager(POOL_MANAGER).initialize(key, sqrtPrice);

        usdc.mint(deployer, 1e12 * USDC);
        tok.mint(deployer, 1e12 * TOK);
        usdc.approve(address(seeder), type(uint256).max);
        tok.approve(address(seeder), type(uint256).max);
        (int24 lo, int24 hi) = usdcIs0 ? (int24(240000), int24(312000)) : (int24(-312000), int24(-240000));
        seeder.addLiquidity(key, lo, hi, 1e21);

        // Mandate for the deployer acting as the demo agent.
        registry.setMandate(deployer, 0, 0, 500);
        registry.setCaps(deployer, Currency.wrap(address(usdc)), 100 * USDC, 250 * USDC);
        registry.setCaps(deployer, Currency.wrap(address(tok)), 100 * TOK, 250 * TOK);
        registry.setPoolAllowed(deployer, key.toId(), true);
        registry.setCurrencyAllowed(deployer, Currency.wrap(address(usdc)), true);
        registry.setCurrencyAllowed(deployer, Currency.wrap(address(tok)), true);
        vault.setAgentAuthorization(deployer, true);

        usdc.approve(address(vault), 10_000 * USDC);
        tok.approve(address(vault), 10_000 * TOK);
        vault.deposit(deployer, Currency.wrap(address(usdc)), 10_000 * USDC);
        vault.deposit(deployer, Currency.wrap(address(tok)), 10_000 * TOK);

        vm.stopBroadcast();

        string memory json = "deployment";
        vm.serializeAddress(json, "poolManager", POOL_MANAGER);
        vm.serializeAddress(json, "registry", address(registry));
        vm.serializeAddress(json, "hook", address(hook));
        vm.serializeAddress(json, "vault", address(vault));
        vm.serializeAddress(json, "seeder", address(seeder));
        vm.serializeAddress(json, "usdc", address(usdc));
        vm.serializeAddress(json, "tok", address(tok));
        vm.serializeAddress(json, "agent", deployer);
        vm.serializeBool(json, "usdcIs0", usdcIs0);
        string memory out = vm.serializeBytes32(json, "poolId", PoolId.unwrap(key.toId()));
        vm.writeJson(out, "./deployments/sepolia.json");

        console.log("registry", address(registry));
        console.log("hook", address(hook));
        console.log("vault", address(vault));
        console.log("usdc", address(usdc));
        console.log("tok", address(tok));
        console.log("usdcIs0", usdcIs0);
    }

    function _deployHook(bytes32 salt, bytes memory constructorArgs) internal returns (CapGuardHook) {
        bytes memory initcode = abi.encodePacked(type(CapGuardHook).creationCode, constructorArgs);
        (bool ok, bytes memory ret) = CREATE2_PROXY.call(abi.encodePacked(salt, initcode));
        require(ok, "hook deploy failed");
        return CapGuardHook(address(uint160(bytes20(ret))));
    }
}
