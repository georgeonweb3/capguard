// Deterministic strategy core. The LLM narrates and proposes context; this
// module decides. Same price history in → same proposal out, so the
// adversary eval and the demo are reproducible.
//
// Sizing: momentum signal (short vs long moving average) gated by realized
// volatility — position size shrinks as volatility rises. Adaptive rule for
// the Most Profitable books: as the agent's balance falls toward its floor,
// trade size scales down and the risk-check service price scales up.

export interface PricePoint {
  t: number; // unix seconds
  price: number; // USD per unit of base asset
}

export interface Proposal {
  side: "buy" | "sell" | "hold";
  sizeUsd: number;
  reason: string;
  momentum: number; // short/long MA ratio - 1
  volatility: number; // stdev of log returns over the window
}

export interface StrategyConfig {
  shortWindow: number;
  longWindow: number;
  baseSizeUsd: number;
  minMomentum: number; // |momentum| below this → hold
  volTarget: number; // volatility at which size = baseSizeUsd
  maxSizeUsd: number;
}

export const DEFAULT_STRATEGY: StrategyConfig = {
  shortWindow: 5,
  longWindow: 20,
  baseSizeUsd: 40,
  minMomentum: 0.002,
  volTarget: 0.01,
  maxSizeUsd: 95, // stays under the demo per-trade cap of 100 by construction
};

function mean(xs: number[]): number {
  return xs.reduce((a, b) => a + b, 0) / xs.length;
}

function stdev(xs: number[]): number {
  const m = mean(xs);
  return Math.sqrt(mean(xs.map((x) => (x - m) ** 2)));
}

export function proposeTrade(
  history: PricePoint[],
  balanceUsd: number,
  balanceFloorUsd: number,
  cfg: StrategyConfig = DEFAULT_STRATEGY,
): Proposal {
  if (history.length < cfg.longWindow + 1) {
    return { side: "hold", sizeUsd: 0, reason: "insufficient history", momentum: 0, volatility: 0 };
  }
  const prices = history.map((p) => p.price);
  const short = mean(prices.slice(-cfg.shortWindow));
  const long = mean(prices.slice(-cfg.longWindow));
  const momentum = short / long - 1;

  const returns: number[] = [];
  for (let i = prices.length - cfg.longWindow; i < prices.length; i++) {
    returns.push(Math.log(prices[i] / prices[i - 1]));
  }
  const volatility = stdev(returns);

  if (Math.abs(momentum) < cfg.minMomentum) {
    return { side: "hold", sizeUsd: 0, reason: "momentum below threshold", momentum, volatility };
  }

  // Volatility sizing: size = base * (volTarget / vol), scale capped at 2
  // so a flat series cannot explode the position.
  const volScale = volatility > 0 ? Math.min(2, cfg.volTarget / volatility) : 1;
  // Balance health: 1 at 2x floor, 0.25 at floor, linear between.
  const health = Math.min(1, Math.max(0.25, balanceUsd / (2 * balanceFloorUsd)));
  const sizeUsd = Math.min(cfg.maxSizeUsd, cfg.baseSizeUsd * volScale * health);

  return {
    side: momentum > 0 ? "buy" : "sell",
    sizeUsd: Math.round(sizeUsd * 100) / 100,
    reason: `momentum ${(momentum * 100).toFixed(2)}%, vol ${(volatility * 100).toFixed(2)}%, health ${health.toFixed(2)}`,
    momentum,
    volatility,
  };
}

/** Risk-check service price in HBAR: rises as balance health falls. */
export function servicePriceHbar(balanceUsd: number, balanceFloorUsd: number, basePriceHbar = 0.5): number {
  const health = Math.min(1, Math.max(0.25, balanceUsd / (2 * balanceFloorUsd)));
  return Math.round((basePriceHbar / health) * 1000) / 1000;
}
