// x402 risk-check service: other agents pay per call (HBAR on Hedera
// testnet via the Blocky402 facilitator) to ask "would this swap survive
// the mandate?" The verdict comes from the same mandate checker the hook
// enforces, evaluated against live registry state when Sepolia is reachable.
//
// The service price adapts to the agent's balance health (strategy.ts):
// as the balance falls toward its floor, checks get more expensive.

import express from "express";
import { checkSwap, type MandateState } from "./mandate.ts";
import { servicePriceHbar } from "./strategy.ts";

export interface RiskCheckRequest {
  agent: string;
  poolId: string;
  currencyIn: string;
  currencyOut: string;
  spend: string; // raw units, decimal string
  tickMove?: number;
}

export interface RiskCheckResponse {
  verdict: "ALLOW" | "REFUSE";
  reason?: string;
  mandateHash?: string;
  checkedAt: number;
}

export interface RiskCheckDeps {
  /** Live mandate state for an agent (Sepolia registry read, or local mirror). */
  getMandateState: (agent: string) => Promise<MandateState>;
  getMandateHash?: (agent: string, currency: string) => Promise<string>;
  /** Agent balance health inputs for adaptive pricing. */
  balanceUsd: () => number;
  balanceFloorUsd: number;
  /** Called after a paid check settles (books + HCS anchoring live here). */
  onPaidCheck?: (req: RiskCheckRequest, res: RiskCheckResponse, priceHbar: number) => Promise<void>;
}

export async function evaluateRiskCheck(deps: RiskCheckDeps, req: RiskCheckRequest): Promise<RiskCheckResponse> {
  const state = await deps.getMandateState(req.agent);
  const verdict = checkSwap(state, {
    poolId: req.poolId,
    currencyIn: req.currencyIn,
    currencyOut: req.currencyOut,
    spend: BigInt(req.spend),
    tickMove: req.tickMove,
    now: Math.floor(Date.now() / 1000),
  });
  const mandateHash = deps.getMandateHash ? await deps.getMandateHash(req.agent, req.currencyIn) : undefined;
  return {
    verdict: verdict.allowed ? "ALLOW" : "REFUSE",
    reason: verdict.reason,
    mandateHash,
    checkedAt: Math.floor(Date.now() / 1000),
  };
}

export function currentPriceHbar(deps: RiskCheckDeps): number {
  return servicePriceHbar(deps.balanceUsd(), deps.balanceFloorUsd);
}

/**
 * Express app with the x402 payment gate. The payment middleware is
 * injected so the exact @x402/express wiring stays in one place
 * (server.ts) and this module stays testable without the facilitator.
 */
export function createRiskCheckApp(deps: RiskCheckDeps, paymentGate: express.RequestHandler) {
  const app = express();
  app.use(express.json());

  app.get("/health", (_req, res) => {
    res.json({ ok: true, service: "capguard-risk-check", priceHbar: currentPriceHbar(deps) });
  });

  app.get("/price", (_req, res) => {
    res.json({ priceHbar: currentPriceHbar(deps), network: "hedera:testnet", asset: "HBAR" });
  });

  app.post("/risk-check", paymentGate, async (req, res) => {
    try {
      const body = req.body as RiskCheckRequest;
      if (!body?.agent || !body?.poolId || !body?.currencyIn || !body?.currencyOut || !body?.spend) {
        res.status(400).json({ error: "agent, poolId, currencyIn, currencyOut, spend are required" });
        return;
      }
      const result = await evaluateRiskCheck(deps, body);
      if (deps.onPaidCheck) await deps.onPaidCheck(body, result, currentPriceHbar(deps));
      res.json(result);
    } catch (err) {
      res.status(500).json({ error: err instanceof Error ? err.message : "risk check failed" });
    }
  });

  return app;
}
