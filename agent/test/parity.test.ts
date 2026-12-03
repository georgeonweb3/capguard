import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { checkSwap, applySwap, type MandateState } from "../src/mandate.ts";

// Replays eval/parity-vectors.json through the TS checker. The same file is
// replayed against the Solidity hook in contracts/test/Parity.t.sol, which
// is what makes the parity claim checkable from both sides.

const USDC = "0x00000000000000000000000000000000000000a1";
const TOK = "0x00000000000000000000000000000000000000b2";
const POOL = "0xpool01";
const NOW = 1_700_000_000;

const data = JSON.parse(readFileSync(new URL("../../eval/parity-vectors.json", import.meta.url), "utf8"));

test("parity vectors replay identically in TS", () => {
  let checked = 0;
  for (const vec of data.vectors) {
    let state: MandateState = {
      configured: true,
      paused: vec.paused,
      expiresAt: vec.expiresAt,
      cooldownSeconds: vec.cooldownSeconds,
      maxSlippageBps: vec.maxSlippageBps,
      caps: new Map([[USDC, { perTradeCap: BigInt(vec.perTradeCap), dailyCap: BigInt(vec.dailyCap) }]]),
      allowedPools: new Set([POOL]),
      allowedCurrencies: new Set([USDC, TOK]),
      spentToday: new Map(),
      lastSwapAt: 0,
    };
    let now = NOW;
    let epoch = Math.floor(now / 86400);
    for (const step of vec.sequence) {
      now += step.dtSeconds;
      const nowEpoch = Math.floor(now / 86400);
      if (nowEpoch !== epoch) {
        epoch = nowEpoch;
        state = { ...state, spentToday: new Map() };
      }
      const proposal = {
        poolId: POOL,
        currencyIn: USDC,
        currencyOut: TOK,
        spend: BigInt(step.spend),
        tickMove: step.hasTickMove ? step.tickMove : undefined,
        now,
      };
      const verdict = checkSwap(state, proposal);
      assert.equal(verdict.allowed, step.allowed, `vector ${vec.id} verdict`);
      assert.equal(verdict.allowed ? "" : verdict.reason, step.reason, `vector ${vec.id} reason`);
      if (verdict.allowed) state = applySwap(state, proposal);
      checked++;
    }
  }
  assert.ok(checked > 200);
});
