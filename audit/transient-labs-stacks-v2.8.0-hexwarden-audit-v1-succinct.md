# HΞXWARDΞN Security Audit Report (v1)

## Transient Labs Stacks v2.8.0

| Field | Details |
| --- | --- |
| **Auditor** | Justin Kalland · HΞXWARDΞN |
| **Version** | v1 (Initial Assessment — Pre-Remediation) |
| **Publication Date** | October 20, 2026 |
| **Assessment Window** | October 3 – October 19, 2026 |
| **Audited Commit** | `3a52148d850b354b6307c819cb01e8e2805e937a` |
| **Scope** | 16 Solidity source files (1,731 nSLOC) |
| **Companion Archive** | `hexwarden-tl-stacks-v2.8.0-v1-archive.zip` (119 executable PoCs + machine-readable agent output) |

---

## Executive Summary

HΞXWARDΞN conducted a security assessment of **Transient Labs Stacks v2.8.0** (`tl-stacks`), combining manual security review, pre-audit threat-model alignment, and an automated agentic investigation backed by executable proofs of concept.

**No Critical or High severity vulnerabilities were identified.** Genuine security risk concentrates in four areas:
1. **Royalty resolution integrity** — permissionless negative-cache poisoning in Manifold V1 and silent zero-royalty suppression on royalty-engine failures.
2. **Cross-lifecycle escrow isolation** — stale NFT recovery claims surviving into a successor seller's escrowed listing.
3. **Cross-actor fee-waiver races** — protocol-owner fee waivers attaching to successor mint rounds or relisted auctions.
4. **Settlement & closing-window edge cases** — stranded credits for non-calling contract receivers, final-window `topUpBid()` bid suppression, future ERC-1155 ID pre-configuration, and extreme arithmetic bounds.

Remediation should prioritize the **4 Medium** findings first, followed by the **6 Low** findings and **4 lightweight hardening/documentation items**, keeping changes compact given tight EIP-170 bytecode headroom on `TLAuctionHouse` and `TLStacks721`. Three non-contract operational/integration advisories are also highlighted for production ops and frontend tooling.

### Results Overview

| Severity / Category | Open |
| --- | :---: |
| **Critical** | 0 |
| **High** | 0 |
| **Medium** | 4 |
| **Low** | 6 |
| **Hardening & Docs** | 4 |
| **Ops & Integration Advisories** | 3 |

### Findings Index

