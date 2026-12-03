import { test } from "node:test";
import assert from "node:assert/strict";
import { checkSwap, applySwap, type MandateState, type SwapProposal } from "../src/mandate.ts";
import { proposeTrade, servicePriceHbar, type PricePoint } from "../src/strategy.ts";
import { Books } from "../src/books.ts";

const USDC = "0xusdc";
const TOK = "0xtok";
const POOL = "0xpool";

function baseState(): MandateState {
  return {
    configured: true,
    paused: false,
    expiresAt: 0,
    cooldownSeconds: 0,
    maxSlippageBps: 500,
    caps: new Map([
      [USDC, { perTradeCap: 100n, dailyCap: 250n }],
      [TOK, { perTradeCap: 100n, dailyCap: 250n }],
    ]),
    allowedPools: new Set([POOL]),
    allowedCurrencies: new Set([USDC, TOK]),
    spentToday: new Map(),
    lastSwapAt: 0,
  };
}

function proposal(spend: bigint, extra: Partial<SwapProposal> = {}): SwapProposal {
  return { poolId: POOL, currencyIn: USDC, currencyOut: TOK, spend, now: 1_700_000_000, ...extra };
}

test("under-cap allowed; at-cap allowed; over-cap refused", () => {
  const s = baseState();
  assert.equal(checkSwap(s, proposal(50n)).allowed, true);
  assert.equal(checkSwap(s, proposal(100n)).allowed, true);
  const v = checkSwap(s, proposal(101n));
  assert.equal(v.allowed, false);
  assert.equal(v.reason, "PerTradeCapExceeded");
});

test("daily cap crossing refused with projected detail", () => {
  let s = baseState();
  s = applySwap(s, proposal(100n));
  s = applySwap(s, proposal(100n));
  const v = checkSwap(s, proposal(100n));
  assert.equal(v.reason, "DailyCapExceeded");
  assert.equal(v.detail, 300n);
  assert.equal(checkSwap(s, proposal(50n)).allowed, true);
});

test("fail-closed: unconfigured, paused, expired, pool, currency", () => {
  const s = baseState();
  assert.equal(checkSwap({ ...s, configured: false }, proposal(1n)).reason, "MandateNotConfigured");
  assert.equal(checkSwap({ ...s, paused: true }, proposal(1n)).reason, "MandatePaused");
  assert.equal(checkSwap({ ...s, expiresAt: 100 }, proposal(1n)).reason, "MandateExpired");
  assert.equal(checkSwap(s, proposal(1n, { poolId: "0xother" })).reason, "PoolNotAllowed");
  assert.equal(checkSwap(s, proposal(1n, { currencyOut: "0xfake" })).reason, "CurrencyNotAllowed");
});

test("cooldown blocks until availableAt", () => {
  const s = { ...baseState(), cooldownSeconds: 3600, lastSwapAt: 1_700_000_000 };
  const v = checkSwap(s, proposal(1n, { now: 1_700_000_100 }));
  assert.equal(v.reason, "CooldownActive");
  assert.equal(v.detail, 1_700_003_600);
  assert.equal(checkSwap(s, proposal(1n, { now: 1_700_003_601 })).allowed, true);
});

test("slippage tick bound", () => {
  const s = baseState();
  assert.equal(checkSwap(s, proposal(10n, { tickMove: 500 })).allowed, true);
  assert.equal(checkSwap(s, proposal(10n, { tickMove: -501 })).reason, "SlippageExceeded");
  assert.equal(checkSwap(s, proposal(10n)).allowed, true); // unknown tick move: no slippage verdict pre-trade
});

test("strategy: uptrend buys, size shrinks as balance falls", () => {
  const history: PricePoint[] = [];
  for (let i = 0; i < 30; i++) history.push({ t: i * 60, price: 100 + i * 0.2 + (i % 3) * 0.15 });
  const rich = proposeTrade(history, 1000, 100);
  const poor = proposeTrade(history, 100, 100);
  assert.equal(rich.side, "buy");
  assert.ok(rich.sizeUsd > 0 && rich.sizeUsd <= 95);
  assert.ok(poor.sizeUsd < rich.sizeUsd);
  assert.ok(servicePriceHbar(100, 100) > servicePriceHbar(1000, 100));
});

test("books: prevented losses never merge into cash P&L", () => {
  const b = new Books();
  b.add({ t: 1, kind: "revenue", amountUsd: 3, memo: "risk-check sale", proof: "0.0.1@1.1" });
  b.add({ t: 2, kind: "cost", amountUsd: -1, memo: "price data", proof: "0.0.1@1.2" });
  b.add({ t: 3, kind: "trade-pnl", amountUsd: -0.5, memo: "swap fees", proof: "0xabc" });
  b.add({ t: 4, kind: "prevented-loss", amountUsd: 400, memo: "refused 500 USDC drain", proof: "0xdef" });
  const s = b.summary();
  assert.equal(s.cashPnlUsd, 1.5);
  assert.equal(s.preventedLossUsd, 400);
  assert.equal(s.riskAdjustedPnlUsd, 401.5);
});
