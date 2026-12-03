// Generates deterministic parity vectors pinning agent/src/mandate.ts to
// the Solidity enforcement (CapGuardHook + MandateRegistry). Run:
//   node eval/gen-parity-vectors.ts
// Output: eval/parity-vectors.json, consumed by
// contracts/test/Parity.t.sol and agent/test/parity.test.ts.

import { writeFileSync } from "node:fs";
import { checkSwap, applySwap, type MandateState } from "../agent/src/mandate.ts";

// mulberry32 — tiny deterministic PRNG.
function rng(seed: number) {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const USDC = "0x00000000000000000000000000000000000000a1";
const TOK = "0x00000000000000000000000000000000000000b2";
const POOL = "0xpool01";
const NOW = 1_700_000_000;

interface Vector {
  id: number;
  perTradeCap: string;
  dailyCap: string;
  cooldownSeconds: number;
  maxSlippageBps: number;
  paused: boolean;
  expiresAt: number;
  sequence: { spend: string; tickMove: number; hasTickMove: boolean; dtSeconds: number; allowed: boolean; reason: string }[];
}

const rand = rng(20261203);
const vectors: Vector[] = [];

for (let v = 0; v < 40; v++) {
  const perTradeCap = BigInt(10 + Math.floor(rand() * 190)); // 10..199
  const dailyCap = perTradeCap + BigInt(Math.floor(rand() * 300));
  const cooldownSeconds = [0, 0, 60, 3600][Math.floor(rand() * 4)];
  // Slippage is excluded from parity vectors: on-chain tick move is
  // path-dependent, so a TS slippage refusal cannot be replayed exactly,
  // and the divergence cascades into cooldown/daily state. Slippage parity
  // is covered by unit tests on both sides instead.
  const maxSlippageBps = 0;
  const paused = rand() < 0.1;
  const expiresAt = rand() < 0.1 ? NOW - 10 : 0;

  let state: MandateState = {
    configured: true,
    paused,
    expiresAt,
    cooldownSeconds,
    maxSlippageBps,
    caps: new Map([[USDC, { perTradeCap, dailyCap }]]),
    allowedPools: new Set([POOL]),
    allowedCurrencies: new Set([USDC, TOK]),
    spentToday: new Map(),
    lastSwapAt: 0,
  };

  const sequence: Vector["sequence"] = [];
  let now = NOW;
  let epoch = Math.floor(now / 86400);
  const steps = 5 + Math.floor(rand() * 5);
  for (let s = 0; s < steps; s++) {
    const dt = [0, 30, 4000][Math.floor(rand() * 3)];
    now += dt;
    // Mirror the registry's lazy-epoch daily reset.
    const nowEpoch = Math.floor(now / 86400);
    if (nowEpoch !== epoch) {
      epoch = nowEpoch;
      state = { ...state, spentToday: new Map() };
    }
    // Skew small so sequences accumulate into the daily cap instead of
    // dying on the per-trade cap every step. Minimum 1: PoolManager itself
    // rejects zero-amount swaps, which is outside CapGuard's parity scope.
    const spend = BigInt(1 + Math.floor(rand() * rand() * 250));
    const tickMove = null;
    const verdict = checkSwap(state, {
      poolId: POOL,
      currencyIn: USDC,
      currencyOut: TOK,
      spend,
      tickMove: tickMove ?? undefined,
      now,
    });
    sequence.push({
      spend: spend.toString(),
      tickMove: tickMove ?? 0,
      hasTickMove: tickMove !== null,
      dtSeconds: dt,
      allowed: verdict.allowed,
      reason: verdict.allowed ? "" : (verdict.reason as string),
    });
    if (verdict.allowed) {
      state = applySwap(state, { poolId: POOL, currencyIn: USDC, currencyOut: TOK, spend, now });
    }
  }

  vectors.push({
    id: v,
    perTradeCap: perTradeCap.toString(),
    dailyCap: dailyCap.toString(),
    cooldownSeconds,
    maxSlippageBps,
    paused,
    expiresAt,
    sequence,
  });
}

writeFileSync(new URL("./parity-vectors.json", import.meta.url), JSON.stringify({ generated: "2026-12-03", seed: 20261203, vectors }, null, 2));
console.log(`wrote ${vectors.length} parity vectors`);
