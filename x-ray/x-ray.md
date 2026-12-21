# X-Ray Report

> Transient Labs Stacks 2.8.0 | 1720 nSLOC | 38455c9 (`v2.8.0`, plus uncommitted doc and comment changes) | Foundry, Solidity 0.8.30, EVM osaka | 20/12/26

---

## 1. Protocol Overview

**What it does:** NFT sales contracts: an escrow auction house for existing ERC-721 tokens, and two drop minters that sell newly minted tokens from Transient Labs creator contracts.

- **Users**: sellers and bidders on `TLAuctionHouse`; drop admins (the NFT contract's owner or `ADMIN_ROLE`) and minters on `TLStacks721` / `TLStacks1155`; keepers that settle auctions or retry payouts.
- **Core flow**: a seller escrows an NFT in `TLAuctionHouse` and it sells by reserve auction, buy now, or private sale; a minter pays a `TLStacks*` drop and the NFT contract mints to the recipient.
- **Key mechanism**: push payments with credit fallback (`claimableFunds`, `claimableNft`); ERC-2981 royalties capped at 10% and 10 recipients; marathon (velocity) drops whose public window changes per token minted.
- **Token model**: no protocol token. ETH or allowlisted ERC-20s as payment; ERC-721 (auction house, `TLStacks721`) and ERC-1155 (`TLStacks1155`) as goods.
- **Admin model**: one `Ownable2Step` owner per contract, renouncing disabled, no timelock; each owner is a Transient Labs multisig in production (per spec, README "Ownership policy"). Drop configuration authority comes from each NFT contract's own owner and roles.

For a visual overview of the protocol's architecture, see the [architecture diagram](architecture.svg).

### Contracts in Scope

| Subsystem | Key Contracts | nSLOC | Role |
|-----------|--------------|------:|------|
| Auction house | TLAuctionHouse, TLAuctionHouseUtils | 581 | Escrow listings, bids, settlement, payouts, recovery claims |
| Drop minters | TLStacks721, TLStacks1155, TLStacks721Utils, TLStacks1155Utils, CommonUtils | 1028 | Drop configuration, purchase, fee split, marathon schedule |
| Lookups | CreatorLookup, RoyaltyLookup | 43 | Primary-sale detection (collection `owner()`), ERC-2981 royalty quote |
| Shared libraries | TransferHelper, SanctionsCompliance, CurrencyAllowlist | 53 | ETH/ERC-20 transfer wrappers, sanctions screening, currency allowlist |

The remaining 15 nSLOC are the three interfaces (`ICreatorLookup`, `IRoyaltyLookup`, `IChainalysisSanctionsOracle`).

### How It Fits Together

The core trick: every sale finishes in one transaction that delivers the NFT first, then pushes each payment with a bounded call, and any payment that can't be pushed becomes a claimable credit instead of a revert.

### Auction: list → bid → settle

```
TLAuctionHouse.list()
  ├─ _list(): allowlist + not already listed + ownerOf == msg.sender
  ├─ retires any stale claimableNft for the token       ← NftClaimRetired
  ├─ _storeListing()                                     ← uint40/uint128 range checks
  └─ _transferNft(seller → this)                         ← escrow; ownerOf re-checked
TLAuctionHouse.bid()
  ├─ _escrowFunds(): ETH msg.value or ERC-20 pull (balance-delta checked)
  ├─ anti-snipe: bid in last 5 min extends duration
  └─ _payout(previous bidder)                            ← failed refund → claimableFunds
TLAuctionHouse.settleAuction()          (anyone, after end)
  └─ _completeSale()
       ├─ _isPrimarySale() → CreatorLookup.getCreator()  ← try/catch, failure = secondary
       ├─ _quoteRoyalties()
       │    ├─ _checkRoyaltyLookupGas()                  ← reverts if < ~213k left
       │    └─ RoyaltyLookup.getRoyalty() → nft.royaltyInfo()  ← all remaining gas, failure = no royalty
       ├─ _transferNft(this → highest bidder)            ← NFT delivered before any money moves
       └─ _payout() × (protocol fee, ≤10 royalties, payoutReceiver)
```

### Buy now / private sale

```
TLAuctionHouse.buyNow(expectedListingId, maxPrice)
  ├─ listing id / currency / price / recipient checks
  ├─ delete listing
  ├─ _escrowFunds(buyNowPrice)
  └─ _completeSale()                                     ← same path as settlement
```

### Recovery when settlement can't complete

```
TLAuctionHouse.cancelUnsettledAuction()
  ├─ bidder after end + 7 days, seller after end + 30 days
  ├─ _credit(highest bidder, bid)                        ← no external calls
  └─ claimableNft[nft][id] = seller
TLAuctionHouse.claimFunds(to) / retryPayout(beneficiary) / claimNft(to)
  └─ not gated by pause
```

### Drop purchase

```
TLStacks721.purchase() / purchaseSelected() / TLStacks1155.purchase()
  ├─ _validatePurchase(): sanctions, expectedRound, phase, merkle proof (presale), allowance
  ├─ currency + maxCostPerToken checks
  ├─ _updateDropState(): supply -= n; numberMinted += n; velocity drop moves publicDuration
  ├─ _settleUp(): ETH push to payoutReceiver + protocolFeeReceiver, or ERC-20 transferFrom buyer
  └─ ERC721TL.externalMint() / ERC1155TL.externalMint()   ← external call after state updates
```

---

## 2. Threat & Trust Model

### Protocol Threat Profile

> Protocol classified as: **NFT marketplace (escrow auction)** with **primary-sale minting** characteristics

No profile in the DeFi type library fits: there is no oracle price, share accounting, or lending. The relevant threats come from the composability profile instead: arbitrary NFT and ERC-20 contracts called during sales, callback reentrancy, gas griefing by payees and royalty contracts, and front-running of listing changes.

### Actors & Adversary Model

| Actor | Trust Level | Capabilities |
|-------|-------------|-------------|
| Auction house owner | Trusted (multisig, per spec) | Instant: protocol fee (≤5%) and receiver, sanctions oracle, currency allowlist, creator and royalty lookup addresses, `payoutGasLimit`, `minRoyaltyLookupGas`, pause, per-listing `removeProtocolFee`. Cannot move escrow. Ownership transfer is two-step; renounce is disabled. |
| Stacks owner | Trusted (multisig, per spec) | Instant: per-token protocol fee (uncapped), seller fees (≤5%), fee receiver, sanctions oracle, currency allowlist, pause, `waiveSellerFee`, `withdrawFunds` (stray balances only, since purchases push funds). |
| Drop admin | Bounded (only drops on NFT contracts where it is owner or `ADMIN_ROLE`) | Configure, update, and close drops; sets price, schedule, merkle root, payout receiver, decay rate. Updates are paused with the contract; `closeDrop` is not. |
| Seller | Bounded (only its own listing) | List, update before the first bid, delist before the first bid, change payout receiver, cancel an unsettled auction 30 days after it ends. |
| Bidder / buyer / minter | Bounded (pays for what it receives) | Bid, top up (not in the last 5 minutes), buy now, purchase. A bidder can cancel an unsettled auction 7 days after it ends. |
| Keeper / anyone | Bounded (no fund control) | `settleAuction`, `retryPayout` to the original beneficiary. |
| Sanctions oracle, creator lookup, royalty lookup | Trusted dependencies | Owner-set. The oracle can block parties and revert sales; the lookups decide primary vs secondary and the royalty split. |

**Adversary Ranking:**

1. **Malicious NFT or royalty contract** — sellers list arbitrary ERC-721 contracts, so `ownerOf`, `transferFrom`, `royaltyInfo`, and `owner()` are attacker code during listing and settlement.
2. **Griefing payee** — sellers, bidders, payout receivers, and royalty recipients can be contracts that revert or burn gas on receipt.
3. **Front-runner** — races to front-run listing updates, relists, drop reconfiguration, and fee changes against pending bids or mints.
4. **Compromised owner** — a multisig signer quorum (per spec), or the deployer EOA before handover, can redirect fees, swap lookups, pause new sales, or freeze parties through the oracle.
5. **Malicious ERC-20** — only via the owner allowlist, but fee-on-transfer, false-returning, or hooked tokens hit every escrow and payout path.

See [entry-points.md](entry-points.md) for the full permissionless entry point map.

### Trust Boundaries

- **Owner → auction house configuration** — multisig approval (per spec) but no timelock; the most consequential instant action is `setRoyaltyLookup` / `setCreatorLookup` (`TLAuctionHouse.sol:676-694`), which changes royalty routing for every listing already live.
- **Owner → stacks fees** — multisig approval (per spec) but no timelock and no cap on `protocolFee` (`_setProtocolFeeSettings`, `TLStacks721.sol:627`); buyers are protected only by sending exact `msg.value` or an ERC-20 allowance.
- **NFT contract → stacks authority** — `_isDropAdmin` (`TLStacks721.sol:654`) trusts the NFT contract's own `owner()` and `hasRole`, so whoever controls a creator contract controls its drops.
- **Auction house → NFT / royalty code** — the lookups and NFT calls run arbitrary code inside `nonReentrant` sale paths; failures fall back to secondary sale with no royalty rather than reverting (`_isPrimarySale:967`, `_quoteRoyalties:1055`).
- **Auction house → sanctions oracle** — a configured oracle that reverts blocks every screened path, including claims (`_claimFunds:572`); the zero address disables screening (`SanctionsCompliance.sol:55`).

### Key Attack Surfaces

- **Royalty lookup gas floor and fallback** &nbsp;&#91;[G-69](invariants.md#g-69), [I-17](invariants.md#i-17), [X-4](invariants.md#x-4)&#93; — `_checkRoyaltyLookupGas:1044` and `_quoteRoyalties:1055` were rewritten in the latest commit; worth confirming the `minGas + minGas/63 + 10k` floor holds for every caller and that gas left after a burning lookup is enough for delivery and 12 payouts.

- **Payout credit fallback with ERC-20 balance deltas** &nbsp;&#91;[I-11](invariants.md#i-11), [E-1](invariants.md#e-1)&#93; — `_payout:991` treats a false-returning transfer as paid when the full balance moved, credits it when nothing moved, and reverts otherwise; worth tracing hooked or fee-on-transfer tokens through each branch.

- **Escrow NFT claims across relists** &nbsp;&#91;[I-9](invariants.md#i-9)&#93; — `cancelUnsettledAuction:447` writes `claimableNft`, and `_list:797` retires a stale claim when the token comes back; worth checking that no sequence of cancel, external transfer, and relist lets two parties withdraw the same token.

- **Primary-sale detection by collection owner** &nbsp;&#91;[X-1](invariants.md#x-1)&#93; — `_isPrimarySale:967` compares the seller with `CreatorLookup.getCreator` at settlement time; worth checking ownership changes and failing lookups between listing and settlement.

- **Royalty capping and recipient filtering** &nbsp;&#91;[I-14](invariants.md#i-14), [X-2](invariants.md#x-2), [X-3](invariants.md#x-3)&#93; — `_capRoyalties:1022` zeroes the zero address and this contract while keeping array length; worth confirming the remainder arithmetic in `_completeSale:1071` cannot underflow with a 5% fee and a 10% royalty budget.

- **Packed storage round trips** &nbsp;&#91;[G-66](invariants.md#g-66), [G-67](invariants.md#g-67), [G-68](invariants.md#g-68), [I-16](invariants.md#i-16)&#93; — `_storeListing:904`, `_storeDrop` (`TLStacks721.sol:703`, `TLStacks1155.sol:697`) and the direct writes in `topUpBid` and `_updateDropState` are new in 38455c9; worth checking every narrowing cast has a guard or a proven bound.

- **Marathon drop schedule arithmetic** &nbsp;&#91;[G-64](invariants.md#g-64), [G-65](invariants.md#g-65), [I-1](invariants.md#i-1)&#93; — `_updateDropState` (`TLStacks721.sol:846`, `TLStacks1155.sol:767`) saturates negative and positive decay before multiplying; worth tracing phase boundaries in `_getDropPhase:731` as `publicDuration` moves.

- **Mint fee settlement and owner-set protocol fee** &nbsp;&#91;[I-15](invariants.md#i-15), [E-2](invariants.md#e-2), [E-3](invariants.md#e-3)&#93; — `_settleUp` (`TLStacks721.sol:883`) pushes ETH to the payout receiver with no gas cap, and `protocolFee` has no upper bound; worth confirming what a buyer is committed to when fee settings change in the same block.

- **Round-bound replay protection** &nbsp;&#91;[I-7](invariants.md#i-7)&#93; — `expectedRound` and `expectedListingId` guard purchases, bids, waivers, and `removeProtocolFee`; worth checking each path that starts a new round or listing id bumps it before any value moves.

### Protocol-Type Concerns

**As an NFT marketplace:**
- `_transferNft:957` re-checks `ownerOf` after transfer but trusts it as the only delivery proof; a non-standard ERC-721 decides whether that proof means anything.
- `bid:319-321` pushes the end out to `EXTENSION_TIME` from the latest bid, with no cap past `MAX_AUCTION_DURATION` (`I-5` is On-chain=No by design).

**As a primary minter:**
- `purchase` (`TLStacks721.sol:464-470`) updates drop state, then pushes payment, then calls `externalMint`; payees and the creator contract run code after state is written, with `nonReentrant` as the barrier to re-entry across drops.

### Temporal Risk Profile

**Deployment & Initialization:**
- Constructors set the initial owner directly (no initializer), and the deployer EOA holds every owner power until the multisig calls `acceptOwnership` (per spec; checklist in `docs/trust-model.md` §12); `RoyaltyLookup` and `CreatorLookup` are CREATE2-deployed with `CONSTRUCTOR_ARGS=0x` (`Makefile`), and pinning `evm_version = "osaka"` changes their metadata hash and so their addresses.
- `minRoyaltyLookupGas` starts at 200k and `payoutGasLimit` at 1e5 (`TLAuctionHouse.sol:56-57`); both are owner-tunable with no bound except `payoutGasLimit != 0`.

**Deprecation:**
- 2.8.0 replaces auction house 2.6.1, whose ABI changed (royalty engine removed, two-argument `removeProtocolFee` removed); listings and credits on the old deployment stay on the old deployment.

### Composability & Dependency Risks

**Dependency Risk Map:**

> **Listed ERC-721 contracts** — via `TLAuctionHouse._list`, `_transferNft`, `RoyaltyLookup._getERC2981RoyaltyInfo`, `CreatorLookup.getCreator`
> - Assumes: `ownerOf` and `transferFrom` are honest; `royaltyInfo` returns a sane split
> - Validates: post-transfer `ownerOf`; royalty capped to 10% / 10 recipients; lookup failures caught
> - Mutability: arbitrary, possibly upgradeable
> - On failure: listing or settlement reverts; lookup failure = secondary sale with no royalty

> **Transient Labs creator contracts (ERC721TL / ERC1155TL)** — via `_isDropAdmin`, `_isApprovedMintContract`, `externalMint`
> - Assumes: `owner()`, `hasRole`, and `externalMint` follow tl-creator-contracts 4.1.1
> - Validates: `APPROVED_MINT_CONTRACT` role; 1155 token must exist
> - Mutability: upgradeable by the creator
> - On failure: purchase reverts

> **Sanctions oracle** (Chainalysis today; moving to a maintained or self-run oracle, per spec) — via `SanctionsCompliance._isSanctioned`
> - Assumes: `isSanctioned` returns a bool and does not revert
> - Validates: none; unset oracle means no screening; nothing on-chain shows whether the list is current
> - Mutability: owner can swap it instantly
> - On failure: every screened path reverts

> **Allowlisted ERC-20s** — via `_escrowFunds`, `_payout`, `_settleUp`
> - Assumes: standard transfer semantics
> - Validates: balance delta on escrow; balance delta on failed payout; `TransferHelper` handles missing return values
> - Mutability: per token
> - On failure: escrow reverts; payout credits or reverts depending on balance movement

**Token Assumptions** *(unvalidated only)*:
- Rebasing ERC-20s: assumes escrowed balances don't change between bid and payout — impact if violated: `claimableFunds` and live bids no longer match the contract balance. Mitigated only by the owner allowlist.

---

## 3. Invariants

> ### 📋 Full invariant map: **[invariants.md](invariants.md)**
>
> A dedicated reference file contains the complete invariant analysis — do not look here for the catalog.
>
> - **69 Enforced Guards** (`G-1` … `G-69`) — per-call preconditions with `Check` / `Location` / `Purpose`
> - **17 Single-Contract Invariants** (`I-1` … `I-17`) — Conservation, Bound, Ratio, StateMachine, Temporal
> - **4 Cross-Contract Invariants** (`X-1` … `X-4`) — caller/callee pairs that cross scope boundaries
> - **3 Economic Invariants** (`E-1` … `E-3`) — higher-order properties deriving from `I-N` + `X-N`
>
> Every inferred block cites a concrete Δ-pair, guard-lift + write-sites, state edge, temporal predicate, or NatSpec quote. The **On-chain=No** blocks are the high-signal ones — each is simultaneously an invariant and a potential bug. Attack-surface bullets above cross-link directly into the relevant blocks (e.g. `[X-4]`, `[I-17]`).

---

## 4. Documentation Quality

| Aspect | Status | Notes |
|--------|--------|-------|
| README | Present | `README.md`: features, behavior notes, gas guidance, ownership policy (multisig owners), 2.8.0 release notes, deployments |
| NatSpec | ~630 tags | Every external function documented, including revert conditions and pause exemptions |
| Spec/Whitepaper | Present | `docs/trust-model.md`, `docs/entry-points.md`, `docs/invariants.md`, `docs/presale-merkle.md`; two external audit reports plus the team response in `audit/` |
| Inline Comments | Thorough | Overflow and saturation reasoning is commented at each narrowing cast |

---

## 5. Test Analysis

| Metric | Value | Source |
|--------|-------|--------|
| Test files | 14 (`.t.sol`), 28 Solidity files under `test/` | File scan (always reliable) |
| Test functions | 391 | File scan (always reliable) |
| Line coverage | 99.79% (941/943); TLAuctionHouse 100% | Coverage tool (requires compilation) |
| Branch coverage | 99.40% (334/336); one branch uncovered in each stacks contract | Coverage tool (requires compilation) |

### Test Depth

| Category | Count | Contracts Covered |
|----------|-------|-------------------|
| Unit | 221 | TLAuctionHouse, TLStacks721, TLStacks1155, CreatorLookup, RoyaltyLookup |
| Stateless Fuzz | 151 | All three sales contracts |
| Stateful Fuzz (Foundry) | 19 | TLAuctionHouse (6: solvency, NFT custody, listing shape, fee bounds), TLStacks721 (7), TLStacks1155 (6) |
| Fork | 0 | none |
| Formal Verification | 0 | none |

### Gaps

- No formal verification of the packing casts or the marathon schedule arithmetic.
- No fork tests against deployed Transient Labs creator contracts or the live sanctions oracle.

---

## 6. Developer & Git History

> Repo shape: normal_dev — 78 source-touching commits out of 193, 30/01/23 → 20/12/26. Analyzed branch: `v2.8.0` at `38455c9`.

### Contributors

| Author | Commits (src) | Source Lines (+/-) | % of Source Changes |
|--------|--------:|--------------------|--------------------:|
| Marco Peyfuss | 52 | +10669 / -8012 | 85% |
| koloz | 22 | +1186 / -846 | 10% |
| clanker42069 | 1 | +352 / -185 | 3% |
| mpeyfuss | 10 | +277 / -158 | 2% |

### Review & Process Signals

| Signal | Value | Assessment |
|--------|-------|------------|
| Unique contributors | 4 source identities (7 overall) | Small team |
| Merge commits | 13 of 193 (7%) | Some PR-based review |
| Repo age | 30/01/23 → 20/12/26 | ~3.9 years |
| Recent source activity (30d) | 1 commit | Late change before release (38455c9) |
| Test co-change rate | 73% | Share of source commits that also touch tests — not coverage |

### File Hotspots

| File | Modifications | Note |
|------|-------------:|------|
| src/TLAuctionHouse.sol | 32 | Highest churn; every top attack surface routes through it |
| src/TLStacks721.sol | 31 | Selectable drops and packing added in 2026 |
| src/TLStacks1155.sol | 30 | Mirrors 721 changes |

### Security-Relevant Commits

**Score** = weighted sum of fix-like signals in a commit: message keywords (fix, bug, reentrancy, overflow...), diff patterns (deletes code, changes `require`/`assert`, touches access control or accounting), and change shape (focused = higher). **10+ warrants a manual diff.**

| SHA | Date | Subject | Score | Key Signal |
|-----|------|---------|------:|------------|
| bb92bc6 | 2026-11-01 | audit round one fixes implemented | 19 | tightens access control, 6 src files |
| b0ecb4d | 2026-09-25 | security updates | 19 | >500 source lines, removes guards |
| 8bf63b5 | 2026-11-02 | fix a few last things caught in self-audit | 18 | auth and accounting changes |
| 78000a6 | 2023-09-14 | removed lib | 18 | vendored lib removal |
| 3a52148 | 2026-09-29 | testing improvements + natspec updates | 15 | access control additions |
| 105e494 | 2026-09-26 | adjust royalty quote to go before transferring NFT | 13 | settlement ordering |
| 4085b92 | 2026-09-26 | selectable erc721 mint variant + auction house test fix | 12 | new purchase path |

### Dangerous Area Evolution

| Security Area | Commits | Key Files |
|--------------|--------:|-----------|
| fund_flows | 47 | TLAuctionHouse, TLStacks721, TLStacks1155 |
| oracle_price | 47 | same (sanctions oracle and lookups, not price feeds) |
| access_control | 46 | same |
| state_machines | 46 | same |

### Security Observations

- **Single-developer concentration** — Marco Peyfuss and mpeyfuss together account for 87% of source line additions.
- **Late packing change** — 38455c9 (20/12/26) rewrote storage layout, royalty gas handling, and optimizer settings in one commit across 10 source files (+352 / -185).
- **Royalty engine removed** — `IRoyaltyEngineV1.sol` and `RoyaltyConstants.sol` deleted in 38455c9; royalty routing is now ERC-2981 only.
- **Two external audit rounds** — `audit/` holds v1 and v2 reports for 2.8.0, with all items marked resolved at 8bf63b5, before the packing commit.
- **No tech debt markers** — 0 TODO/FIXME/HACK in `src/`.

### Cross-Reference Synthesis

- **38455c9 postdates both audit rounds** — packing casts and the gas floor (`G-66`…`G-69`, `I-16`, `I-17`, `X-4`) are the code the external audits did not see → highest review priority.
- **TLAuctionHouse is #1 in churn and in attack surfaces** — six of nine surfaces route through `_completeSale` and its helpers.
- **105e494 moved the royalty quote before NFT transfer** — `X-2` and the gas floor both depend on that ordering in `_completeSale:1071`.

---

## X-Ray Verdict

**HARDENED** — tests (unit, stateless fuzz, Foundry invariant), docs (full NatSpec plus a separate spec set), and access control (clear roles, two-step ownership, multisig owners per spec) all reach HARDENED; owner actions remain instant, with no timelock.

**Structural facts:**
1. 1720 nSLOC across 4 subsystems; 3 sales contracts hold all escrow and value flow.
2. 64 state-changing entry points: 8 permissionless, 29 role-gated, 27 owner-only.
3. 391 test functions, including 151 stateless fuzz and 19 Foundry invariant tests; no formal verification.
4. 85% of source line additions come from one author; the last source commit (38455c9) landed after both external audit rounds.
5. No upgradeable contracts; every sales contract has an `Ownable2Step` owner, documented as a multisig in production but not enforced in code.
