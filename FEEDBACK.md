# Uniswap v4 Developer Feedback — CapGuard (ETHGlobal Agentic Markets)

Written from building a production-shaped v4 hook (spend-mandate enforcement) on Ethereum Sepolia, Dec 3–6, 2026. Friction notes were kept during the build; each item names the exact spot it cost time.

## 1. Sender identity in hooks is the hardest part of a guard hook, and the docs bury it

A spend-cap hook must know *who* is swapping. In `beforeSwap`, `sender` is the router, and `hookData` is caller-supplied (spoofable), so the only sound pattern is a trusted-router allowlist + `IMsgSender.msgSender()`. This pattern is discoverable (docs mention `msgSender()` in passing; Uniswap's own `AccessSenderHook` example helps), but there is no canonical "identity for hooks" guide that states the trust model plainly: which canonical routers implement `msgSender()`, what it returns for nested calls, and how the V4Quoter behaves. We had to reason out the quoter case ourselves: the quoter always reverts its unlock, so exempting it from enforcement is safe and keeps quotes working — but nothing in the docs confirms that reasoning, and getting it wrong either breaks quoting for every integrator or opens a quota bypass. **Ask:** a short "hook identity" page listing, per canonical deployment (Universal Router versions, V4Quoter, PositionManager), whether `msgSender()` is implemented and what it returns.

## 2. Hook reverts surface as `CustomRevert.WrappedError` — decoding guidance is thin

Typed custom errors are the right way to refuse a swap, but integrators and frontends must decode `WrappedError(address, bytes4, bytes, bytes)` to recover the reason. Our vault decodes the inner selector to write refusal receipts; every guard-style hook needs this. **Ask:** publish the WrappedError layout and a reference decoder (Solidity + TS) in the hook guides, including the detail that events emitted before a hook revert roll back — which forces the "catch in the unlock callback and emit a receipt" pattern for anyone who needs refusal evidence. That pattern (try/catch around `poolManager.swap` inside `unlockCallback`) deserves a named example; we derived it from first principles.

## 3. Exact-output and partial-fill accounting is a trap the examples don't warn about

Checking caps on `amountSpecified` in `beforeSwap` looks sufficient in every simple example, and it is wrong: exact-output swaps reveal spend only in `afterSwap`'s `BalanceDelta`, and price-limit partial fills consume less than specified. A production hook shipped with the naive check undercounts both. **Ask:** the swap-hooks guide should state explicitly that `afterSwap` realized-amount accounting is authoritative and `beforeSwap` checks on `amountSpecified` are only an early reject for exact-input. One paragraph would prevent a real bug class.

## 4. Trading API routing for hooked pools

The Trading API cannot route to our testnet hook pool (Labs allowlisting for beforeSwap/afterSwap hooks + insufficient-liquidity responses on thin testnet pools), so the agent quotes via the API for liquid pairs but executes guarded swaps through its own executor. That split is workable, but the boundary is undocumented from the builder side: which hook permissions make a pool unroutable, and what error a builder should expect. **Ask:** document hook-permission routability in the Trading API docs, ideally with the exact error shape for "pool has unallowlisted hook".

## 5. Smaller notes

- `deployCodeTo` + flag-address pattern in tests is smooth; HookMiner + the canonical CREATE2 proxy worked first try in scripts. Good DX here.
- `StateLibrary.getSlot0` is easy to reach for tick-based guards; transient storage pairing between before/afterSwap worked as documented.
- The v4-template pin story (template commit, OZ hooks version) is clear. We pinned and did not upgrade mid-hackathon, per the template's own guidance.
- Sepolia canonical addresses page is accurate and complete (verified PoolManager, Universal Router, V4Quoter, test routers against it on Dec 3).

## What we built with it

CapGuard: a beforeSwap/afterSwap spend-mandate hook (per-trade + daily caps on realized spend, allowlists, cooldown, tick-move slippage bound), a policy registry, and a vault that turns hook reverts into persistent refusal receipts. Repo: *(link)*. The adversary eval (attacker holding the agent's key) is in `eval/`.
