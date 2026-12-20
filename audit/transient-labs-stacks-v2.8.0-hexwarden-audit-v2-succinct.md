# HΞXWARDΞN Security Audit Report

## Transient Labs Sales Protocol v2.8.0

| Field | Details |
| --- | --- |
| **Auditor** | Justin Kalland · HΞXWARDΞN |
| **Assessment Window** | October 3 – October 19, 2026 |
| **Remediation Review** | November 8, 2026 |
| **Audited Commit** | `3a52148d850b354b6307c819cb01e8e2805e937a` |
| **Remediation Commit** | `8bf63b5cee78337a766831156ab904d839feb338` |
| **Scope** | 16 Solidity source files (1,731 nSLOC) |
| **Companion Archive** | `hexwarden-tl-stacks-v2.8.0-archive.zip` (119 executable PoCs + machine-readable agent output) |

---

## Executive Summary

HΞXWARDΞN conducted a security assessment of **Transient Labs Sales Protocol v2.8.0** (`tl-stacks`), combining manual security review, pre-audit threat-model alignment, and an automated agentic investigation backed by executable proofs of concept.

**No Critical or High severity vulnerabilities were identified.** Genuine security risk concentrated in four areas:
1. **Royalty resolution integrity** — permissionless negative-cache poisoning in Manifold V1 and silent zero-royalty suppression on royalty-engine failures.
2. **Cross-lifecycle escrow isolation** — stale NFT recovery claims surviving into a successor seller's escrowed listing.
3. **Cross-actor fee-waiver races** — protocol-owner fee waivers attaching to successor mint rounds or relisted auctions.
4. **Settlement & closing-window edge cases** — stranded credits for non-calling contract receivers, final-window `topUpBid()` bid suppression, future ERC-1155 ID pre-configuration, and extreme arithmetic bounds.

All **10 security findings** (4 Medium, 6 Low) and **4 hardening/documentation improvements** were resolved and independently verified at commit `8bf63b5c`. Three non-contract operational and integration advisories are noted for production deployment and frontend tooling.

### Results Overview

| Severity / Category | Identified | Resolved | Ops / Advisory |
| --- | :---: | :---: | :---: |
| **Critical** | 0 | — | — |
| **High** | 0 | — | — |
| **Medium** | 4 | 4 | — |
| **Low** | 6 | 6 | — |
| **Hardening & Docs** | 4 | 4 | — |
| **Ops & Integration Advisories** | 3 | — | 3 |

### Findings Index

