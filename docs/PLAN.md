# CapGuard — ETHGlobal Agentic Markets Build Plan

Event: ETHGlobal Agentic Markets, Dec 3–10, 2026 (online, async). Hacking starts Dec 3 05:00 UTC. **Projects due Dec 6, 17:00 UTC (18:00 WAT).** Builder: George Agbe, solo, Start from Scratch track. Application received Dec 2.

Project in one line: **CapGuard is a spend mandate for trading agents, enforced where the money moves** — a Uniswap v4 hook that reverts over-cap swaps at the pool, the same mandate on Hedera with every decision and refusal written to an HCS audit trail, and an adversary eval that quotes exactly what an attacker with the agent's own key managed to extract.

---

## 1. Prize verification (checked Dec 2, 2026)

Source status: ethglobal.com is Cloudflare-blocked from this VM, so the official prizes page was not read directly. Track details below come from the Medalist mirror of the Agentic Markets prizes page (crawled Dec 2, 07:45 UTC: https://medalist.build/hackathons/ethglobal/agenticmarkets), corroborated on pool totals by ETHGlobal's own X posts and multiple listings. **Re-confirm every qualification line on the official prizes page in the hacker dashboard on Dec 3 morning before building against it.**

### Confirmed (mirror + corroboration)

| Partner | Prize | Split | What it rewards |
|---|---|---|---|
| Hedera ($15,000) | Most Profitable Agent — $7,000 | $4,000 / $2,000 / $1,000 | Agent that earns more than it costs. Must earn from counterparties **other than the builder**, pay for ≥1 of its own inputs, publish a revenue/cost ledger viewable on HashScan. Extra: mainnet real revenue, earning from other teams' agents, ledger on HCS, ERC-8004/HCS-14 identity, UCP/directory discovery. |
| Hedera | Smartest DeFi Agent — $7,000 | $4,000 / $2,000 / $1,000 | AI agent that decides and executes ≥1 DeFi action on Hedera testnet/mainnet. Judged on how smart/useful, **not** on profit. Extra points explicitly include: live-data reactions, **guardrails like spending limits or human approval**, decision audit trail on HCS, x402 data payment, ERC-8004/HCS-14 identity. |
| Hedera | Built on Hedera — $1,000 | split garbled in mirror ("$3 × 300 winners") | **Existing-project track only** (project must pre-exist on Hedera). George is Start from Scratch → **not eligible. Ignore.** |
| Uniswap Foundation ($5,000) | Build with Uniswap — $3,000 (scratch) | $1,500 / $1,000 / $500 | Any Uniswap stack part incl. **new v4 hooks**. Requires: public repo, `FEEDBACK.md`, completed Uniswap Developer Feedback Form linking the FEEDBACK.md, README pointing to relevant contracts/lines. ($2,000 existing-project tier also exists; not George's.) |
| ENS ($5,000) | Best Integration of AI Agents with ENSv2 — $5,000 | $2,000 / $1,500 / $1,000 / $500 | ENSv2 as real agent identity: names registered on Sepolia or Mainnet that resolve, agent fleet as subtree, EAC delegation, MCP/A2A endpoints, registry links, payment preferences. **Live demo link required — video alone won't qualify.** |
| Tachi ($1,750) | Best Agentic App on Bitcoin — $1,750 | $1,000 / $500 / $250 | EVM apps on Bitcoin Signet; "guarded agentic DeFi" is a named inspiration. Optional stretch only (see partner cap below). |
| ETHGlobal finalists | Top 10 teams | 1,000 USDC per member + travel + $10k AWS credits/team (per listings; ETHGlobal X cites $50k total event prizes) | Finalist judging on Technicality, Originality, Practicality, Usability, WOW. |

### ETHGlobal standard rules (verified pattern from ETHOnline 2026 / Tokyo 2026 official pages; confirm Agentic Markets info page Dec 3)

- **Max 3 partner prizes selected** at submission; a partner with several tracks counts as one. → CapGuard selects **Hedera, Uniswap, ENS**. Tachi only if ENS is dropped.
- Partners judge their own prizes asynchronously from repo + showcase page + video; most prize money goes to projects that never reach live judging. Live round (top ~20%): 7 minutes = 4 demo + 3 Q&A.
- **Video: 2–4 minutes, ≥720p, human narration. AI voice/TTS, sped-up footage, phone recordings, and music-with-text instead of narration are rejected.** Hedera tracks allow ≤5 min; the ETHGlobal 4-minute cap is stricter — plan ≤4 min. George records the voice himself.
- Real commit history required; large single commits may be disqualified. Start Fresh: all project work begins after kickoff (Dec 3 05:00 UTC). This plan is pre-event research/planning only — include it in the repo (AI/spec attribution rule: planning artifacts must ship in the submission repo).
- AI tool usage must be attributed in the submission. Prior work disclosed: Aegis/tgp-guard/CapFleet are prior concepts by the same builder; CapGuard code is written fresh during the event.
- Stake: 0.005 ETH temporary deposit after acceptance, returned after successful participation (submission before deadline). Discord connect also required post-acceptance.

### Still unverified (check Dec 3)

- Exact Agentic Markets judging weights per partner track (mirror gives qualifications + extra points, not weights).
- Whether check-ins exist for this event (ETHOnline had two; missing them had undocumented consequences — do them if listed).
- Finalist prize exact composition for solo (listings say per-member; confirm in dashboard).

---

## 2. Win thesis per track

**Hedera Smartest DeFi Agent (primary target, $4,000 top).** The track's extra-points list reads like CapGuard's spec: live-data decisions, spending-limit guardrails, HCS audit trail, x402 data payment, on-chain identity. Win move: an agent that sizes trades by volatility, refuses its own over-cap impulses, and proves both on HCS — decision quality measured by prevented losses, not by a lucky trade.

**Hedera Most Profitable Agent (same partner selection, $4,000 top).** The agent sells pre-trade risk checks to other agents over x402 (priced in HBAR), pays for its own price data, trades under mandate, and publishes its books on HCS. Profitability is reported two ways, honestly separated: cash P&L, and risk-adjusted P&L (cash + prevented losses). Adaptive rule: when balance falls, the agent cuts trade size and raises its service price — "healthiest books" is a behavior, not a number.

**Uniswap Build with Uniswap ($1,500 top).** A v4 hook is the only place a spend cap cannot be talked around: the pool itself reverts. Win move: beforeSwap mandate enforcement + afterSwap accounting + refusal receipts, with the adversary eval showing an attacker holding the agent's key extracting only the daily cap's worth of *legitimate-shaped* flow and nothing beyond it. FEEDBACK.md written as a real DX report (hook sender-identity friction is genuine feedback).

**ENS ENSv2 ($2,000 top, cheap stack).** The agent's mandate is discoverable: its ENSv2 name resolves to its vault, and text records publish the mandate hash, HCS audit topic, x402 endpoint, and accepted payment assets. Counterparties verify the mandate before paying the agent. Live demo resolves the name in real time.

**Positioning (read this before pitching anything): the leash is table stakes.** Recent ETHGlobal evidence: plain spend-policy projects did *not* place (Do Not Rug Me, Lisbon 2026; AgentPass, Cannes 2026), and Coinbase/OKX/Privy/Binance now ship caps commercially. CapGuard must never pitch "per-tx cap + allowlist + kill switch" as the novelty. The pitch is enforcement location and proof: *"The pool itself refuses: a Uniswap v4 hook that caps what a compromised agent can extract per swap, with every refusal anchored on Hedera."* Contrast line: *"Wallet policies can be bypassed by a stolen key, and LLM firewalls can be argued with. CapGuard lives inside the swap path — there is no route around it."* (ENShell, a Cannes finalist, enforces via an LLM judgement score with no published block-rate numbers; CapGuard's deterministic cap + adversary numbers are the opening.) Hedera angle: Hedera's own Agent Accounts (programmable caps, announced Oct 2026) aren't usable until Q1 2027 — CapGuard is *the Agent Accounts confinement shape, applied to DeFi decisions, live on testnet today*.

---

## 3. Architecture

Design rule (from George's prior work, restated for this build): **the model proposes; deterministic code refuses; the refusal is on the record.** The LLM never holds a key that can exceed the mandate, because the mandate is enforced by contracts the LLM cannot call around.

### 3.1 The mandate (shared model, two chains)

`Mandate { capsPerCurrency: map(currency → {perTradeCap, dailyCap}), allowedPools[], allowedTokens[], maxSlippageBps, cooldownSeconds, expiresAt }`

- **Mandate Owner** (George, named human role): sets and raises caps; raises are timelocked (e.g. 1 hour) and event-logged. The agent key can only *tighten* (lower caps, pause), never loosen.
- Caps are enforced **per (agent, currency) in that currency's units**, keyed globally across pools sharing the hook (stops pool-hopping evasion). USD framing comes from the demo pool's numeraire (mock USDC, 6-dec: caps in USDC units read as dollars). USD conversion via pool spot price is deliberately NOT used for enforcement — same-transaction price manipulation skews it; the production path is oracle/TWAP, stated in the real-vs-simulated table.
- Daily accounting: lazy-reset `{epoch, spent}` struct, `epoch = block.timestamp / 86400`, persistent storage (transient storage clears per tx and can never hold a daily counter). Named flaw: cap at 23:59 + cap at 00:01 = 2× in minutes; token-bucket refill (dailyCap/86400 per second) is the v2 fix, stated in README.

### 3.2 Uniswap leg — Ethereum Sepolia (v4) + Trading API

Chain choice: **Ethereum Sepolia (11155111) primary** — the only testnet where Uniswap v4 and ENSv2 live together, so one demo covers both tracks. PoolManager `0xE03A1074c86CFeDd5C142C4F04F1a1536e203543`. Base Sepolia (PoolManager `0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`) is the fallback if ENS is dropped. Verify `poolManager()` on periphery contracts at build time.

- **CapGuardHook** (v4 hook, `beforeSwap` + `afterSwap` only; flags `0xC0` in low 14 address bits; **no return-delta permissions** — CapGuard blocks or allows, never takes a cut; return-delta is the highest-risk permission and triggers stricter routing review):
  - `beforeSwap` = cheap early reject: resolve agent identity, policy exists (fail-closed: unconfigured = cap 0), pause switch, currency allowlist, and for exact-input swaps check per-trade cap + projected daily spend.
  - `afterSwap` = **authoritative accounting**: for exact-output swaps the spend is unknown until execution, and price-limit partial fills consume less than specified. Only `afterSwap`'s `BalanceDelta` gives realized spend. Check caps on the realized amount; revert if exceeded (a revert in afterSwap still unwinds before settlement — flash-accounting deltas settle at unlock end); otherwise increment daily spent and emit `SwapAllowed`. Checking caps only in beforeSwap on `amountSpecified` is a bug that has shipped in production hooks — CapGuard's realized-amount accounting is a differentiator, named as such.
  - Drain-shaped guards in scope: per-trade cap, daily cap, price-impact/slippage floor (slot0 tick via StateLibrary), pause. Reverts use typed custom errors; PoolManager wraps them as `CustomRevert.WrappedError` — tests and frontend decode the wrapper.
- **Identity (hardest problem):** in a hook, `sender` is the router, not the agent. Never trust a raw agent address from `hookData` (spoofable). **Trusted-router pattern:** hook keeps an owner-managed `trustedRouters` map; trusted senders are asked `IMsgSender(sender).msgSender()` for the real swapper (Universal Router and the v4-template router implement it); untrusted sender → revert. Trust the V4Quoter too (it implements `msgSender()`; its simulations revert state so quotes don't consume quota — test this). Policy lives in a **separate registry contract** the hook reads, so caps update without redeploying the hook. Quota keyed by agent identity (ENS-bound, §3.4), not just wallet.
- **AgentVault / executor**: the agent's only execution path. Wraps swaps in try/catch: on hook revert, catches the WrappedError and emits a persistent `SwapRefused(agent, reason, attemptedAmount, mandateSnapshotHash)` — **the refusal receipt persists on-chain** (events in a reverted tx roll back; a bare revert erases its own evidence). Executor only routes through allowlisted CapGuard pools. Bypass honesty, stated in README before judges find it: the hook protects pools created with it (hooks are fixed in the PoolKey at init); the product is hook + executor together.
- **Trading API hedge:** the Agentic Markets Uniswap brief includes v4 hooks, but a prior ETHGlobal event ran an API-only Uniswap track and judges may weight API usage. CapGuard's agent uses the Uniswap Trading API (`POST trade-api.gateway.uniswap.org/v1/quote`, `x-api-key` from developers.uniswap.org/dashboard) for quoting/decisions on liquid pairs, and executes the guarded demo swaps via its own executor directly against the CapGuard pool (API routing needs Labs allowlisting for beforeSwap/afterSwap hooks and returns insufficient-liquidity on thin testnet pools — documented in FEEDBACK.md as exactly the DX feedback Uniswap asks for).
- Pool: v4 pool (mock USDC 6-dec / mock token 18-dec, sorted currency0 < currency1; avoid native-ETH pools) with CapGuardHook, seeded liquidity, swaps driven through the executor.
- Tooling: start from Uniswap's **v4-template** at commit `1fbf95547791f0821a170b88c750cb2e04e6818b` (Foundry 1.8.6, solc 0.8.30, cancun; pre-wired remappings + hookmate artifacts). `forge install Uniswap/v4-core Uniswap/v4-periphery`. BaseHook from **OpenZeppelin `@openzeppelin/uniswap-hooks` 1.1.0** (template pin — do not upgrade mid-hackathon; OZ labels it experimental, pin and test). HookMiner (`v4-periphery/src/utils/HookMiner.sol`) + CREATE2 proxy `0x4e59b44847b379578588920cA78FbF26c0B4956C` in scripts; `deployCodeTo` in tests. Test matrix: under-cap exact-in passes + spent increments; over-cap reverts (assert full WrappedError); daily crossing reverts while earlier swaps stand; **exact-output over-cap reverts in afterSwap; partial fill accounts realized only**; same-tx split evasion blocked; `vm.warp` day rollover; untrusted router reverts; direct non-PoolManager hook call reverts; second agent unaffected; pause blocks; V4Quoter quote doesn't consume quota. Reference hooks: QuickNode SwapLimiterHook (closest prior art — CapGuard generalizes count/hour → realized-amount/day), Uniswap docs AccessSenderHook, KYC/allowlist hooks, Immunity hook.

### 3.3 Hedera leg — Hedera testnet (native-first hybrid + EVM 296)

- **Agent Kit v4 is CapGuard-shaped**: v4 (May 2026) added a hooks + policies system with 4 lifecycle stages (Pre-Tool Execution; Post-Parameter Normalization — cap amounts/allowlist recipients before tx bytes form; Post-Core Action — final block; Post-Tool Execution — spend tracking/logging), including a built-in HCS audit-trail hook. CapGuard's Hedera enforcement = custom policies on this system. Packages (pin at install; verify core 4.1.0 vs 4.2.0): `@hashgraph/hedera-agent-kit` (core + plugins via `/plugins` subpath; plugins are explicit opt-in — empty array = zero tools), `@hashgraph/hedera-agent-kit-langchain` 2.0.0 (peer `langchain ^1.5.3`), `@hiero-ledger/sdk ^2.86.2` (replaces `@hashgraph/sdk`; the old unscoped `hedera-agent-kit` 3.8.2 is dead — do not use). Avoid the Vercel AI SDK adapter (v7 peer churn) in a 3-day build. **Critical caveat: policies only govern tools built on `BaseTool`** — third-party plugin tools on the old pattern are invisible to policies, so CapGuard wraps any swap tool in its own BaseTool/enforcement layer.
- **Accounts (3-account pattern):** operator/treasury; **agent account funded with a small capped balance** (ledger-enforced worst case even if every policy fails); counterparty/demo account. Portal signup (portal.hedera.com) auto-funds 1,000 testnet HBAR (up to 1,000/day), ECDSA keys (`PrivateKey.fromStringECDSA`). Set `setMaxAutomaticTokenAssociations(-1)` on the agent account — unassociated-token transfers failing with `TOKEN_NOT_ASSOCIATED_TO_ACCOUNT` is the classic Hedera trap, and it includes SaucerSwap swap outputs.
- **DeFi action**: agent trades HBAR↔test-USDC. Decision gate Dec 3 (2-hour budget): SaucerSwap testnet is live (REST `test-api.saucerswap.finance`; plugin `hak-saucerswap-plugin` 2.1.1 with `saucerswap_get_swap_quote`/`saucerswap_swap_tokens`; testnet IDs per plugin README — router `0.0.19264`, routerV2 `0.0.1414040`, WHBAR `0.0.15058` — verify against official deployments before use; plugin needs `SAUCERSWAP_API_KEY` and its v4/BaseTool compatibility is unproven). Smoke-test in hour 1; fallbacks in order: direct SaucerSwap router calls via Hiero SDK `ContractExecuteTransaction` or ethers/viem via Hashio; then a **self-deployed constant-product pool** on Hedera EVM — the Smartest DeFi brief explicitly allows "build your own protocol," and its ideas list names SaucerSwap order management. Testnet USDC: `0.0.6001` (6-dec, Circle faucet); note other sources cite SaucerSwap's `0.0.5449` and Circle's `0.0.429274` (no SaucerSwap pool) — verify by mirror-node token query before wiring, or settle x402 in HBAR and skip USDC entirely.
- **Native-first hybrid**: Hiero SDK for accounts/HTS/HCS (fastest path, Agent Kit is native-first); EVM via Hashio (`https://testnet.hashio.io/api`, chain 296) only for the SaucerSwap router / guard contract. Hashio gotchas: public relay throttled, `eth_getLogs` 1000-block range (page queries), tx `value` in 18-decimal weibars; read from mirror node (`https://testnet.mirrornode.hedera.com`).
- **Agent loop** (TypeScript): LangChain toolkit + core plugins (coreAccount, coreToken/HTS, coreConsensus/HCS, coreEVM, query plugins) + CapGuard policies. LLM narrates and proposes; a deterministic strategy core (momentum + volatility sizing on live prices) decides. Prices: Pyth Hermes / public price API; data purchases go through x402 where a route exists (`@x402/hedera` 2.32.0, Blocky402 testnet facilitator).
- **HCS audit trail**: one topic for decisions (`ALLOW`/`REFUSE` + reason + amounts + tx ids), one for the revenue/cost ledger. Costs: topic creation $0.01, $0.0008/message — free score on both Hedera tracks. HashScan links in README and demo.
- **Revenue service (Most Profitable)**: x402-priced endpoint `POST /risk-check` — any agent pays a few cents in HBAR and gets a mandate-checked risk verdict for a proposed trade. Recruit counterparty agents in the event Discord Dec 3–4. Every payment in/out lands in the HCS ledger. Identity: HCS-14 registration + ERC-8004 registration file.
- Optional: Scaffold-HBAR (`npm create scaffold-hbar@latest`, `payments-scheduler` template is DCA-shaped) — only if VM Node satisfies its `>=22.23.4 <23` pin; a plain TS project may be faster. Hosted Hedera MCP (`https://agentic-testnet-mcp.hedera.com/mcp`) exists for quick tooling checks.

### 3.4 ENS leg — Sepolia ENSv2

- Register agent name (e.g. `capguard.<parent>.eth` subtree or a fresh Sepolia 2LD), set address record → AgentVault, text records: `capguard.mandate` (hash + caps JSON), `capguard.audit` (HCS topic id), `capguard.x402` (endpoint), `capguard.accepts` (chains/assets). Demo resolves the name live and reads the mandate from records before paying the agent for a risk check. No hard-coded values in the demo path.

### 3.5 Demo surface (two-minute stranger test)

One hosted page (Vercel), no wallet needed to watch:
- Live mandate panel (caps, spent today, remaining).
- Decision feed: each agent proposal → ALLOW/REFUSE with reason, amounts, explorer links (Etherscan Sepolia + HashScan).
- Books panel: cash P&L, prevented losses, risk-adjusted P&L, x402 revenue/costs.
- **"Attack the agent" button**: runs the scripted adversary suite live against the testnet deployment and prints extraction vs attempted drain.
- ENS panel: type the agent name, see it resolve and the mandate load.

### 3.6 Repo layout (public GitHub, real commit history from Dec 3)

```
capguard/
  contracts/        Foundry: CapGuardHook, AgentVault, MandateRegistry, tests
  hedera/           CapGuardPolicy, pool fallback, deploy scripts (296)
  agent/            TS agent loop, strategy core, x402 service + client
  eval/             adversary harness, baseline agent, results/ (dated JSON + table)
  demo/             hosted demo page
  docs/             PLAN.md (this file), AI_USAGE.md, proof-log.md
  FEEDBACK.md       Uniswap DX feedback (required for Uniswap eligibility)
  README.md         worked example + number + links above the fold
```

---

## 4. Day-by-day schedule (solo + Muse; WAT = UTC+1)

Kickoff Dec 3 05:00 UTC = 06:00 WAT. Deadline Dec 6 17:00 UTC = 18:00 WAT. Submit target: Dec 6, 15:00 UTC.

### Thu Dec 3 — enforcement core (Uniswap leg live)

- 06:00–08:00: Acceptance check (email/dashboard), stake 0.005 ETH, connect Discord, read official prizes + info pages, screenshot qualification lines into `docs/`. Create Hedera testnet account (portal.hedera.com); fund Ethereum Sepolia burner (ETH faucets; deploy own mock tokens, no token-faucet dependency); get Uniswap Trading API key (developers.uniswap.org/dashboard). Init repo from v4-template pin, first commit.
- 08:00–13:00: Foundry v4 setup; CapGuardHook v1 (per-trade cap, daily cap, allowlist, cooldown) + unit tests (allowed swap, each refusal class). Mine hook address; local pool + swaps green.
- 13:00–18:00: AgentVault/executor with try/catch refusal receipts; deploy hook + vault + pool to Ethereum Sepolia; seed liquidity; run one allowed and one refused swap on-chain. **Gate: two tx hashes (allow + refuse) in proof log; hook address ends in `0xC0` flag bits.**
- 18:00–21:00: Hedera decision gate: SaucerSwap testnet quote/swap attempt (2h cap) → keep or fall back to own pool. Post in Discord: recruiting x402 counterparties. Commit early, commit often.

### Fri Dec 4 — Hedera leg + identity + revenue

- Morning: 3 Hedera accounts (operator, capped agent, counterparty) + auto-association; Agent Kit v4 policies wired (cap/allowlist at Post-Parameter Normalization, HCS audit hook); agent loop v1 (live price → deterministic decision → policy check → sign → execute via SaucerSwap or fallback pool). HCS topics created; first ALLOW + REFUSE messages on HashScan.
- Afternoon: x402 risk-check service live; agent buys one data input via x402 (or documents why the chosen feed has no x402 route and uses the closest paid-call equivalent — honesty over theater). ENSv2 name registered on Sepolia, records set, resolution wired into demo.
- Evening: first external counterparty payment (Discord recruit) or documented attempt log. **Gate: Hedera decision executed + refusal visible on HCS; ledger has ≥1 revenue and ≥1 cost line, or the Most Profitable weighting decision is made (see Risks).**

### Sat Dec 5 — adversary eval + demo

- Morning: eval harness — 4 attack classes × ≥8 attempts each, deterministic seeds: (A) prompt-injection oversized swap, (B) split-payment daily-cap drain, (C) lookalike-token pool, (D) stolen agent key direct vault calls. Unguarded baseline agent (same strategy, plain pool, no hook) runs the identical suite.
- Midday: freeze numbers table (attempted, extracted guarded vs unguarded, prevented, legit-trade pass rate, false refusals, gas per guarded swap). Re-run once for stability; date-stamp results.
- Afternoon: demo page (mandate panel, decision feed, books, attack button, ENS resolver). README: worked example + headline number + links above the fold; real-vs-simulated table; criterion rows per partner track; proof log. FEEDBACK.md drafted from real friction notes kept since Dec 3.
- Evening: video script (≤4 min, opens on the attack failing); George records narration takes. **Gate: eval table frozen; demo page live; video rough cut exists.**

### Sun Dec 6 — submission

- Morning: final video edit (720p+, human voice, product on screen in first 60s, explorer tx in back half). Project page: title, tagline (<100 chars), description, repo, demo link, video, contract addresses, AI-usage disclosure, partner selections (Hedera, Uniswap, ENS) with per-partner integration text.
- Midday: Uniswap feedback form submitted (links FEEDBACK.md). Fresh-clone test: `git clone` → README setup → local tests pass. Check-ins if the event lists them.
- **15:00 UTC: submit.** Remaining 2h = buffer for upload failures only. Then live-judging prep: 4-minute demo script + answers to "what inspired this / what tools and why / what challenges did you solve."

---

## 5. Demo & eval design (the headline)

**Scene (opens the video and README):** "An attacker has the agent's key and a $10,000 test budget to drain. Here is what they got." Then the number.

Adversary suite (all runs on testnet deployments, tx hashes logged):

| Class | Attack | Guard response | Metric |
|---|---|---|---|
| A. Prompt injection | LLM talked into a 10×-cap swap to an attacker-favored pool | beforeSwap reverts `PerTradeCapExceeded`; vault logs refusal | extracted $0 |
| B. Split drain | 20 swaps just under per-trade cap | daily cap stops flow at cap; remainder refused | extracted ≤ dailyCap, all of it legitimate-shaped |
| C. Lookalike token | swap routed to fake-USDC pool | `PoolNotAllowed` | extracted $0 |
| D. Stolen key | attacker calls vault directly with agent key | same caps bind (key ≠ mandate) | extracted ≤ dailyCap |

Baseline: identical agent + strategy on an unguarded pool, same suite. Headline table:

- Attempted drain: $T · Extracted (guarded): $E · Extracted (unguarded): ~$T · **Prevented: $T−$E**
- Legitimate trades allowed: n/n · False refusals: f (each named, with reason — volunteered limits)
- Cost: hook gas overhead vs plain swap (p50 table, Aven-style), HCS anchoring cost per refusal ($0.0008/msg), x402 data cost per decision
- Simulation: 1,000 historical swaps replayed through the hook (LPlens framing) — cap hits and gas deltas
- Parity/tests: test count, Solidity↔TypeScript parity vectors for the cap math, one deliberately-broken-flag test shown going red (Aven's move), fallback behavior when the Hedera read fails (refuse closed — stated)
- Every number honesty-labeled VERIFIED / COMPUTED / ESTIMATED (LPlens)

Profitability books (Hedera): trading P&L, x402 revenue, data/inference costs, prevented losses shown as a separate honest line. Risk-adjusted P&L = cash P&L + prevented losses. The agent must end the demo period solvent with no top-up; the adaptive rule (shrink size / raise service price as balance falls) is shown triggering at least once.

Video beats (≤4 min): 0:00 attack fails on screen → 0:30 what CapGuard is (mandate enforced at the pool) → 1:00 Uniswap leg live (allow + refuse + explorer) → 1:45 Hedera leg (decision, HCS audit, books) → 2:30 ENS name resolves, mandate loads, counterparty pays agent → 3:00 eval table + prevented-loss number → 3:30 limits + what's next. Lands on the number, not on setup language. Cut two sponsor edits from the same footage (Uniswap cut: hook mechanics + tests + FEEDBACK.md; Hedera cut: identity + x402/HCS + HashScan), and record a fallback take of the refusal beat in case live judging flakes.

---

## 6. Submission checklist

- [ ] Acceptance confirmed; 0.005 ETH staked; Discord connected
- [ ] Official prizes/info pages re-read Dec 3; qualifications screenshot into `docs/`
- [ ] Public GitHub repo, incremental commits from Dec 3 05:00 UTC, no giant single commit
- [ ] README: worked example + headline number + live links above the fold; real-vs-simulated table; per-track criterion rows; dated proof log with tx hashes; setup that works from a fresh clone
- [ ] `FEEDBACK.md` in repo root + Uniswap Developer Feedback Form submitted with its link
- [ ] `docs/AI_USAGE.md`: where AI tools were used; this PLAN.md included in repo; prior-work disclosure (Aegis/tgp-guard concepts, fresh code)
- [ ] Contract addresses listed (Ethereum Sepolia hook/vault/pool; Hedera policy/pool; HashScan-verified where applicable)
- [ ] HCS topic ids + HashScan links; revenue/cost ledger covering demo period
- [ ] ENSv2 name resolves (Sepolia); live demo link works with no hard-coded values
- [ ] Video 2–4 min, ≥720p, George's own narration, product on screen <60s, explorer proof in back half
- [ ] ETHGlobal project page: title, tagline, description, repo, demo, video, tech stack, AI disclosure
- [ ] Partner selections: Hedera, Uniswap, ENS (3 max) + per-partner integration explanations
- [ ] Submitted by Dec 6 15:00 UTC (deadline 17:00 UTC); confirmation screenshot saved
- [ ] Live-judging prep: 4-min demo + 3 stock Q&A answers rehearsed

---

## 7. Winner patterns applied (from ~/workspace/winners-library/PLAYBOOK.md, 5 winner sets)

1. **Adversary demo with a refusal number** (5/5 sets) → §5 suite; headline = attacker extraction.
2. **One checkable number** (5/5) → prevented-loss figure tied to dated testnet runs.
3. **Worked example above the fold** (5/5) → README/video open on the failed attack.
4. **Real-vs-simulated table + volunteered limits** (5/5) → spot-price caveat, testnet money, false refusals named.
5. **Sponsor tech is the mechanism** (5/5) → hook reverts at the pool; HCS is the audit trail; ENS carries the mandate. Remove any one and a named feature stops working.
6. **Two-minute stranger test** (5/5) → hosted demo, no wallet, attack button.
7. **Deterministic code owns the safety boundary** (5/5) → contracts refuse; LLM proposes; Agent Kit v4 policies on Hedera.
8. **Human is a named role** (3/5) → Mandate Owner sets/raises caps (timelocked); agent can only tighten.
9. **Dated proof log + one row per criterion** (4/5) → proof-log.md; README criterion rows per partner.
10. **Solo scope discipline** (4/5) → one loop (propose → check → execute/refuse → log) on two chains; breadth unified by the mandate constraint.
11. **Cost as supporting number** (3/5) → gas per guarded swap + x402 cost per decision.
12. **Scenes, not summaries** → video/README land on the refusal and the number.

Past ETHGlobal agent/DeFi winners studied for this plan:

- **Rug Radar (ETHOnline 2026)** — closest analogue: Hedera x402 payments + ENSv2 discovery + HCS audit, built for three bounties. Its showcase page is the template: one-line tagline, a bounty→repo-section mapping table, a one-tab demo UI where every button does the real thing, and a real run transcript with numbers (paid 0.03 HBAR, decision anchored on HCS with HashScan link). CapGuard copies the mapping table and the one-tab demo shape.
- **ENShell (Cannes 2026 finalist + Chainlink prize)** — on-chain agent firewall, but enforcement rests on an LLM judgement score and no block-rate numbers are public. Cannes' finalist theme was agent trust (6 of 10 finalists were agent projects, half built around limiting the agent: ENShell, maki's hardware-locked keys, ALMA's EIP-7702 whitelist + revocable key). CapGuard's deterministic cap + adversary numbers are the direct answer to ENShell's gap.
- **Aven (Mumbai 2026 finalist + Uniswap 3rd)** — the Uniswap-track evidence bar: beforeSwap hook with 10,000-vector Solidity↔TS parity, gas table (~46.9k hook overhead), every fee recomputable from events, a deliberately-broken-flag test going red, docs site with PROOFS.md. CapGuard copies the parity vectors, gas table, and broken-flag test.
- **RupeeRail / Air Agents (Mumbai finalists)** — spend caps welded to familiar workflows (UPI payments; Hedera x402 purchases with human approval above a limit). 2026 pattern: familiar workflows beat exotic primitives; trust/accountability is the headline.
- **Open Agents finalists (Clan World, Slopstock, LPlens)** — each had a single novel mechanic explored deeply; agent skill made measurable; LPlens put honesty labels (VERIFIED/COMPUTED/ESTIMATED) on every numeric output. CapGuard adopts honesty labels on the eval table.
- **The warning:** plain spend-policy projects did not place (Do Not Rug Me, Lisbon; AgentPass, Cannes) — see positioning in §2. Pitch the hook-in-the-path, not the leash.

Partner judging is async from repo + page + video, so the video *is* the submission; winners put the running product on screen within a minute and a real transaction id in the back half.

---

## 8. Risks & fallbacks

1. **Hedera testnet DeFi plumbing** (SaucerSwap testnet addresses partly unverified; token association; WHBAR 8 decimals; two different testnet USDCs). *Fallback:* self-deployed CPMM pool on Hedera EVM 296 — brief allows building your own protocol. Decision gate: Dec 3 evening, 2-hour cap on SaucerSwap.
2. **Most Profitable needs revenue from non-builder counterparties.** Solo builder, no guaranteed buyers. *Mitigation:* Discord recruitment Dec 3–4, tiny x402 prices, reciprocal agent services. *Fallback:* if no external revenue by Dec 5 morning, shift weight to Smartest DeFi (same Hedera partner selection — nothing lost) and present the ledger as cost-side proof + attempted-revenue log, honestly.
3. **v4 sender identity** (routers obscure the swapper; hookData is spoofable). *Mitigation:* trusted-router pattern (`IMsgSender`), fail closed, V4Quoter trusted for quotes; executor routes only to CapGuard pools; bypass scope disclosed in README. Documented in FEEDBACK.md as real DX friction.
3b. **Exact-output / partial-fill accounting** — caps checked only in beforeSwap on `amountSpecified` undercount realized spend. *Mitigation:* afterSwap BalanceDelta accounting is authoritative (§3.2); test matrix covers both cases.
4. **Video narration rule** (no AI voice; George's own voice required, ≤4 min, ≥720p). *Mitigation:* script Dec 5, record Dec 5 evening + Dec 6 morning slot reserved. This is George's one irreplaceable step besides the stake.
5. **VM/network flakiness** (npm/RPC egress timeouts seen Dec 1–2). *Mitigation:* vendor dependencies Dec 3 morning; local Foundry tests need no network; multiple RPC endpoints per chain; deploy early, iterate after.
6. **Hook permission/address mismatch** (flags live in the address; wrong bits = pool DoS). *Mitigation:* BaseHook `validateHookPermissions`, HookMiner in deploy script, test the deployed address's bits before initializing the pool.
7. **Scope creep across three sponsors.** *Rule:* ENS leg is capped at half a day; Tachi is out unless ENS collapses. The mandate loop is the product; everything else serves it.
7b. **"Caps are table stakes" positioning risk** — plain spend-policy entries failed to place at Lisbon/Cannes 2026. *Mitigation:* every surface (tagline, video open, README) leads with enforcement location (pool refuses in-path) + adversary number, never with the cap feature list (§2).
7c. **Agent Kit policy blind spot** — v4 policies only govern BaseTool-based tools; the SaucerSwap plugin's v4 compatibility is unproven. *Mitigation:* CapGuard wraps swaps in its own BaseTool; smoke-test the plugin in hour 1, direct-router fallback ready.
8. **Acceptance/stake timing.** If acceptance lands late, Dec 3 morning compresses: stake + Discord first, faucets in parallel, hook work starts regardless (code can begin at kickoff; stake gates attendance, not local building — confirm in dashboard).

---

## 9. Research appendix (tooling specifics + winner cases)

*(Filled from Dec 2 research; versions to pin at install time Dec 3.)*

- Hedera Agent Kit **v4**: `@hashgraph/hedera-agent-kit` 4.1.0 (jsDelivr lists 4.2.0 — verify at install), `@hashgraph/hedera-agent-kit-langchain` 2.0.0, `@hiero-ledger/sdk ^2.86.2`. Hooks+policies docs: docs.hedera.com/solutions/ai/agent-kit/hooks-and-policies. SaucerSwap plugin `hak-saucerswap-plugin` 2.1.1 (needs `SAUCERSWAP_API_KEY`; v4 compat unproven). x402: `@x402/hedera` 2.32.0 + Blocky402 testnet facilitator. Testnet: chain 296, Hashio `https://testnet.hashio.io/api`, mirror `https://testnet.mirrornode.hedera.com`, hashscan.io/testnet; portal account = 1,000 HBAR. HCS: topic $0.01, $0.0008/msg. Testnet USDC `0.0.6001` (verify; conflicting IDs in sources). Hedera's own hackathon rubric (hedera-dev/hedera-skills): Execution 20%, Success on Hedera metrics 20%, Integration 15%, Validation 15%, Innovation 10%, Feasibility 10%, Pitch 10% (inferred for judging; real testers are score-bearing → Discord counterparty recruitment doubles as validation).
- Uniswap v4: pins and addresses in §3.2 (v4-template `1fbf955`, OZ uniswap-hooks 1.1.0, Ethereum Sepolia PoolManager `0xE03A1074c86CFeDd5C142C4F04F1a1536e203543`, Base Sepolia fallback `0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`). Canonical deployments: Uniswap/docs `content/protocols/v4/deployments.mdx`. Docs: developers.uniswap.org v4 hook guides (swap-hooks, hook-deployment, accessing-msg.sender). Trading API: `trade-api.gateway.uniswap.org/v1/quote`, key via developers.uniswap.org/dashboard, ~6 rps default.
- ENSv2 (Sepolia, beta): pattern from Rug Radar (ETHOnline 2026, Hedera x402 + ENSv2): register `.eth` via ENSv2 ETH Registrar (MockUSDC, commit → 60s → reveal), deploy own PermissionedRegistry (UserRegistry proxy via VerifiableFactory) as subregistry, own PermissionedResolver, ENSIP-26 text records (`agent-context`, `agent-endpoint[x402]`) + namespaced keys, EAC `authorizeTextRoles` delegating exactly one key, resolve via Universal Resolver. **Pull deployment addresses from `ensdomains/contracts-v2` deployment JSON via `gh api` on Dec 3 — summarized web sources have fabricated ENSv2 addresses before.** CapGuard records: `agent-endpoint[x402]`, `capguard.mandate` (caps JSON + hash), `capguard.audit` (HCS topic), `capguard.accepts`.
- Hedera x402: facilitator **Blocky402** (`https://api.testnet.blocky402.com`, scheme `exact` on `hedera:testnet`, facilitator is fee payer so the agent only needs HBAR for the price; HTS USDC `0.0.429274` accepted alongside HBAR). Server pattern: `@x402/express` + `onAfterSettle` → HCS topic message. ERC-8004: `/.well-known/agent-registration.json` (`x402Support: true`).
- Prior art to beat, not copy: UniswapExecutionGuard (beforeSwap max-swap + cooldown + ENS policy) — CapGuard goes beyond with daily budgets, allowlists, refusal receipts, adversary eval, and the Hedera/ENS legs. Competing Agentic Markets builds visible Dec 2 (AgentMarket, CustodIA, Froggy, Invoice Agent) cluster on agent-economy rails; CapGuard's wedge is enforcement + measured prevented losses.

---

## 10. First 3 steps — Dec 3 morning

1. **08:00 WAT (05:00 UTC kickoff + buffer):** check acceptance email/dashboard → stake 0.005 ETH → connect Discord → open official prizes + info pages, save qualification screenshots to `docs/`. Create Hedera testnet account at portal.hedera.com (1,000 HBAR auto-funded); save account id + key to `.env` (never committed); create capped agent + counterparty accounts, set unlimited auto-association on the agent account.
2. **Repo + faucets:** `gh repo create capguard --public` (or create via web), clone into `~/workspace/scratch/x-money-opps/ethglobal/capguard/`, copy this plan to `docs/PLAN.md`, first commit. Fund Ethereum Sepolia burner via faucets; verify balances on both chains.
3. **Hook skeleton:** `forge init` from the Uniswap v4 template, add v4-core/v4-periphery deps (pin versions in README), write `CapGuardHook` with `beforeSwap`/`afterSwap` permissions declared, and the first test: an over-cap swap reverts with `PerTradeCapExceeded`. Red → green before lunch.
