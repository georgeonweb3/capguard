// The agent's books: cash P&L, prevented losses, and the HCS message
// formats that anchor both to Hedera. Honesty rules baked in:
// - prevented losses are a separate line, never merged into cash P&L;
// - risk-adjusted P&L = cash P&L + prevented losses, always labeled;
// - every entry carries the tx id or HCS sequence that proves it.

export type LedgerKind = "revenue" | "cost" | "trade-pnl" | "prevented-loss";

export interface LedgerEntry {
  t: number; // unix seconds
  kind: LedgerKind;
  amountUsd: number; // signed: revenue/trade gains positive, costs negative
  memo: string;
  proof: string; // tx hash, HCS sequence, or explorer URL
}

export interface BooksSummary {
  revenueUsd: number;
  costsUsd: number;
  tradePnlUsd: number;
  preventedLossUsd: number;
  cashPnlUsd: number; // revenue + tradePnl - costs
  riskAdjustedPnlUsd: number; // cashPnl + preventedLoss (labeled, never conflated)
  entries: number;
}

export class Books {
  private entries: LedgerEntry[] = [];

  add(entry: LedgerEntry): void {
    this.entries.push(entry);
  }

  summary(): BooksSummary {
    let revenue = 0;
    let costs = 0;
    let tradePnl = 0;
    let prevented = 0;
    for (const e of this.entries) {
      if (e.kind === "revenue") revenue += e.amountUsd;
      else if (e.kind === "cost") costs += -e.amountUsd;
      else if (e.kind === "trade-pnl") tradePnl += e.amountUsd;
      else if (e.kind === "prevented-loss") prevented += e.amountUsd;
    }
    const cash = revenue + tradePnl - costs;
    return {
      revenueUsd: round2(revenue),
      costsUsd: round2(costs),
      tradePnlUsd: round2(tradePnl),
      preventedLossUsd: round2(prevented),
      cashPnlUsd: round2(cash),
      riskAdjustedPnlUsd: round2(cash + prevented),
      entries: this.entries.length,
    };
  }

  all(): LedgerEntry[] {
    return [...this.entries];
  }
}

function round2(x: number): number {
  return Math.round(x * 100) / 100;
}

// ---------------------------------------------------------------------------
// HCS message formats. One topic for decisions, one for the ledger. Messages
// are compact JSON so HashScan shows readable payloads.

export interface DecisionMessage {
  v: 1;
  type: "decision";
  t: number;
  agent: string;
  chain: "hedera:testnet" | "ethereum:sepolia";
  action: string;
  verdict: "ALLOW" | "REFUSE";
  reason?: string;
  amountIn?: string;
  amountOut?: string;
  tx?: string;
  mandateHash?: string;
}

export interface LedgerMessage {
  v: 1;
  type: "ledger";
  t: number;
  kind: LedgerKind;
  amountUsd: number;
  memo: string;
  proof: string;
}

export function decisionMessage(m: DecisionMessage): string {
  return JSON.stringify(m);
}

export function ledgerMessage(e: LedgerEntry): string {
  const m: LedgerMessage = { v: 1, type: "ledger", t: e.t, kind: e.kind, amountUsd: e.amountUsd, memo: e.memo, proof: e.proof };
  return JSON.stringify(m);
}

export function hashscanTopicUrl(topicId: string): string {
  return `https://hashscan.io/testnet/topic/${topicId}`;
}

export function hashscanTxUrl(txId: string): string {
  return `https://hashscan.io/testnet/transaction/${txId}`;
}