| ID | Title | Severity | Status | Component |
| --- | --- | :---: | :---: | --- |
| [M-01](#m-01--secondary-sale-royalties-can-be-suppressed-via-manifold-v1-cache-poisoning-or-engine-failure) | Secondary-sale royalties can be suppressed via Manifold V1 cache poisoning or engine failure | Medium | Open | `RoyaltyLookup` |
| [M-02](#m-02--stale-nft-recovery-claims-can-withdraw-a-successor-listings-escrowed-nft) | Stale NFT recovery claims can withdraw a successor listing's escrowed NFT | Medium | Open | `TLAuctionHouse` |
| [M-03](#m-03--cross-actor-front-running-can-redirect-protocol-owner-fee-waivers-onto-successor-sales) | Cross-actor front-running can redirect protocol-owner fee waivers onto successor sales | Medium | Open | `TLStacks721`, `TLStacks1155`, `TLAuctionHouse` |
| [M-04](#m-04--failed-payouts-strand-credits-owed-to-non-calling-contract-receivers) | Failed payouts strand credits owed to non-calling contract receivers | Medium | Open | `TLAuctionHouse` |
| [L-01](#l-01--final-window-topupbid-can-suppress-higher-competing-bids-without-extending-the-auction) | Final-window `topUpBid()` can suppress higher competing bids without extending the auction | Low | Open | `TLAuctionHouse` |
| [L-02](#l-02--erc-1155-drops-can-be-pre-configured-for-uncreated-future-token-ids) | ERC-1155 drops can be pre-configured for uncreated future token IDs | Low | Open | `TLStacks1155` |
| [L-03](#l-03--unbounded-schedule-and-velocity-decay-arithmetic-can-panic-or-brick-phase-evaluation) | Unbounded schedule and velocity-decay arithmetic can panic or brick phase evaluation | Low | Open | `TLStacks721`, `TLStacks1155` |
| [L-04](#l-04--multiply-before-divide-fee-and-royalty-arithmetic-overflows-on-extreme-unit-erc-20s) | Multiply-before-divide fee and royalty arithmetic overflows on extreme-unit ERC-20s | Low | Open | `TLAuctionHouse`, `TLStacks721`, `TLStacks1155` |
| [L-05](#l-05--expired-unbid-listings-can-be-renewed-in-removed-erc-20-currencies) | Expired unbid listings can be renewed in removed ERC-20 currencies | Low | Open | `TLAuctionHouse` |
| [L-06](#l-06--reentrant-callbacks-during-listing-or-bidding-can-emit-stale-listing-events) | Reentrant callbacks during listing or bidding can emit stale listing events | Low | Open | `TLAuctionHouse` |

---

## Scope, Threat Model & Engineering Constraints

### Scope (16 files · 1,731 nSLOC)
- **Core sales contracts:** `src/TLAuctionHouse.sol`, `src/TLStacks721.sol`, `src/TLStacks1155.sol`
- **Helpers:** `src/helpers/CreatorLookup.sol`, `ICreatorLookup.sol`, `RoyaltyLookup.sol`, `IRoyaltyLookup.sol`, `IRoyaltyEngineV1.sol`
- **Libraries & utilities:** `src/lib/CurrencyAllowlist.sol`, `SanctionsCompliance.sol`, `IChainalysisSanctionsOracle.sol`, `TransferHelper.sol`, `src/utils/CommonUtils.sol`, `TLAuctionHouseUtils.sol`, `TLStacks721Utils.sol`, `TLStacks1155Utils.sol`

### Agreed Threat Model & Trust Boundaries
Confirmed with the Transient Labs team prior to scoring:
- **Protocol owner (multisig):** Trusted to configure global fees (hard-capped at 5%), vet and allowlist standard ERC-20s (no fee-on-transfer or rebasing tokens), maintain trusted `CreatorLookup` / `RoyaltyLookup` adapters, and manage the optional sanctions oracle.
- **Collection owners & `ADMIN_ROLE`:** Trusted to manage their own collections' drops, transfer policies, and internal admin coordination.
- **Sellers & buyers:** Mutually untrusted. Protocol enforces cross-party protections (e.g., buyer `expectedListingId`, `expectedRound`, `maxCostPerToken`), while callers remain responsible for sequencing their own transactions and choosing contract recipients capable of managing NFTs.
- **External ERC-721 collections:** `TLAuctionHouse` is intentionally permissionless for arbitrary ERC-721s. Broken, hostile, or policy-restricted NFTs are handled via atomic settlement revert and the delayed `cancelUnsettledAuction` escape hatch.

### Engineering Constraints
- **EIP-170 bytecode ceiling (24,576 bytes):** `TLAuctionHouse` and `TLStacks721` sit close to the deployment size limit. All recommendations below are designed to fit within tight bytecode headroom without requiring contract splitting or heavy storage snapshots.
- **Integration & ABI stability:** Prefer minimal signature changes limited to genuine cross-actor races; preserve existing drop event schemas where indexers already depend on them.

### Accepted Design Boundaries (Out of Scored Scope)
The following deliberate product trade-offs are excluded from scored findings (granular edge-case checks remain available in the companion archive; consider documenting any implicit boundaries clearly in `README.md`):
- **Dynamic settlement-time fees & royalties:** Bounded by hard-coded 5% protocol-fee and 10% aggregate royalty caps rather than snapshotted at listing or bid time.
- **External token & collection authority:** Collection-controlled transfer validators, privileged collection clawbacks (e.g., TRACE physical COAs, which are not intended for auctions), ERC-20 issuer freezes, and non-standard `transferFrom` receiver hooks.
- **Same-actor transaction ordering:** Sequencing or invalidating pending instructions from the same seller or co-admin team (including multi-nonce ERC-4337 smart accounts) is a wallet/operations responsibility; standard EOAs are strictly sequential.
- **Contract recipient compatibility & direct transfers:** Plain `_mint` / `transferFrom` avoids breaking contract wallets without `IERC721Receiver` and avoids delivery-time griefing. Accidental direct ERC-20 transfers to `TLAuctionHouse` have no admin sweep by design.
- **Pause, timing & observability semantics:** Pausing does not freeze auction wall-clock deadlines; anti-snipe 5% bid extensions have no cumulative cap beyond the 30-day initial limit; selectable drops target small collections (`isIndexMinted` remains O(1)).

---

## Security Findings

### Medium Severity

#### M-01 · Secondary-sale royalties can be suppressed via Manifold V1 cache poisoning or engine failure
**Severity:** Medium · **Status:** Open · **Location:** `RoyaltyLookup.getRoyalty()`, `getRoyaltyView()` · **PoC:** `pocs/M-01_royalty_poisoning_and_fallback.t.sol`

- **Impact:** Up to **10% of secondary sale proceeds** (the Auction House royalty cap) can be permanently diverted from the creator to the seller on finalized sales, with no claimable royalty debt recorded.
- **Root Cause & Scenario:** Manifold V1 caches royalty specifications per collection address rather than per token ID. An untrusted caller can publicly invalidate a collection's valid cache and invoke the mutating engine lookup with a nonexistent token ID whose probe reverts, causing Manifold V1 to persist `NONE` for the entire collection. Independently, `RoyaltyLookup` converts any codeless, reverting, or mismatched-array engine response into empty arrays without falling back to the token's direct ERC-2981 quote, and `TLAuctionHouse` settles those empty results as zero royalty.
- **Recommendation:** In `RoyaltyLookup` (both `getRoyalty()` and `getRoyaltyView()`), fall back to direct ERC-2981 resolution whenever the configured royalty engine has no code, reverts, returns mismatched arrays, or yields no payable recipient. Direct ERC-2981 failures may remain best-effort so a broken NFT cannot DoS auction settlement.

---

#### M-02 · Stale NFT recovery claims can withdraw a successor listing's escrowed NFT
**Severity:** Medium · **Status:** Open · **Location:** `TLAuctionHouse._list()`, `claimableNft` · **PoC:** `pocs/M-02_stale_nft_claim_escrow.t.sol`

- **Impact:** A former seller holding an unconsumed recovery claim can withdraw a **different successor seller's escrowed NFT** from an active, bid-backed auction, leaving the listing unbacked and forcing settlement failure.
- **Root Cause & Scenario:** `cancelUnsettledAuction()` records `claimableNft[nftAddress][tokenId] = seller` without verifying custody or retiring prior claims when a token is re-escrowed. If an NFT leaves custody externally (e.g., privileged collection recovery or burn/reissue) before or after cancellation and a successor owner later lists the same token ID, the slot simultaneously holds an active listing and a live `claimableNft` entry for the prior seller, who can call `claimNft()` to take the successor's token.
- **Recommendation:** In `_list()`, after verifying current ownership and completing the escrow transfer, atomically clear any prior `claimableNft[nftAddress][tokenId]` entry and emit an event (e.g., `NftClaimRetired`). Performing this inside the listing transaction guarantees rollback on failed transfer or batch revert and costs minimal bytecode.

---

#### M-03 · Cross-actor front-running can redirect protocol-owner fee waivers onto successor sales
**Severity:** Medium · **Status:** Open · **Location:** `TLStacks721.waiveSellerFee()`, `TLStacks1155.waiveSellerFee()`, `TLAuctionHouse.removeProtocolFee()` · **PoC:** `pocs/M-03_fee_waiver_frontrun.t.sol`

- **Impact:** A collection admin or seller can hijack a pending protocol-owner fee waiver intended for one drop or listing and attach it to a successor sale, bypassing up to **5% protocol fees** across that entire successor round or auction.
- **Root Cause & Scenario:** Fee waivers belong to the protocol owner, while drop closure/reconfiguration and listing delist/relist belong independently to collection admins and sellers. Because `waiveSellerFee()` and `removeProtocolFee()` identify only the NFT collection (or collection + token ID) without binding to the intended generation, an admin or seller observing a pending owner waiver can front-run it with `closeDrop()`/`configureDrop()` or `delist()`/`list()` so the waiver applies to the new round or listing instead.
- **Recommendation:** Require `expectedRound` on both `waiveSellerFee()` functions (reverting on mismatch with `DropRoundChanged`) and `expectedListingId` on `removeProtocolFee()` (reverting with `ListingChanged`). Remove unguarded legacy overloads so stale calls cannot bypass the check; preserve deliberate preconfiguration waivers for the current empty round.

---

#### M-04 · Failed payouts strand credits owed to non-calling contract receivers
**Severity:** Medium · **Status:** Open · **Location:** `TLAuctionHouse.claimFunds()`, `_payout()` · **PoC:** `pocs/M-04_stranded_contract_credit.t.sol`

- **Impact:** Up to **100% of a seller payout, bid refund, royalty, or protocol fee** becomes permanently inaccessible in `TLAuctionHouse` after settlement delivers the NFT if the credited recipient is a contract that cannot originate `claimFunds()`.
- **Root Cause & Scenario:** When an automatic ETH or ERC-20 payout fails (e.g., temporary gas/receiver rejection or transient ERC-20 block), `_payout()` credits `claimableFunds[to][currency]` and finalizes the sale. Because `claimFunds()` only reads `claimableFunds[msg.sender][currency]`, fixed-interface treasuries, vaults, or splitters without arbitrary call-forwarding cannot recover historical credits even after the transient failure clears.
- **Recommendation:** Add a permissionless `retryPayout(address beneficiary, address currencyAddress)` function that retries delivery strictly to `beneficiary` (keeping destination redirection exclusive to `msg.sender == beneficiary`), while preserving sanctions screening, pause availability, and atomic credit rollback on failure.

---

### Low Severity

#### L-01 · Final-window `topUpBid()` can suppress higher competing bids without extending the auction
**Severity:** Low · **Status:** Open · **Location:** `TLAuctionHouse.topUpBid()` · **PoC:** `pocs/L-01_topup_bid_suppression.t.sol`

- **Issue:** In the final 5 minutes (`EXTENSION_TIME`), an incumbent highest bidder can front-run a pending higher competing bid with a tiny non-extending top-up (even 1 wei), raising the 5% next-bid floor so the challenger's bid reverts while the auction expires without extending.
- **Recommendation:** Reject `topUpBid()` when `auctionEndTime - block.timestamp <= EXTENSION_TIME` (e.g., `TopUpWindowClosed`). Incumbents can still submit a regular bid with a ≥5% increment, which restores the 5-minute response window.

#### L-02 · ERC-1155 drops can be pre-configured for uncreated future token IDs
**Severity:** Low · **Status:** Open · **Location:** `TLStacks1155.configureDrop()` · **PoC:** `pocs/L-02_future_erc1155_drop.t.sol`

- **Issue:** Because `ERC1155TL` assigns token IDs sequentially and `configureDrop()` does not verify token existence, a collection admin can pre-configure a drop for the next uncreated ID. After an ownership/admin handover, if the successor creates that ID and reapproves Stacks, the stale predecessor drop activates against the new token.
- **Recommendation:** Require `IERC1155TL(nftAddress).getTokenDetails(tokenId).created` in `configureDrop()` (reverting with `TokenDoesntExist`), while continuing to allow created tokens with zero minted supply.

#### L-03 · Unbounded schedule and velocity-decay arithmetic can panic or brick phase evaluation
**Severity:** Low · **Status:** Open · **Location:** `TLStacks721`, `TLStacks1155` (`configureDrop`, `updateDropDuration`, `updateDropDecayRate`, `_updateDropState`) · **PoC:** `pocs/L-03_velocity_duration_overflow.t.sol`

- **Issue:** Near-`uint256.max` static schedules or positive velocity extensions can cause `startTime + presaleDuration + publicDuration` to overflow in `_getDropPhase()`, panicking all phase reads, purchases, and in-place repairs until `closeDrop()`. Separately, `type(int256).min` panics on negation (`-1 * decayRate`), and extreme negative rates overflow `abs(decayRate) * quantity` before reaching zero saturation.
- **Recommendation:** Validate full schedule endpoints (`startTime + presaleDuration + publicDuration`) against a safe ceiling such as `uint64.max` in configuration and duration updates, reject `type(int256).min` decay rates, compare negative adjustments using division before multiplying (saturating to zero), and cap positive marathon extensions at the endpoint ceiling.

#### L-04 · Multiply-before-divide fee and royalty arithmetic overflows on extreme-unit ERC-20s
**Severity:** Low · **Status:** Open · **Location:** `TLAuctionHouse._completeSale()`, `_capRoyalties()`; `TLStacks721` & `TLStacks1155._settleUp()` · **PoC:** `pocs/L-04_muldiv_overflow.t.sol`

- **Issue:** Computing `value * bps / 10_000` with checked multiplication overflows `uint256` when `value > type(uint256).max / bps` (reachable on unusual high-decimal ERC-20s), blocking settlement even when the final fee or royalty fits in `uint256`.
- **Recommendation:** Replace multiply-before-divide expressions with OpenZeppelin `Math.mulDiv`, preserving existing floor rounding.

#### L-05 · Expired unbid listings can be renewed in removed ERC-20 currencies
**Severity:** Low · **Status:** Open · **Location:** `TLAuctionHouse.updateListing()` · **PoC:** `pocs/L-05_removed_currency_renewal.t.sol`

- **Issue:** `updateListing()` checks that the currency matches the prior listing but does not recheck `_isCurrencyAllowed()`, allowing sellers to reopen expired unbid listings in currencies removed from the allowlist.
- **Recommendation:** Revalidate `_isCurrencyAllowed()` in `updateListing()` so renewed listings obey current currency policy while unchanged grandfathered listings and claims remain unaffected.

#### L-06 · Reentrant callbacks during listing or bidding can emit stale listing events
**Severity:** Low · **Status:** Open · **Location:** `TLAuctionHouse` (`updatePayoutReceiver`, `_list`, `bid`, `topUpBid`) · **PoC:** `pocs/L-06_callback_stale_events.t.sol`

- **Issue:** `updatePayoutReceiver()` lacks `nonReentrant`, allowing a contract seller notified during an NFT transfer, native outbid refund, or ERC-20 top-up callback to update its receiver after storage is written, causing the outer function to emit a cached `Listing` event with the old receiver.
- **Recommendation:** Add `nonReentrant` to `updatePayoutReceiver()` (matching all other listing-state mutators) and emit full-listing events from authoritative storage.

---

## Hardening & Documentation Recommendations

| ID | Topic | Issue & Recommended Fix |
| --- | --- | --- |
| **H-01** | **Disable ownership renunciation** | Inherited `renounceOwnership()` can be called while paused or with a nonzero sanctions oracle configured, permanently freezing sales or oracle repair. Override `renounceOwnership()` to revert across all three sales contracts while retaining `Ownable2Step`. |
| **H-02** | **Reject self-address destinations** | `_isValidRecipient()` and `_checkPayoutReceiver()` accept `address(this)`, allowing mistaken self-destinations to trap NFTs, ERC-20s, or credits inside protocol custody. Reject `address(this)` at shared recipient/payout/claim validation boundaries. |
| **H-03** | **Presale Merkle leaf documentation** | Public docs describe `(address, uint256)` leaves, omitting the required `keccak256(abi.encode(recipient))` pre-hash enforced on-chain—breaking independent proof generators. Document the exact leaf/proof schema and publish fixed test vectors. |
| **H-04** | **Interface & NatSpec accuracy** | `README.md` implies arbitrary `externalMint` NFT support despite requiring Transient Labs `owner()`/`hasRole()` interfaces, and `updateDropDecayRate()` NatSpec describes `decayRate` as a Merkle root. Align docs and NatSpec with actual behavior. |

---

## Operational & Integration Advisories (Non-Contract)

| ID | Area | Advisory |
| --- | --- | --- |
| **A-01** | **Compliance / Ops** | **Chainalysis Ethereum sanctions oracle deprecated (March 18, 2026):** Chainalysis's documentation marks its Ethereum oracle unmaintained since March 18, 2026, and `SanctionsCompliance` consumes a boolean with no freshness signal. Verify what oracle address production deployments use, and rotate or disable via `setSanctionsOracle()` if relying on live OFAC screening. |
| **A-02** | **Frontend / Tooling** | **Block selectable drops on `ERC7160TLEditions`:** Editions ignores the per-token URI supplied by `externalMint()` and lets holders repin shared collection URIs. Enforce this compatibility check in drop-creation UI/tooling. |
| **A-03** | **Relayers / AA** | **Multi-nonce / multi-admin sequencing:** Standard EOAs and sequential multisigs (e.g., Safe) are unaffected by unversioned admin/seller setters. If Transient Labs later introduces multi-nonce ERC-4337 relayers or parallel admin queues, enforce off-chain sequencing or cancellation before round/listing transitions. |

---

## Methodology & Companion Agent Archive

This engagement followed a two-stage process:
1. **Discovery (HΞXWARDΞN agentic sweep + manual review):** Automated agents explored the scoped contracts, dependencies, and invariants, producing **119 executable Foundry proofs of concept** across **62 granular automated checks**.
2. **Curation (human triage against agreed threat model):** Every raw check was verified against the agreed threat model, product objectives, and EIP-170 constraints, deduplicated by root cause, and synthesized into this human-readable report.

To preserve full auditability without inflating this report, all raw machine output is packaged in the companion archive (`hexwarden-tl-stacks-v2.8.0-v1-archive.zip`):
- `manifest.json` — complete index mapping all 62 raw checks to curated report IDs or documented design boundaries.
- `agent-checks/` — full structured JSON and Markdown writeups (including exhaustive validation checklists) for programmatic parsing.
- `pocs/` — all 119 executable Foundry proofs of concept.

---

## Disclaimer

This report reflects a time-bounded security assessment of commit `3a52148d850b354b6307c819cb01e8e2805e937a` within the stated scope and threat model. A security audit reduces risk but cannot guarantee the absence of all vulnerabilities. Operational configuration, third-party dependencies, off-chain integrations, and subsequent code changes remain the responsibility of the protocol team.
