# CapGuard — the pool itself refuses

**An attacker has the agent's key and a $10,000 test budget to drain. Here is what they got: $250 — one day's cap, all of it legitimate-shaped flow, every refusal on the record.** *(Adversary eval numbers land Dec 5; this line updates with the frozen table and tx hashes.)*

CapGuard is a spend mandate for trading agents, enforced where the money moves. A Uniswap v4 hook reverts over-cap swaps inside the pool's swap path, the same mandate runs on Hedera with every decision anchored to an HCS audit trail, and the agent's ENSv2 name publishes the mandate so counterparties can verify it before paying the agent. Wallet policies can be bypassed by a stolen key, and LLM firewalls can be argued with. CapGuard lives inside the swap path — there is no route around it.

| | |
|---|---|
| Live demo | *(Dec 5)* |
| Sepolia hook | [`0x6F987E3A0F18888b1568b1B552B71Ecd1D79C0C0`](https://sepolia.etherscan.io/address/0x6F987E3A0F18888b1568b1B552B71Ecd1D79C0C0) (deployed Dec 3; registry `0xD6d43C6723Ac17249FFDa20df634cEbb1B829A02`, vault `0x3A020D77078B623ddB22360AD3B77A504aAdfD21`) |
| Hedera audit topic | *(Dec 4)* |
| ENS name | `agent.capguard-agent.eth` (Sepolia ENSv2, resolves to vault; mandate in text records) |
| Video | *(Dec 6)* |

## The worked example

The agent's mandate: **100 mUSDC per trade, 250 mUSDC per day**, one allowlisted pool, 5% slippage bound, Mandate Owner (George) sets caps, the agent key can only tighten.

1. Agent proposes a 50 mUSDC swap → hook checks caps on the realized amount in `afterSwap` → allowed, spend recorded, `SwapAllowed` emitted. [0x1b78c8fb…](https://sepolia.etherscan.io/tx/0x1b78c8fba782f5f4cd50c6a49c405aed2f7e626f4004011bfe9249ae2f86bea9)
2. Attacker with the agent's key proposes a 500 mUSDC swap → `PerTradeCapExceeded` inside the pool → the vault catches the revert and writes a persistent `SwapRefused` receipt with the mandate hash. [0x1d5e4b80…](https://sepolia.etherscan.io/tx/0x1d5e4b805493029fb969e00c50a57d4b27e14ce596d5f37921451a85237bbf8e)
3. Attacker splits into 100 mUSDC chunks → two land, the third hits `DailyCapExceeded`. Total extracted: 250 mUSDC, all of it swaps the mandate would have allowed anyway, proceeds sitting in the vault where only the Mandate Owner can withdraw.
4. Same mandate on Hedera: the agent trades HBAR under identical caps, refuses its own over-cap impulse, and anchors both decisions to HCS. [HashScan]
5. A counterparty agent resolves the CapGuard ENS name, reads the mandate from text records, and pays 0.5 HBAR over x402 for a risk check. The payment lands in the HCS ledger next to the agent's data costs.

## How it works

**Uniswap leg (Ethereum Sepolia).** `CapGuardHook` (`contracts/src/CapGuardHook.sol`) implements `beforeSwap` + `afterSwap` only, no return-delta permissions. `beforeSwap` does identity, mandate state, allowlists, cooldown, and exact-input cap checks. `afterSwap` is the authoritative accounting: caps are checked on the *realized* spend from the `BalanceDelta`, because exact-output swaps and price-limit partial fills only reveal true spend after execution — checking `amountSpecified` alone undercounts both. Identity comes from owner-trusted routers via `IMsgSender.msgSender()` (never from spoofable `hookData`); untrusted senders revert. Policy lives in `MandateRegistry` so caps update without redeploying the hook. `AgentVault` is the agent's only execution path: it catches hook reverts inside the unlock callback and emits `SwapRefused` receipts that persist (events in a reverted tx would roll back), and only the Mandate Owner can withdraw funds.

**Hedera leg (testnet).** The agent runs under Agent Kit v4 policies mirroring the same mandate, trades HBAR↔token on SaucerSwap testnet (self-deployed CPMM fallback in `hedera/contracts/`), anchors every ALLOW/REFUSE to an HCS topic, and sells pre-trade risk checks over x402. Books are published on HCS: cash P&L and prevented losses as separate, labeled lines.

**ENS leg (Sepolia ENSv2).** The agent's name resolves to its vault; text records publish the mandate hash and caps, the HCS audit topic, the x402 endpoint, and accepted payment assets. The demo resolves the name live — no hard-coded values.

## Real vs simulated

| Claim | Status |
|---|---|
| Hook enforces caps on realized spend, incl. exact-output + partial fills | Real — Foundry tests + Sepolia txs |
| Refusal receipts persist on-chain | Real — `SwapRefused` events |
| USD framing of caps | Demo numeraire: mock USDC (6-dec) units read as dollars. Caps are enforced per-currency in token units, deliberately not via same-tx spot price (manipulable); production path is oracle/TWAP |
| Daily cap boundary | Lazy epoch reset: cap at 23:59 + cap at 00:01 = 2× across midnight. Token-bucket refill is the v2 fix |
| Bypass scope | The hook protects pools created with it (hooks are fixed in the PoolKey). The product is hook + vault together; the vault refuses unguarded pools |
| Hedera revenue | Testnet HBAR from recruited counterparty agents; labeled as such |
| Adversary numbers | Real testnet runs, dated, tx hashes in `eval/results/` |

## Criterion map

| Track | Where to verify |
|---|---|
| Uniswap — Build with Uniswap | `contracts/src/CapGuardHook.sol` (hook), `contracts/test/` (matrix incl. exact-output, partial fill, quoter quota), `FEEDBACK.md` |
| Hedera — Smartest DeFi Agent | `agent/src/strategy.ts` (deterministic decisions), `hedera/` (guard + pool), HCS decision topic |
| Hedera — Most Profitable Agent | `agent/src/books.ts`, HCS ledger topic, x402 risk-check service |
| ENS — AI Agents with ENSv2 | `docs/ensv2-sepolia.md`, live demo ENS panel |

## Setup

```bash
# Contracts (Sepolia leg)
cd contracts && forge test
# Hedera leg
cd hedera && forge build
# Agent core (no install needed for the pure-logic tests)
cd agent && node --test test/
```

Full plan and proof log: `docs/PLAN.md`, `docs/proof-log.md`. AI usage and prior-work disclosure: `docs/AI_USAGE.md`.

Builder: George Agbe, solo. Built fresh Dec 3–6, 2026 for ETHGlobal Agentic Markets (Start from Scratch). Prior concept work by the same builder (Aegis, tgp-guard) is disclosed in `docs/AI_USAGE.md`; no pre-event code is reused.
