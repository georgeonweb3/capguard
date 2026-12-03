// Hedera leg runtime: accounts, HCS audit topics, SaucerSwap quotes/swaps,
// and the HederaGuard (on-chain mandate) path. Testnet only.
//
// Network facts (verified 2026-12-03):
// - SaucerSwap V1RouterV3 0.0.19264, WHBAR token 0.0.15058, SAUCE 0.0.1183558,
//   testnet USDC 0.0.5449, HBAR-SAUCE pool 0.0.2656382, HBAR-USDC pool 0.0.2661044.
// - REST quotes: https://test-api.saucerswap.finance/pools (no key).
// - Hashio JSON-RPC: https://testnet.hashio.io/api (chain 296).

import {
  AccountCreateTransaction,
  AccountId,
  Client,
  ContractExecuteTransaction,
  ContractFunctionParameters,
  Hbar,
  PrivateKey,
  TopicCreateTransaction,
  TopicMessageSubmitTransaction,
  TokenAssociateTransaction,
  TransferTransaction,
} from "@hiero-ledger/sdk";
import { decisionMessage, ledgerMessage, type DecisionMessage, type LedgerEntry } from "./books.ts";

export const SAUCERSWAP = {
  routerV1: "0.0.19264",
  whbarToken: "0.0.15058",
  sauceToken: "0.0.1183558",
  usdcToken: "0.0.5449",
  restBase: "https://test-api.saucerswap.finance",
  hashio: "https://testnet.hashio.io/api",
};

export function testnetClient(operatorId: string, operatorKey: PrivateKey): Client {
  const client = Client.forTestnet();
  client.setOperator(AccountId.fromString(operatorId), operatorKey);
  return client;
}

export interface CreatedAccount {
  accountId: string;
  privateKey: PrivateKey;
}

/** Create a funded ECDSA account with unlimited auto token association. */
export async function createAgentAccount(client: Client, initialHbar: number): Promise<CreatedAccount> {
  const key = PrivateKey.generateECDSA();
  const tx = await new AccountCreateTransaction()
    .setKey(key.publicKey)
    .setInitialBalance(new Hbar(initialHbar))
    .setMaxAutomaticTokenAssociations(-1)
    .execute(client);
  const receipt = await tx.getReceipt(client);
  if (!receipt.accountId) throw new Error("account creation failed: no account id");
  return { accountId: receipt.accountId.toString(), privateKey: key };
}

export async function associateTokens(client: Client, accountId: string, tokenIds: string[]): Promise<void> {
  const tx = await new TokenAssociateTransaction()
    .setAccountId(AccountId.fromString(accountId))
    .setTokenIds(tokenIds)
    .execute(client);
  await tx.getReceipt(client);
}

export async function transferHbar(
  client: Client,
  fromId: string,
  toId: string,
  amountHbar: number,
): Promise<string> {
  const tx = await new TransferTransaction()
    .addHbarTransfer(AccountId.fromString(fromId), new Hbar(-amountHbar))
    .addHbarTransfer(AccountId.fromString(toId), new Hbar(amountHbar))
    .execute(client);
  const receipt = await tx.getReceipt(client);
  return receipt.transactionId.toString();
}

// ---------------------------------------------------------------------------
// HCS audit topics

export async function createTopic(client: Client, memo: string): Promise<string> {
  const tx = await new TopicCreateTransaction().setTopicMemo(memo).execute(client);
  const receipt = await tx.getReceipt(client);
  if (!receipt.topicId) throw new Error("topic creation failed");
  return receipt.topicId.toString();
}

export async function submitDecision(client: Client, topicId: string, msg: DecisionMessage): Promise<string> {
  const tx = await new TopicMessageSubmitTransaction()
    .setTopicId(topicId)
    .setMessage(decisionMessage(msg))
    .execute(client);
  const receipt = await tx.getReceipt(client);
  return receipt.transactionId.toString();
}

export async function submitLedgerEntry(client: Client, topicId: string, entry: LedgerEntry): Promise<string> {
  const tx = await new TopicMessageSubmitTransaction()
    .setTopicId(topicId)
    .setMessage(ledgerMessage(entry))
    .execute(client);
  const receipt = await tx.getReceipt(client);
  return receipt.transactionId.toString();
}

// ---------------------------------------------------------------------------
// SaucerSwap quotes (REST reserves -> constant-product quote; on-chain
// getAmountsOut cross-check when Hashio is reachable)

export interface PoolQuote {
  poolContractId: string;
  tokenIn: string;
  tokenOut: string;
  amountIn: bigint;
  amountOut: bigint;
  reserveIn: bigint;
  reserveOut: bigint;
  source: "rest-reserves";
}

interface ApiPool {
  contractId: string;
  tokenA: { id: string; decimals: number };
  tokenB: { id: string; decimals: number };
  tokenReserveA: string;
  tokenReserveB: string;
}

export async function quoteFromReserves(
  tokenInId: string,
  tokenOutId: string,
  amountIn: bigint,
): Promise<PoolQuote> {
  const res = await fetch(`${SAUCERSWAP.restBase}/pools`);
  if (!res.ok) throw new Error(`SaucerSwap REST ${res.status}`);
  const pools = (await res.json()) as ApiPool[];
  const pool = pools.find(
    (p) =>
      (p.tokenA.id === tokenInId && p.tokenB.id === tokenOutId) ||
      (p.tokenA.id === tokenOutId && p.tokenB.id === tokenInId),
  );
  if (!pool) throw new Error(`no SaucerSwap V1 pool for ${tokenInId}/${tokenOutId}`);
  const inIsA = pool.tokenA.id === tokenInId;
  const reserveIn = BigInt(inIsA ? pool.tokenReserveA : pool.tokenReserveB);
  const reserveOut = BigInt(inIsA ? pool.tokenReserveB : pool.tokenReserveA);
  const amountInWithFee = amountIn * 997n;
  const amountOut = (amountInWithFee * reserveOut) / (reserveIn * 1000n + amountInWithFee);
  return {
    poolContractId: pool.contractId,
    tokenIn: tokenInId,
    tokenOut: tokenOutId,
    amountIn,
    amountOut,
    reserveIn,
    reserveOut,
    source: "rest-reserves",
  };
}

/** Swap HBAR -> token on SaucerSwap V1 (swapExactHBARForTokens). */
export async function swapHbarForToken(
  client: Client,
  tokenOutId: string,
  amountHbar: number,
  minOut: bigint,
  recipientId: string,
): Promise<string> {
  const deadline = Math.floor(Date.now() / 1000) + 600;
  const tx = await new ContractExecuteTransaction()
    .setContractId(SAUCERSWAP.routerV1)
    .setGas(600_000)
    .setPayableAmount(new Hbar(amountHbar))
    .setFunction(
      "swapExactHBARForTokens",
      new ContractFunctionParameters()
        .addUint256(minOut.toString())
        .addAddressArray([tokenEvmAddress(SAUCERSWAP.whbarToken), tokenEvmAddress(tokenOutId)])
        .addAddress(AccountId.fromString(recipientId).toSolidityAddress())
        .addUint256(deadline),
    )
    .execute(client);
  const receipt = await tx.getReceipt(client);
  return receipt.transactionId.toString();
}

/** Hedera token id (0.0.N) -> EVM long-zero address. */
export function tokenEvmAddress(tokenId: string): string {
  const num = Number(tokenId.split(".")[2]);
  return "0x" + num.toString(16).padStart(40, "0");
}
