# ENSv2 on Sepolia — verified addresses and registration plan

Source: `ensdomains/contracts-v2`, `contracts/deployments/sepolia/*.json`, fetched 2026-12-03 (raw GitHub). Do not substitute addresses from summarized sources.

| Contract | Address |
|---|---|
| ETHRegistrar | `0xa4449a0dd2b83007553d9b1d28b583a46a805a30` |
| ETHRegistry | `0x67b728a792e789a8978b30cf1b3b641f19354b43` |
| UniversalResolverV2 | `0x85edf8b6b7d4211e2b07aa687506b746357b92cf` |
| VerifiableFactory | `0x118bc31a50d559f7015a8da26d54b3b030cdb70f` |
| UserRegistryImpl | `0x840fa461059862ea466a711e8c98c8de732061c0` |
| PermissionedResolverImpl | `0x7e4b2d59938930168024201752ee5503df402303` |
| MockUSDC (registration payment token, open mint) | `0xd3322b29a7bdee707d1684676f149bf41aa3422f` |

## Registration flow (Dec 4)
1. Mint MockUSDC to the burner (open `mint(to, amount)`).
2. Deploy own subregistry: `VerifiableFactory.deployProxy(UserRegistryImpl, salt, initData)`; deploy own resolver: `deployProxy(PermissionedResolverImpl, salt, initData)`. (Confirm init signatures from the impl ABIs at build time.)
3. ETHRegistrar: `commit(commitment)` → wait MIN_COMMITMENT_AGE → `register(label, owner, subregistry, resolver, duration, paymentToken, referrer)` with MockUSDC approval. Name: `capguard-agent.eth` (check availability via registrar `available(label)` first; fallbacks: `capguard-george`, `capguardguard`).
4. In own subregistry, register `agent` label → `agent.capguard-agent.eth` for the agent fleet subtree story.
5. Resolver records on the agent name:
   - `addr` → AgentVault address
   - text `capguard.mandate` → JSON {caps, hash} matching MandateRegistry state
   - text `capguard.audit` → HCS topic id
   - text `capguard.x402` → risk-check endpoint URL
   - text `capguard.accepts` → `hedera:testnet HBAR, ethereum:sepolia mUSDC`
   - text `agent-endpoint[x402]` (ENSIP-26 style) → same endpoint
6. EAC delegation: grant the agent account text-record edit rights for exactly one key (`capguard.mandate` status updates) via the resolver's EAC roles — demonstrates scoped delegation without giving away the name.
7. Demo: resolve via UniversalResolverV2 `resolve(bytes name, bytes data)` live; counterparty flow reads `capguard.mandate` + `capguard.x402` before paying for a risk check. No hard-coded values in the demo path.

Qualification reminder (ENS track): names registered on Sepolia or Mainnet that resolve; live demo link required; obvious identity/discoverability value, not cosmetic.
