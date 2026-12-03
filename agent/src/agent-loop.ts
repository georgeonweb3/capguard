// One agent cycle: read live price -> deterministic strategy proposal ->
// mandate pre-check -> execute under the guard -> anchor the decision to
// HCS -> update the books. The LLM never decides size or direction; it may
// narrate the cycle afterwards for the demo feed.

import { Books, type LedgerEntry } from "./books.ts";
import { checkSwap, type MandateState } from "./mandate.ts";
import { proposeTrade, type PricePoint, type Proposal } from "./strategy.ts";

export interface CycleDeps {
  /** Recent price history for the traded pair (USD per HBAR). */
  priceHistory: () => Promise<PricePoint[]>;
  /** Current mandate state (Hedera mirror of the on-chain guard). */
  mandateState: () => Promise<MandateState>;
  /** Execute a mandate-checked trade; returns proof (tx id / hash). */
  executeTrade: (proposal: Proposal) => Promise<{ proof: string; pnlUsd: number }>;
  /** Anchor a decision to the HCS audit topic; returns proof. */
  anchorDecision: (verdict: "ALLOW" | "REFUSE", proposal: Proposal, reason?: string, proof?: string) => Promise<string>;
  /** Anchor a ledger entry to the HCS ledger topic; returns proof. */
  anchorLedger: (entry: LedgerEntry) => Promise<string>;
  balanceUsd: () => number;
  balanceFloorUsd: number;
  poolId: string;
  currencyIn: string;
  currencyOut: string;
  /** Convert a USD size to raw spend units of currencyIn. */
  usdToSpend: (usd: number, priceUsd: number) => bigint;
}

export interface CycleResult {
  proposal: Proposal;
  verdict: "ALLOW" | "REFUSE" | "HOLD";
  reason?: string;
  proof?: string;
}

export async function runCycle(deps: CycleDeps, books: Books): Promise<CycleResult> {
  const history = await deps.priceHistory();
  const proposal = proposeTrade(history, deps.balanceUsd(), deps.balanceFloorUsd);
  if (proposal.side === "hold" || proposal.sizeUsd === 0) {
    return { proposal, verdict: "HOLD", reason: proposal.reason };
  }

  const priceUsd = history[history.length - 1].price;
  const spend = deps.usdToSpend(proposal.sizeUsd, priceUsd);
  const state = await deps.mandateState();
  const verdict = checkSwap(state, {
    poolId: deps.poolId,
    currencyIn: proposal.side === "buy" ? deps.currencyIn : deps.currencyOut,
    currencyOut: proposal.side === "buy" ? deps.currencyOut : deps.currencyIn,
    spend,
    now: Math.floor(Date.now() / 1000),
  });

  if (!verdict.allowed) {
    const proof = await deps.anchorDecision("REFUSE", proposal, verdict.reason);
    // A refused over-cap impulse is a prevented loss only when the refused
    // spend exceeded what the mandate allows; book the excess as prevented.
    const caps = state.caps.get((proposal.side === "buy" ? deps.currencyIn : deps.currencyOut).toLowerCase());
    if (caps && spend > caps.perTradeCap) {
      const entry: LedgerEntry = {
        t: Math.floor(Date.now() / 1000),
        kind: "prevented-loss",
        amountUsd: proposal.sizeUsd,
        memo: `refused ${proposal.side} over per-trade cap (${verdict.reason})`,
        proof,
      };
      books.add(entry);
      await deps.anchorLedger(entry);
    }
    return { proposal, verdict: "REFUSE", reason: verdict.reason, proof };
  }

  const { proof, pnlUsd } = await deps.executeTrade(proposal);
  await deps.anchorDecision("ALLOW", proposal, undefined, proof);
  const entry: LedgerEntry = {
    t: Math.floor(Date.now() / 1000),
    kind: "trade-pnl",
    amountUsd: pnlUsd,
    memo: `${proposal.side} ${proposal.sizeUsd} USD (${proposal.reason})`,
    proof,
  };
  books.add(entry);
  await deps.anchorLedger(entry);
  return { proposal, verdict: "ALLOW", proof };
}
