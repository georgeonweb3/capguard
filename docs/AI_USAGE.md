# AI Usage & Prior-Work Disclosure

Builder: George Agbe (solo), Start from Scratch track.

## AI usage

This project was built with an AI coding agent (Muse) operating under the
builder's direction during the Dec 3–6, 2026 hacking period: research,
contract and agent code, tests, and documentation were drafted with AI
assistance and reviewed against live sources (Uniswap v4 docs and source,
SaucerSwap docs and testnet API, Hedera docs, ENSv2 contracts repo).
Design decisions, scope, and final verification are the builder's. The
submission video narration is the builder's own voice.

## Prior work

The builder previously explored agent spend-control concepts in two
personal projects (Aegis, tgp-guard) and did pre-event concept exploration
for a v4-hook guard on Nov 28, 2026. No code from those explorations is
reused in this repository: CapGuard's contracts, tests, and agent were
written fresh during the hacking period (see git history, first commit
Dec 3, 2026). The mandate model (per-trade + daily caps, tighten-only
agent rights, refusal receipts) carries over as a design, reimplemented
for Uniswap v4 hooks and Hedera.

## Open-source components

Uniswap v4-core and v4-periphery (GPL/MIT), forge-std, Hedera Hiero SDK,
viem. SaucerSwap testnet contracts are used as deployed; CapGuard's own
CPMM pool is included as a fallback and for on-chain refusal receipts.
