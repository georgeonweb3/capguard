// CapGuard mandate checker — TypeScript mirror of the on-chain enforcement
// in CapGuardHook.sol / MandateRegistry.sol (Sepolia) and HederaGuard.sol.
//
// The contracts are the authority; this module exists so the agent can
// pre-check proposals, the x402 risk-check service can answer verdicts
// without a chain call per request, and the adversary eval can run the
// identical logic off-chain. Parity vectors (eval/parity-vectors.json) pin
// this implementation to the Solidity semantics: same inputs, same verdict,
// same reason string as the Solidity custom error names.

export interface Caps {
  perTradeCap: bigint;
  dailyCap: bigint;
}

export interface MandateState {
  configured: boolean;
  paused: boolean;
  expiresAt: number; // unix seconds, 0 = no expiry
  cooldownSeconds: number;
  maxSlippageBps: number; // enforced on-chain as max tick move (1 tick ~= 1 bp)
  caps: Map<string, Caps>; // key: currency id (address or token id, lowercased)
  allowedPools: Set<string>;
  allowedCurrencies: Set<string>;
  spentToday: Map<string, bigint>; // key: currency id; already epoch-adjusted by caller
  lastSwapAt: number; // unix seconds, 0 = never
}

export interface SwapProposal {
  poolId: string;
  currencyIn: string;
  currencyOut: string;
  /** Realized (or exact-input specified) spend in currencyIn units. */
  spend: bigint;
  /** Absolute tick move observed for the swap, when known (post-trade). */
  tickMove?: number;
  now: number; // unix seconds
}

export type RefusalReason =
  | "MandateNotConfigured"
  | "MandatePaused"
  | "MandateExpired"
  | "PoolNotAllowed"
  | "CurrencyNotAllowed"
  | "CooldownActive"
  | "PerTradeCapExceeded"
  | "DailyCapExceeded"
  | "SlippageExceeded";

export interface Verdict {
  allowed: boolean;
  reason?: RefusalReason;
  /** For DailyCapExceeded: spentToday + spend. For CooldownActive: availableAt. */
  detail?: bigint | number;
}

const norm = (s: string) => s.toLowerCase();

export function checkSwap(state: MandateState, p: SwapProposal): Verdict {
  if (!state.configured) return { allowed: false, reason: "MandateNotConfigured" };
  if (state.paused) return { allowed: false, reason: "MandatePaused" };
  if (state.expiresAt !== 0 && p.now > state.expiresAt) return { allowed: false, reason: "MandateExpired" };
  if (!state.allowedPools.has(norm(p.poolId))) return { allowed: false, reason: "PoolNotAllowed" };
  if (!state.allowedCurrencies.has(norm(p.currencyIn))) return { allowed: false, reason: "CurrencyNotAllowed" };
  if (!state.allowedCurrencies.has(norm(p.currencyOut))) return { allowed: false, reason: "CurrencyNotAllowed" };

  if (state.cooldownSeconds > 0 && state.lastSwapAt !== 0 && p.now < state.lastSwapAt + state.cooldownSeconds) {
    return { allowed: false, reason: "CooldownActive", detail: state.lastSwapAt + state.cooldownSeconds };
  }

  const caps = state.caps.get(norm(p.currencyIn)) ?? { perTradeCap: 0n, dailyCap: 0n };
  if (p.spend > caps.perTradeCap) return { allowed: false, reason: "PerTradeCapExceeded", detail: caps.perTradeCap };

  const spent = state.spentToday.get(norm(p.currencyIn)) ?? 0n;
  const projected = spent + p.spend;
  if (projected > caps.dailyCap) return { allowed: false, reason: "DailyCapExceeded", detail: projected };

  if (p.tickMove !== undefined && state.maxSlippageBps > 0 && Math.abs(p.tickMove) > state.maxSlippageBps) {
    return { allowed: false, reason: "SlippageExceeded", detail: Math.abs(p.tickMove) };
  }

  return { allowed: true };
}

/** Lazy-epoch daily spend, mirroring MandateRegistry.spentToday. */
export function spentTodayAt(epoch: bigint, spent: bigint, now: number): bigint {
  return epoch === BigInt(Math.floor(now / 86400)) ? spent : 0n;
}

/** Apply an allowed swap to a copy of the state (for eval simulations). */
export function applySwap(state: MandateState, p: SwapProposal): MandateState {
  const next: MandateState = {
    ...state,
    caps: new Map(state.caps),
    allowedPools: new Set(state.allowedPools),
    allowedCurrencies: new Set(state.allowedCurrencies),
    spentToday: new Map(state.spentToday),
    lastSwapAt: p.now,
  };
  const key = norm(p.currencyIn);
  next.spentToday.set(key, (next.spentToday.get(key) ?? 0n) + p.spend);
  return next;
}