| ID | Title | Severity | Status | Component |
| --- | --- | :---: | :---: | --- |
| [M-01](#m-01--secondary-sale-royalties-can-be-suppressed-via-manifold-v1-cache-poisoning-or-engine-failure) | Secondary-sale royalties can be suppressed via Manifold V1 cache poisoning or engine failure | Medium | Resolved | `RoyaltyLookup` |
| [M-02](#m-02--stale-nft-recovery-claims-can-withdraw-a-successor-listings-escrowed-nft) | Stale NFT recovery claims can withdraw a successor listing's escrowed NFT | Medium | Resolved | `TLAuctionHouse` |
| [M-03](#m-03--cross-actor-front-running-can-redirect-protocol-owner-fee-waivers-onto-successor-sales) | Cross-actor front-running can redirect protocol-owner fee waivers onto successor sales | Medium | Resolved | `TLStacks721`, `TLStacks1155`, `TLAuctionHouse` |
| [M-04](#m-04--failed-payouts-strand-credits-owed-to-non-calling-contract-receivers) | Failed payouts strand credits owed to non-calling contract receivers | Medium | Resolved | `TLAuctionHouse` |
| [L-01](#l-01--final-window-topupbid-can-suppress-higher-competing-bids-without-extending-the-auction) | Final-window `topUpBid()` can suppress higher competing bids without extending the auction | Low | Resolved | `TLAuctionHouse` |
| [L-02](#l-02--erc-1155-drops-can-be-pre-configured-for-uncreated-future-token-ids) | ERC-1155 drops can be pre-configured for uncreated future token IDs | Low | Resolved | `TLStacks1155` |
| [L-03](#l-03--unbounded-schedule-and-velocity-decay-arithmetic-can-panic-or-brick-phase-evaluation) | Unbounded schedule and velocity-decay arithmetic can panic or brick phase evaluation | Low | Resolved | `TLStacks721`, `TLStacks1155` |
| [L-04](#l-04--multiply-before-divide-fee-and-royalty-arithmetic-overflows-on-extreme-unit-erc-20s) | Multiply-before-divide fee and royalty arithmetic overflows on extreme-unit ERC-20s | Low | Resolved | `TLAuctionHouse`, `TLStacks721`, `TLStacks1155` |
| [L-05](#l-05--expired-unbid-listings-can-be-renewed-in-removed-erc-20-currencies) | Expired unbid listings can be renewed in removed ERC-20 currencies | Low | Resolved | `TLAuctionHouse` |
| [L-06](#l-06--reentrant-callbacks-during-listing-or-bidding-can-emit-stale-listing-events) | Reentrant callbacks during listing or bidding can emit stale listing events | Low | Resolved | `TLAuctionHouse` |

---

## Scope, Threat Model & Engineering Constraints

### Scope (16 files · 1,731 nSLOC)
- **Core sales contracts:** `src/TLAuctionHouse.sol`, `src/TLStacks721.sol`, `src/TLStacks1155.sol`
- **Helpers:** `src/helpers/CreatorLookup.sol`, `ICreatorLookup.sol`, `RoyaltyLookup.sol`, `IRoyaltyLookup.sol`, `IRoyaltyEngineV1.sol`
- **Libraries & utilities:** `src/lib/CurrencyAllowlist.sol`, `SanctionsCompliance.sol`, `IChainalysisSanctionsOracle.sol`, `TransferHelper.sol`, `src/utils/CommonUtils.sol`, `TLAuctionHouseUtils.sol`, `TLStacks721Utils.sol`, `TLStacks1155Utils.sol`

### Agreed Threat Model & Trust Boundaries
Established with the Transient Labs team prior to scoring:
- **Protocol owner (multisig):** Trusted to configure fees (hard-capped at 5%), vet and allowlist standard ERC-20s (no fee-on-transfer or rebasing tokens), maintain trusted `CreatorLookup` / `RoyaltyLookup` adapters, and manage the optional sanctions oracle.
- **Collection owners & `ADMIN_ROLE`:** Trusted to manage their own collections' drops, transfer policies, and internal admin coordination.
- **Sellers & buyers:** Mutually untrusted. Protocol enforces cross-party protections (e.g., buyer `expectedListingId`, `expectedRound`, `maxCostPerToken`), while callers remain responsible for sequencing their own transactions and choosing contract recipients capable of managing NFTs.
- **External ERC-721 collections:** `TLAuctionHouse` is intentionally permissionless for arbitrary ERC-721s. Broken, hostile, or policy-restricted NFTs are handled via atomic settlement revert and the 7-day bidder / 30-day seller `cancelUnsettledAuction` escape hatch.

### Engineering Constraints
Remediations were evaluated against the **EIP-170 24,576-byte runtime bytecode ceiling** (Solidity 0.8.30, 20,000 optimizer runs) and live indexer/ABI compatibility:

| Contract | Post-Fix Runtime Size | Remaining Headroom |
| --- | ---: | ---: |
| `TLAuctionHouse` | 23,768 bytes | **808 bytes** |
| `TLStacks721` | 23,800 bytes | **776 bytes** |
| `TLStacks1155` | 20,783 bytes | **3,793 bytes** |

### Accepted Design Boundaries (Out of Scored Scope)
The following deliberate product trade-offs were verified against `README.md` and `docs/trust-model.md` and excluded from scored findings (granular edge-case checks remain available in the companion archive):
- **Dynamic settlement-time fees & royalties:** Bounded by hard-coded 5% protocol-fee and 10% aggregate royalty caps; not snapshotted at bid or drop creation.
- **External token & collection authority:** Collection-controlled transfer validators, privileged collection clawbacks (e.g., TRACE physical COAs, which are not intended for auctions), ERC-20 issuer freezes, and non-standard `transferFrom` receiver hooks.
- **Same-actor transaction ordering:** Sequencing or invalidating pending instructions from the same seller or co-admin team (including multi-nonce ERC-4337 smart accounts) is a wallet/operations responsibility; standard EOAs are strictly sequential.
- **Contract recipient compatibility & direct transfers:** Plain `_mint` / `transferFrom` avoids breaking contract wallets without `IERC721Receiver` and avoids delivery-time griefing. Accidental direct ERC-20 transfers to `TLAuctionHouse` have no admin sweep by design.
- **Pause, timing & observability semantics:** Pausing does not freeze auction wall-clock deadlines; anti-snipe 5% bid extensions have no cumulative cap beyond the 30-day initial limit; drop event schemas remain stable for existing indexers; selectable drops target small collections (`getMintedIndices` ≈ 101k gas at 10k pieces).

---

## Security Findings

### Medium Severity

#### M-01 · Secondary-sale royalties can be suppressed via Manifold V1 cache poisoning or engine failure
**Severity:** Medium · **Status:** Resolved · **Location:** `RoyaltyLookup.getRoyalty()`, `getRoyaltyView()` · **PoC:** `pocs/M-01_royalty_poisoning_and_fallback.t.sol`

- **Impact:** Up to **10% of secondary sale proceeds** (the Auction House royalty cap) can be permanently diverted from the creator to the seller on finalized sales, with no claimable royalty debt recorded.
- **Root Cause & Scenario:** Manifold V1 caches royalty specifications per collection address rather than per token ID. An untrusted caller can publicly invalidate a collection's valid cache and invoke the mutating engine lookup with a nonexistent token ID whose probe reverts, causing Manifold V1 to persist `NONE` for the entire collection. Independently, `RoyaltyLookup` converted any codeless, reverting, or mismatched-array engine response into empty arrays without falling back to the token's direct ERC-2981 quote, and `TLAuctionHouse` settled those empty results as zero royalty.
- **Recommendation:** Fall back to direct ERC-2981 resolution whenever the configured royalty engine fails, returns malformed arrays, or yields no payable recipient.
- **Remediation Review (`8bf63b5c`):** **Verified resolved.** `RoyaltyLookup` now falls back to direct ERC-2981 on engine failure, malformed arrays, or unpayable schedules across both view and settlement paths. Direct ERC-2981 lookup failures intentionally remain best-effort so a reverting NFT cannot DoS settlement.

---

#### M-02 · Stale NFT recovery claims can withdraw a successor listing's escrowed NFT
**Severity:** Medium · **Status:** Resolved · **Location:** `TLAuctionHouse._list()`, `claimableNft` · **PoC:** `pocs/M-02_stale_nft_claim_escrow.t.sol`

- **Impact:** A former seller holding an unconsumed recovery claim can withdraw a **different successor seller's escrowed NFT** from an active, bid-backed auction, leaving the listing unbacked and forcing settlement failure.
- **Root Cause & Scenario:** `cancelUnsettledAuction()` records `claimableNft[nftAddress][tokenId] = seller` without checking current custody or retiring prior claims when a token is re-escrowed. If an NFT leaves custody externally (e.g., privileged collection recovery or burn/reissue) before or after cancellation and a successor owner later lists the same token ID, the slot simultaneously holds an active listing and a live `claimableNft` entry for the prior seller, who can call `claimNft()` to take the successor's token.
- **Recommendation:** Atomically retire any stale `claimableNft` for `(nftAddress, tokenId)` when a verified new listing takes custody of the token, preserving atomic rollback if escrow transfer fails.
- **Remediation Review (`8bf63b5c`):** **Verified resolved.** `_list()` now clears any prior `claimableNft` upon verified ownership and successful escrow transfer, emitting `NftClaimRetired`. Failed transfers and batch reverts preserve prior claims. *(Out-of-model same-seller multi-nonce smart-account replay across two separate cancellations remains an accepted wallet-layer boundary.)*

---

#### M-03 · Cross-actor front-running can redirect protocol-owner fee waivers onto successor sales
**Severity:** Medium · **Status:** Resolved · **Location:** `TLStacks721.waiveSellerFee()`, `TLStacks1155.waiveSellerFee()`, `TLAuctionHouse.removeProtocolFee()` · **PoC:** `pocs/M-03_fee_waiver_frontrun.t.sol`

- **Impact:** A collection admin or seller can hijack a pending protocol-owner fee waiver intended for one drop or listing and attach it to a successor sale, bypassing up to **5% protocol fees** across that entire successor round or auction.
- **Root Cause & Scenario:** Fee waivers belong to the protocol owner, while drop closure/reconfiguration and listing delist/relist belong independently to collection admins and sellers. Because `waiveSellerFee()` and `removeProtocolFee()` identified only the NFT collection (or collection + token ID) without binding to the intended generation, an admin or seller observing a pending owner waiver could front-run it with `closeDrop()`/`configureDrop()` or `delist()`/`list()` so the waiver executed against the new round or listing instead.
- **Recommendation:** Require `expectedRound` on both `waiveSellerFee()` functions and `expectedListingId` on `removeProtocolFee()`, reverting on mismatch and removing unguarded legacy overloads.
- **Remediation Review (`8bf63b5c`):** **Verified resolved.** All three entry points now enforce generation binding (`DropRoundChanged` / `ListingChanged`), legacy overloads were removed, and intentional preconfiguration waivers for the current empty round remain supported.

---

#### M-04 · Failed payouts strand credits owed to non-calling contract receivers
**Severity:** Medium · **Status:** Resolved · **Location:** `TLAuctionHouse.claimFunds()`, `_payout()` · **PoC:** `pocs/M-04_stranded_contract_credit.t.sol`

- **Impact:** Up to **100% of a seller payout, bid refund, royalty, or protocol fee** becomes permanently inaccessible in `TLAuctionHouse` after settlement delivers the NFT if the credited recipient is a contract that cannot originate `claimFunds()`.
- **Root Cause & Scenario:** When an automatic ETH or ERC-20 payout fails (e.g., temporary gas/receiver rejection or transient ERC-20 block), `_payout()` credits `claimableFunds[to][currency]` and finalizes the sale. Because `claimFunds()` only reads `claimableFunds[msg.sender][currency]`, fixed-interface treasuries, vaults, or splitters without arbitrary call-forwarding cannot recover historical credits even after the transient failure clears.
- **Recommendation:** Add a permissionless `retryPayout(beneficiary, currencyAddress)` function that retries delivery strictly to the original credited beneficiary while keeping destination redirection exclusive to `msg.sender == beneficiary`.
- **Remediation Review (`8bf63b5c`):** **Verified resolved.** Permissionless `retryPayout()` was added across native and ERC-20 paths, preserving sanctions checks, pause availability, and atomic credit preservation on failed retries.

---

### Low Severity

#### L-01 · Final-window `topUpBid()` can suppress higher competing bids without extending the auction
**Severity:** Low · **Status:** Resolved · **Location:** `TLAuctionHouse.topUpBid()` · **PoC:** `pocs/L-01_topup_bid_suppression.t.sol`

- **Issue:** In the final 5 minutes (`EXTENSION_TIME`), an incumbent highest bidder could submit a tiny non-extending top-up (even 1 wei) ahead of a pending higher competing bid, bumping the 5% minimum-increment floor so the challenger's bid reverted while the auction expired without extending.
- **Fix Verified (`8bf63b5c`):** `topUpBid()` now reverts with `TopUpWindowClosed` when ≤5 minutes remain; regular bids meeting the 5% minimum increment remain available and trigger the anti-snipe extension.

#### L-02 · ERC-1155 drops can be pre-configured for uncreated future token IDs
**Severity:** Low · **Status:** Resolved · **Location:** `TLStacks1155.configureDrop()` · **PoC:** `pocs/L-02_future_erc1155_drop.t.sol`

- **Issue:** Because `ERC1155TL` assigns token IDs sequentially and `configureDrop()` did not check token existence, a collection admin could pre-configure a drop for the next uncreated ID. After an ownership/admin handover, if the successor created that ID and reapproved Stacks, the stale predecessor drop activated against the new token.
- **Fix Verified (`8bf63b5c`):** `configureDrop()` now enforces `getTokenDetails(tokenId).created`, reverting with `TokenDoesntExist` for uncreated IDs while still supporting created tokens with zero minted supply.

#### L-03 · Unbounded schedule and velocity-decay arithmetic can panic or brick phase evaluation
**Severity:** Low · **Status:** Resolved · **Location:** `TLStacks721`, `TLStacks1155` (`configureDrop`, `updateDropDuration`, `updateDropDecayRate`, `_updateDropState`) · **PoC:** `pocs/L-03_velocity_duration_overflow.t.sol`

- **Issue:** Static schedules or positive velocity extensions whose sum `startTime + presaleDuration + publicDuration` exceeded `uint256.max` caused `_getDropPhase()` to panic on every subsequent read, purchase, and in-place repair until `closeDrop()`. Separately, storing `type(int256).min` as `decayRate` panicked on signed negation, and extreme negative rates overflowed `abs(decayRate) * quantity` before reaching zero saturation.
- **Fix Verified (`8bf63b5c`):** Complete schedule endpoints are validated against `uint64.max` (`InvalidDropDuration`), `type(int256).min` is rejected (`InvalidDecayRate`), negative reductions saturate safely before multiplication, and positive marathon extensions cap cleanly at `uint64.max`.

#### L-04 · Multiply-before-divide fee and royalty arithmetic overflows on extreme-unit ERC-20s
**Severity:** Low · **Status:** Resolved · **Location:** `TLAuctionHouse._completeSale()`, `_capRoyalties()`; `TLStacks721` & `TLStacks1155._settleUp()` · **PoC:** `pocs/L-04_muldiv_overflow.t.sol`

- **Issue:** Computing `amount * bps / 10_000` with checked multiplication overflows when `amount > uint256.max / bps` (reachable on unusual high-decimal ERC-20s), blocking settlement even though the final fee or royalty fits in `uint256`.
- **Fix Verified (`8bf63b5c`):** Replaced with OpenZeppelin `Math.mulDiv` across all three sales contracts, preserving floor rounding (validated with 1,024-run high-value fuzz regressions).

#### L-05 · Expired unbid listings can be renewed in removed ERC-20 currencies
**Severity:** Low · **Status:** Resolved · **Location:** `TLAuctionHouse.updateListing()` · **PoC:** `pocs/L-05_removed_currency_renewal.t.sol`

- **Issue:** `updateListing()` enforced currency equality with the prior listing but omitted `_isCurrencyAllowed()`, allowing sellers to reopen expired unbid auctions in ERC-20s removed from the allowlist.
- **Fix Verified (`8bf63b5c`):** `updateListing()` now rechecks `_isCurrencyAllowed()` (`CurrencyNotAllowed`), while preserving execution and claims on unchanged grandfathered listings.

#### L-06 · Reentrant callbacks during listing or bidding can emit stale listing events
**Severity:** Low · **Status:** Resolved · **Location:** `TLAuctionHouse` (`updatePayoutReceiver`, `_list`, `bid`, `topUpBid`) · **PoC:** `pocs/L-06_callback_stale_events.t.sol`

- **Issue:** `updatePayoutReceiver()` lacked `nonReentrant`, allowing a contract seller notified during an NFT transfer, native outbid refund, or ERC-20 top-up callback to update its receiver after storage was written, causing the outer function to emit a cached `Listing` event with the stale receiver.
- **Fix Verified (`8bf63b5c`):** Added `nonReentrant` to `updatePayoutReceiver()` and aligned full-listing events with authoritative storage. *(A theoretical owner-only `removeProtocolFee` callback inside a custom NFT transfer hook remains accepted.)*

---

## Hardening & Documentation Improvements

| ID | Topic | Summary | Verification (`8bf63b5c`) |
| --- | --- | --- | --- |
| **H-01** | **Disable ownership renunciation** | Renouncing ownership while paused or with a configured sanctions oracle could permanently freeze sales or oracle repair. | **Resolved:** `renounceOwnership()` disabled across all three sales contracts (`OwnershipRenunciationDisabled`); `Ownable2Step` preserved. |
| **H-02** | **Reject self-address destinations** | Naming `address(this)` as NFT recipient, payout receiver, or claim destination trapped assets inside protocol custody without recovery records. | **Resolved:** `address(this)` rejected at recipient, payout, and claim validation boundaries in all three sales contracts. |
| **H-03** | **Presale Merkle leaf documentation** | Public docs omitted the required `keccak256(abi.encode(recipient))` pre-hash step, causing independently built presale proofs to fail. | **Resolved:** Exact encoding, hashing, and sorted-pair conventions documented in `docs/presale-merkle.md` with fixed test vectors. |
| **H-04** | **Interface & NatSpec accuracy** | README overstated generic ERC-721/1155 compatibility, and `updateDropDecayRate()` NatSpec described `decayRate` as a Merkle root. | **Resolved:** Required Transient Labs interfaces documented in `README.md`; `decayRate` NatSpec corrected across both minters. |

---

## Operational & Integration Advisories (Non-Contract)

| ID | Area | Advisory |
| --- | --- | --- |
| **A-01** | **Compliance / Ops** | **Chainalysis Ethereum sanctions oracle deprecated (March 18, 2026):** Chainalysis's documentation marks its Ethereum oracle unmaintained since March 18, 2026, and `SanctionsCompliance` consumes a boolean with no freshness signal. Verify what oracle address production deployments point to, and rotate or disable via `setSanctionsOracle()` if relying on live OFAC screening. |
| **A-02** | **Frontend / Tooling** | **Block selectable drops on `ERC7160TLEditions`:** Editions ignores the per-token URI supplied by `externalMint()` and lets holders repin shared collection URIs. Enforce this compatibility check in drop-creation tooling. |
| **A-03** | **Relayers / AA** | **Multi-nonce / multi-admin sequencing:** Standard EOAs and sequential multisigs (e.g., Safe) are unaffected by unversioned admin/seller setters. If Transient Labs later introduces multi-nonce ERC-4337 relayers or parallel admin queues, enforce off-chain sequencing or cancellation before round/listing transitions. |

---

## Methodology & Companion Agent Archive

This engagement followed a two-stage process:
1. **Discovery (HΞXWARDΞN agentic sweep + manual review):** Automated agents explored the scoped contracts, dependencies, and invariants, producing **119 executable Foundry proofs of concept** across **62 granular automated checks**.
2. **Curation (human triage against agreed threat model):** Every raw check was verified against the agreed threat model, product objectives, and EIP-170 constraints, deduplicated by root cause, and synthesized into this human-readable report.

To preserve full auditability without inflating this report, all raw machine output is packaged in the companion archive (`hexwarden-tl-stacks-v2.8.0-archive.zip`):
- `manifest.json` — complete index mapping all 62 raw checks to curated report IDs or documented design boundaries.
- `agent-checks/` — full structured JSON and Markdown writeups (including exhaustive validation checklists) for programmatic parsing.
- `pocs/` — all 119 executable Foundry proofs of concept and remediation regression tests.

---

## Disclaimer

This report reflects a time-bounded security assessment of the specified commits (`3a52148d` and `8bf63b5c`) within the stated scope and threat model. A security audit reduces risk but cannot guarantee the absence of all vulnerabilities. Operational configuration, third-party dependencies, off-chain integrations, and subsequent code changes remain the responsibility of the protocol team.
