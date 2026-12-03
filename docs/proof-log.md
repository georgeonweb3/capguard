# CapGuard Proof Log

Every claim in the submission traces to an entry here: a tx hash, an HCS
sequence, a test run, or a dated observation. Updated as proof lands.

## Uniswap leg (Ethereum Sepolia)

| Item | Evidence |
|---|---|
| Hook test suite | `forge test` — 25/25 pass (2026-12-03): caps on realized spend incl. exact-output + partial fill, split-drain daily stop, quoter quota safety, router trust, stolen-key withdrawal refusal, slippage bound, gas overhead |
| TS↔Solidity parity | 40 vectors / ~280 steps replay identically in `agent/src/mandate.ts` and `contracts/test/Parity.t.sol` (2026-12-03) |
| Hook address | pending deploy |
| Allow tx (50 mUSDC) | pending deploy |
| Refuse tx (500 mUSDC, SwapRefused receipt) | pending deploy |
| Split-drain txs | pending deploy |

## Hedera leg (testnet)

| Item | Evidence |
|---|---|
| SaucerSwap deployments | V1RouterV3 0.0.19264 live (mirror node, 2026-12-03); WHBAR 0.0.15058; SAUCE 0.0.1183558; USDC 0.0.5449 |
| Live quote | 100 HBAR → 5,677.81 SAUCE from HBAR-SAUCE pool 0.0.2656382 reserves (REST API, 2026-12-03 06:20 UTC) |
| CPMM fallback guard | CapGuardPool + HederaGuard verified on anvil: seed, under-cap swap, per-trade refusal, split-drain daily refusal, pause refusal, slippage refusal (2026-12-03) |
| Agent accounts | pending faucet |
| HCS decision topic | pending |
| HCS ledger topic | pending |
| x402 risk-check revenue | pending |

## ENS leg (Sepolia ENSv2)

| Item | Evidence |
|---|---|
| Registry addresses | ensdomains/contracts-v2 deployments/sepolia (2026-12-03): ETHRegistrar 0xa4449a0dd2b83007553d9b1d28b583a46a805a30, UniversalResolverV2 0x85edf8b6b7d4211e2b07aa687506b746357b92cf |
| Name + records | pending registration |
| Live resolution | pending |

## Adversary eval (Dec 5)

Pending. Attack classes: stolen key, prompt-injected drain, split drain,
exact-output smuggle; ≥8 attempts each vs an unguarded baseline agent.
Results land in `eval/results/` with tx hashes.
