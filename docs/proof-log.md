# CapGuard Proof Log

Every claim in the submission traces to an entry here: a tx hash, an HCS
sequence, a test run, or a dated observation. Updated as proof lands.

## Uniswap leg (Ethereum Sepolia)

| Item | Evidence |
|---|---|
| Hook test suite | `forge test` — 25/25 pass (2026-12-03): caps on realized spend incl. exact-output + partial fill, split-drain daily stop, quoter quota safety, router trust, stolen-key withdrawal refusal, slippage bound, gas overhead |
| TS↔Solidity parity | 40 vectors / ~280 steps replay identically in `agent/src/mandate.ts` and `contracts/test/Parity.t.sol` (2026-12-03) |
| Deployment | 2026-12-03: 28 txs, all status 0x1; total gas 39,414,427; total cost 0.000118 ETH. Hook `0x6F987E3A0F18888b1568b1B552B71Ecd1D79C0C0` ([Etherscan](https://sepolia.etherscan.io/address/0x6F987E3A0F18888b1568b1B552B71Ecd1D79C0C0)) — low 14 bits `0xC0` = beforeSwap+afterSwap only. Registry `0xD6d43C6723Ac17249FFDa20df634cEbb1B829A02`, vault `0x3A020D77078B623ddB22360AD3B77A504aAdfD21`, mUSDC `0x8D1C97cCe8Cb89Ce86a2d8A8f878Fdf0b0d12a72`, mTOK `0xfc44a80E86D9eb560a98A649a79ef989Fa5fCf31`, pool `0x7ca83ec94d522402ed49c4135324a3e415556e348eedf73c8fc9c87c561d8df5` (fee 3000, tickSpacing 60, seeded). Hook CREATE2 deploy tx [`0x49695dcd…`](https://sepolia.etherscan.io/tx/0x49695dcd101e5813e6a4b11f2037e339927cb4a1898aa6791459e3892269da9f). Full record: `contracts/deployments/sepolia.json`, `contracts/broadcast/Deploy.s.sol/11155111/run-latest.json` |
| Allow tx (50 mUSDC) | [`0x1b78c8fb…`](https://sepolia.etherscan.io/tx/0x1b78c8fba782f5f4cd50c6a49c405aed2f7e626f4004011bfe9249ae2f86bea9) — `SwapAllowed` emitted; spent 50 mUSDC, received 49.85 mTOK (2026-12-03) |
| Refuse tx (500 mUSDC, SwapRefused receipt) | [`0x1d5e4b80…`](https://sepolia.etherscan.io/tx/0x1d5e4b805493029fb969e00c50a57d4b27e14ce596d5f37921451a85237bbf8e) — `SwapRefused` receipt persisted; reason selector `0xef5907b5`, mandateHash `0x27199438ad26b3f834ffa0f95fa4df691607bb4e7b8e90b65279394c739f1528`; tx status 0x1, zero tokens moved (2026-12-03) |
| Split-drain txs | pending (Dec 5 eval) |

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
| Name + records | `agent.capguard-agent.eth` registered 2026-12-03 (parent `capguard-agent.eth`); own subregistry `0x10356e1238c6CC5E79134D362538Ad6d247700f6`, own resolver `0xF11608Aa523D360A38e55a01f963EA5a7B192D52`; addr→vault, `capguard.mandate` JSON with live mandateHash, `capguard.accepts`; EAC delegation of exactly the `capguard.mandate` text key to `0xfFDd2f83555c64d1CaA17f5646C08b80013ED38b` |
| Live resolution | Verified in ENSRegister run: UniversalResolverV2 `resolve()` returned vault address + mandate JSON for `agent.capguard-agent.eth` (script `require()` checks passed) |

## Adversary eval (Dec 5)

Pending. Attack classes: stolen key, prompt-injected drain, split drain,
exact-output smuggle; ≥8 attempts each vs an unguarded baseline agent.
Results land in `eval/results/` with tx hashes.
