// Sepolia leg runtime (viem): read the mandate from MandateRegistry,
// execute swaps through AgentVault, and parse SwapAllowed / SwapRefused
// receipts. The hook is the enforcement authority; this module is transport.

import { createPublicClient, createWalletClient, http, parseAbiItem, type Address, type Hex } from "viem";
import { sepolia } from "viem/chains";
import { privateKeyToAccount } from "viem/accounts";
import type { MandateState } from "./mandate.ts";

export interface SepoliaDeployment {
  registry: Address;
  hook: Address;
  vault: Address;
  usdc: Address;
  tok: Address;
  poolId: Hex;
  poolKey: {
    currency0: Address;
    currency1: Address;
    fee: number;
    tickSpacing: number;
    hooks: Address;
  };
}

const registryAbi = [
  parseAbiItem("function mandates(address) view returns (bool configured, bool paused, uint64 expiresAt, uint32 cooldownSeconds, uint16 maxSlippageBps)"),
  parseAbiItem("function capsOf(address,address) view returns (uint256 perTradeCap, uint256 dailyCap)"),
  parseAbiItem("function spentToday(address,address) view returns (uint256)"),
  parseAbiItem("function lastSwapAt(address) view returns (uint64)"),
  parseAbiItem("function poolAllowed(address,bytes32) view returns (bool)"),
  parseAbiItem("function currencyAllowed(address,address) view returns (bool)"),
  parseAbiItem("function mandateHash(address,address) view returns (bytes32)"),
] as const;

const vaultAbi = [
  parseAbiItem(
    "function executeSwaps(((address,address,uint24,int24,address),(bool,int256,uint160))[] reqs) returns (bool[])",
  ),
  parseAbiItem("event SwapExecuted(address indexed agent, bytes32 indexed poolId, int256 amountSpecified, int128 amount0, int128 amount1)"),
  parseAbiItem("event SwapRefused(address indexed agent, bytes32 indexed poolId, bytes4 reason, int256 amountSpecified, bytes32 mandateHash)"),
] as const;

export function sepoliaClients(rpcUrl: string, privateKey: Hex) {
  const account = privateKeyToAccount(privateKey);
  const publicClient = createPublicClient({ chain: sepolia, transport: http(rpcUrl) });
  const walletClient = createWalletClient({ account, chain: sepolia, transport: http(rpcUrl) });
  return { account, publicClient, walletClient };
}

export async function readMandate(
  publicClient: ReturnType<typeof createPublicClient>,
  dep: SepoliaDeployment,
  agent: Address,
): Promise<MandateState> {
  const [m, capsUsdc, capsTok, spentUsdc, spentTok, lastSwapAt, poolOk, usdcOk, tokOk] = await Promise.all([
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "mandates", args: [agent] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "capsOf", args: [agent, dep.usdc] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "capsOf", args: [agent, dep.tok] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "spentToday", args: [agent, dep.usdc] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "spentToday", args: [agent, dep.tok] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "lastSwapAt", args: [agent] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "poolAllowed", args: [agent, dep.poolId] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "currencyAllowed", args: [agent, dep.usdc] }),
    publicClient.readContract({ address: dep.registry, abi: registryAbi, functionName: "currencyAllowed", args: [agent, dep.tok] }),
  ]);
  const allowedCurrencies = new Set<string>();
  if (usdcOk) allowedCurrencies.add(dep.usdc.toLowerCase());
  if (tokOk) allowedCurrencies.add(dep.tok.toLowerCase());
  return {
    configured: m[0],
    paused: m[1],
    expiresAt: Number(m[2]),
    cooldownSeconds: Number(m[3]),
    maxSlippageBps: Number(m[4]),
    caps: new Map([
      [dep.usdc.toLowerCase(), { perTradeCap: capsUsdc[0], dailyCap: capsUsdc[1] }],
      [dep.tok.toLowerCase(), { perTradeCap: capsTok[0], dailyCap: capsTok[1] }],
    ]),
    allowedPools: new Set(poolOk ? [dep.poolId.toLowerCase()] : []),
    allowedCurrencies,
    spentToday: new Map([
      [dep.usdc.toLowerCase(), spentUsdc],
      [dep.tok.toLowerCase(), spentTok],
    ]),
    lastSwapAt: Number(lastSwapAt),
  };
}

export interface SwapOutcome {
  txHash: Hex;
  executed: boolean;
  refusalReason?: Hex;
  mandateHash?: Hex;
}

const MIN_SQRT_PRICE = 4295128739n;
const MAX_SQRT_PRICE = 1461446703485210103287273052203988822378723970342n;

export async function executeUsdcSwap(
  clients: ReturnType<typeof sepoliaClients>,
  dep: SepoliaDeployment,
  amountUsdc: bigint,
): Promise<SwapOutcome> {
  const usdcIs0 = dep.poolKey.currency0.toLowerCase() === dep.usdc.toLowerCase();
  const req = {
    key: dep.poolKey,
    params: {
      zeroForOne: usdcIs0,
      amountSpecified: -amountUsdc,
      sqrtPriceLimitX96: usdcIs0 ? MIN_SQRT_PRICE + 1n : MAX_SQRT_PRICE - 1n,
    },
  };
  const hash = await clients.walletClient.writeContract({
    address: dep.vault,
    abi: vaultAbi,
    functionName: "executeSwaps",
    args: [[req] as never],
  });
  const receipt = await clients.publicClient.waitForTransactionReceipt({ hash });
  const { parseEventLogs } = await import("viem");
  const events = parseEventLogs({ abi: vaultAbi, logs: receipt.logs });
  const refusedEvent = events.find((e) => e.eventName === "SwapRefused");
  if (refusedEvent) {
    const args = refusedEvent.args as { reason: Hex; mandateHash: Hex };
    return { txHash: hash, executed: false, refusalReason: args.reason, mandateHash: args.mandateHash };
  }
  return { txHash: hash, executed: events.some((e) => e.eventName === "SwapExecuted") };
}
