# Architecture decisions

Accepted by user after discovery; production choices listed as provisional are not accepted implementations.

| ADR | Status | Decision, rationale and trade-off |
|---|---|---|
| 001 | Accepted | SwiftUI with AppKit bridges; native UX over a cross-platform web shell. Apple-platform coupling is intentional. |
| 002 | Accepted | One Xcode app and local Swift package with Core/Services. Avoid many micro-modules; split later only for demonstrated need. |
| 003 | Accepted | macOS 26 deployment target subject to compile/runtime validation. Avoid unnecessary 27-only APIs. |
| 004 | Accepted | SystemLanguageModel on-device only behind provider protocol. Unavailability yields manual fallback; no cloud API or Ollama installation. |
| 005 | Accepted | Versioned JSON/files authoritative, UUID identities, SHA-256 integrity, local rebuildable FTS5. More file coordination work than database-only authority, but portable recovery. |
| 006 | Accepted for prototype | UUID document directories and readable filenames. Production layout remains open; compare notebook folders and complete readable export. |
| 007 | Accepted | Separate suggested/approved metadata, durable private staging and persistent Inbox. More lifecycle state than ephemeral imports; necessary for recovery. |
| 008 | Accepted | Exact checksum duplicate detection initially. Filename equality is not identity; semantic rescans/revisions deferred, never silently discarded. |
| 009 | Accepted | Evidence where practical: page/excerpt/explicit-or-inferred/missing-or-ambiguous; no fabricated evidence or confidence scores. Excerpt matching does not prove a claim. |
| 010 | Provisional | Separate shared/private library roots. Requires two-account iCloud experiments; notebook ACLs cannot supersede filesystem permissions. |
| 011 | Provisional | HTML plus assets for rich notes. Compare ENEX fidelity, editor behavior and sanitization before selection. |
| 012 | Accepted | Synthetic committed development fixtures (user-supplied redacted samples remain uncommitted) and distinct demo/test libraries. App local AI privacy does not make Codex an on-device development service. |
| 013 | Accepted | Swift Testing for package unit/integration tests, XCTest UI tests. AI evaluations assert grounded fields rather than exact prose. |
| 014 | Accepted by user follow-up | AI independently chooses an appropriate descriptive filename from actual contents. No mandatory templates; examples are illustrative. Names remain editable; preserve source filename, correct extension, compatibility and collision safety. Never invent missing details. Migration titles remain unchanged by default. Optional user preferences may be evaluated later. |
| 015 | Accepted diagnostic milestone; extended by 016–020 | Extend the diagnostic with read-only PDF selection, page-aware PDFKit text extraction and on-device analysis. Add only user-selected read-only sandbox entitlement. Keep supplied PDF/output local; defer OCR and all durable filing. |

| 016 | Accepted milestone implementation | Schema v1 JSON with immutable import identity/provenance, separate suggested/review-draft/approved fields, optional partial dates/decimal amounts and UUID revision ancestry. Reject unsupported versions without rewriting. Original bytes are authoritative; extracted text is a checksummed derivative. |
| 017 | Accepted milestone implementation | Sandbox-local Application Support test root, UUID staging/document directories and a marked manifest. Advisory single-writer lock plus actor serialization. No live database or cloud changes. Production layout remains provisional. |
| 018 | Accepted milestone implementation | Write approval transaction outside documents/, verify hashes, then publish by same-volume directory rename. Only verified approved records appear saved. Startup reconciles complete approved transactions and interrupted processing; incomplete/conflicting files are retained with warnings. Staged originals remain after approval pending future cleanup policy. |
| 019 | Accepted milestone implementation | Exact SHA-256 matches require an explicit cancel/retain-copy choice. Same filenames can coexist in separate UUID directories; existing destinations are never replaced. Semantic duplicate/revision recognition deferred. |
| 020 | Accepted milestone implementation | Evidence has exact, whitespace-normalized, unverified or missing state plus matched pages. Normalize whitespace only; never silently convert paraphrases into quotations. Recompute matches from checksummed page text on recovery. Evidence failures warn and permit human approval; no automatic factual verification. |

## OCR milestone decisions

| ADR | Status | Decision and trade-off |
|---|---|---|
| 021 | Accepted OCR milestone implementation | Page-level native-layer assessment with Automatic/Existing Text Only/Force OCR. A nonempty layer is not presumed usable; fluently misleading text cannot be detected semantically by character heuristics. Force OCR is the explicit alternative. |
| 022 | Accepted OCR milestone implementation | Vision VNRecognizeTextRequest revision 3, accurate mode, selected supported languages, real recognition-confidence values only. Text-box geometry plus overlapping strips refine orientation/order and short-line coverage. No OCR/customWords bias toward fixture terms. |
| 023 | Accepted OCR milestone implementation | Derived artifact schema v2 and immutable checkpoint files; metadata remains additive schema v1. Cache ties identity/source/configuration/engine versions; legacy data read without eager rewrite. Keep originals and approved filing fields immutable during extraction. |
| 024 | Accepted OCR milestone implementation | Explicit partial-input consent and page markers; long input is blocked with a bounded page grouping plan. No silent truncation or automatic multi-pass fact synthesis. Reanalysis and extraction preserve manual drafts. |
| 025 | Accepted OCR milestone implementation | Cooperative cancellation of worker and current Vision request; page checkpoints survive interruption. Recovery retains completed/failed/pending page information and reruns extraction, rather than claiming exact resume from an unfinished request. Saved-PDF re-extraction updates derivatives, not approved fields or bytes. |

## Long-document processing decisions (baseline 5394897)

| ADR | Status | Decision and trade-off |
|---|---|---|
| 026 | Implemented for review | Default Quick selects five identification candidates: first, last, second and keyword-ranked extracted pages, expanding by five if identification is insufficient. A model identification flag or complete filename/title/type proposal suffices for routine identification; neither implies factual completeness. Optional Deep submits every usable extracted page. No Q&A, embeddings or retrieval service. Supersedes ADR 024's single-request limit for the Apple page provider. |
| 027 | Implemented for review | Query installed `SystemLanguageModel.contextSize`; on macOS 26.4+ count instruction, schema and prompt tokens, reserve 1,400 output tokens plus 384 margin. Older systems use conservative UTF-8 byte estimates and larger schema reserve. Fresh sessions contain no growing transcript. Split oversized pages at nearby whitespace while preserving every character offset and original page number. |
| 028 | Implemented for review | Consolidate deterministically instead of asking another model to resolve conflicts. Deduplicate case/whitespace equivalents; conflicting document-level values stay unset. Apply explicit factual metadata only with source-matched excerpts; retain inference and unsupported claims for review. Editorial filename/title use the earliest identified proposal, with safe basename normalization only. |
| 029 | Implemented for review | Immutable analysis snapshots and atomic metadata pointers before/after requests. Resume completed chunks only for identical source/extraction/mode/provider/policy/budget. Failed/interrupted requests can be retried; preserve drafts. Publish both current extraction and older referenced AI basis when approving a re-extracted document. |
| 030 | Implemented for review | Cleanup preview only, with persisted audit (path/hash/bytes/reason). Preserve originals, metadata, drafts, current and analysis-referenced extraction, all analysis snapshots, active/cancelled/unknown/transaction directories and two extra recent checkpoints. No delete API or automatic cleanup. |
| 031 | Measured decision | First Vision recognition dominates CLI startup; optional tiny-image preparation pays the same cost earlier. Keep preparation off app launch and retain explicit first-use progress. Framework-internal model/service initialization cannot be separately attributed from these public measurements. |


## V0.1 naming acceptance decisions (baseline 6d88df2)

| ADR | Status | Decision and trade-off |
|---|---|---|
| 032 | Implemented for review | Strong semantic naming priorities, bounded source cues and a prominent filename guide ahead of generic title/type fields. Optional refinement copies factual naming components before proposing three complete alternatives. Natural spaces; no template or required date when absent/irrelevant. Bounded untrusted source cues emphasize product/subject and applicable date role. Concrete example facts are kept out of runtime prompts to reduce copying. |
| 033 | Implemented for review | Compare completed-chunk filename quality instead of always taking the first identified chunk (supersedes ADR 028's naming tie rule). Quick ranks explicit identification signals and may expand once for naming. Substantive lint failures can trigger one counted, bounded filename refinement, never a second request for every document. |
| 034 | Implemented for review | Source-based naming lint and submitted-slice evidence checks guard specificity. Only a better grounded refinement with matching explicit excerpts is accepted. Disputed recognizable dates may be omitted without changing the AI wording or adding dates; other unsupported names remain in diagnostics and use a safe review placeholder when necessary; human correction remains essential. This trades occasional conservative review prompts for avoiding fabricated identifying details. |
| 035 | Implemented for review | Add optional filename assessment/refinement/expansion fields to analysis schema v1, keeping existing artifacts readable. Record refinement budget/request/time/source and reuse compatible completed work. Existing drafts, approved names, collision rules and originals are not rewritten. |


## V0.1 closeout and V0.2 planning decisions — December 7, 2026

| ADR | Status | Decision |
|---|---|---|
| 036 | Accepted by user | 367cc1d is the approved application baseline; descriptive naming is sufficient for V0.1. Freeze built-in prompt refinement and accept remaining prototype limitations. Do not infer unperformed interactive acceptance from milestone acceptance. |
| 037 | Accepted permanent requirement; not implemented | Native Settings provides eight independent user-editable AI instruction capabilities, with versioned portable data/factory defaults. Protected policy and enforcement remain outside user control; no mandatory filename templates. |
| 038 | Proposed design for approval | Immutable effective instruction snapshots/hashes, full context accounting and configuration/catalog compatibility gate checkpoints. Running jobs pin old snapshots; changes never trigger automatic document mutation or bulk reanalysis. |
| 039 | User-selected design direction; implementation pending approval | PDF detail with collapsible metadata inspector; basic notebook create/rename with stable UUIDs. Use a real library catalog consistently; no approved file rename on notebook rename. |
| 040 | Proposed staged implementation | Workspace → basic notebooks → basic AI editing/default restore → local testing/comparison → history/rollback/import/export. Optional per-notebook/terminology preferences later. No app source changes before plan approval. |


## Approved V0.2 Increment 1 boundary

| ADR | Status | Decision |
|---|---|---|
| 041 | User-authorized Increment 1 | Implement native workspace, PDF controls, resizable/collapsible inspector, functional native Settings, preserved diagnostics and isolated fictional demonstration. Use NavigationSplitView/PDFKit and existing Core/Services; freeze naming. Supersedes ADR 040's initial approval gate for Increment 1 only. |
| 042 | Increment 1 implementation | Expose existing manifest notebook catalog read-only, never rewrite it during navigation. Notebook creation/rename remains Increment 2. User-selected future notebook work in ADR 039 is not current authorization. |
| 043 | Increment 1 implementation | Serialize thumbnail rendering and bound memory caching. Guard asynchronous selection loads and flush drafts before switching; running jobs keep their document identity and do not steal selection. Native inspector and Settings use persistent workspace preferences, with separate UI test suites. |


## Permanent future remote access — accepted direction, implementation deferred

These decisions clarify future architectural compatibility only; they do not authorize application changes, network dependencies, NAS/Docker/iCloud setup or deployment. Detailed trade-offs and unperformed gates: [RemoteAccess.md](RemoteAccess.md).

| ADR | Status | Decision and trade-off |
|---|---|---|
| 044 | Accepted permanent requirement; future implementation | Support native Mac, native iPhone/iPad, browser, off-home-network access and separate authorized users/Apple IDs. ADRs 001/002 remain the current native-client/repository choices, not constraints banning future web/server targets. Reuse platform-independent Core values where feasible; platform adapters remain distinct. |
| 045 | Accepted storage direction; production mechanics provisional | iCloud Drive remains planned primary storage for original documents, attachments, rich notes and portable authoritative metadata. Mac stays local-first/offline and independent of NAS/API availability. Clarifies ADRs 005/010/017: disposable local/NAS indexes are separate from file authority, and current single-writer test storage is not distributed coordination. |
| 046 | Required future evaluation; no deployment selected | Evaluate DS923+ Docker serving replica, portable metadata/text sync, authenticated REST API, responsive web, independent full-text index and separate versioned backup/recovery. FTS5 first candidate; evaluate PostgreSQL only when justified. Never synchronize a live index or expose database ports publicly. |
| 047 | Required future feasibility; protocol unresolved | Assume neither a native NAS iCloud client nor direct private-iCloud access by a conventional browser. Evaluate an authorized macOS publisher with hydration, incremental coherent UUID/revision/hash manifests, resumable/idempotent staged publication, conflict/deletion/restore and permission handling. Local locks/renames in ADRs 017/018 are not a cross-host transaction protocol. NAS serves prior verified authorized content without the Mac. |
| 048 | Accepted security constraints; mechanisms require evaluation | Tailscale is preferred private-access candidate; authenticated HTTPS proxy/tunnel alternatives remain under evaluation. Require individual authentication and authorization at API/index/resource boundaries; no unauthorized results/snippets/counts/thumbnails/downloads. Explicitly decide Apple-ID mapping, policy authority and Mac-offline revocation/freshness trade-offs. Private reachability is not application authorization. ADR 004's on-device AI restriction remains intact. |
| 049 | Accepted staged client direction; future implementation | Initial web access is read-only; native iOS plans include search/browse/view/download/share, appropriate direct iCloud access, offline cache and Face ID, with scanning/Share Sheet later. End-user remote edits/uploads wait for validated sync/conflict/restore behavior. Future schemas must preserve portable IDs/text/relative references/revisions and handle unknown fields safely; no speculative interfaces or migrations now. |

## V0.2 Increment 2 — basic notebook management

| ADR | Status | Decision and trade-off |
|---|---|---|
| 050 | Implemented under Increment 2 authorization | Separate versioned portable notebook catalog with stable UUIDs, timestamps/revisions and retained historical notebook versions. Atomic whole-catalog updates under the existing single-writer lock suit dozens of notebooks; no database/network dependency or speculative organization model. |
| 051 | Implemented compatibility strategy | Preserve manifest v1 bytes and migrate inline notebook identities once to notebooks.json. Preserve document references/drafts/filenames; unresolved and duplicate-name identities remain explicit, never merged. Missing legacy creation dates use catalog-record migration time, not claimed historical dates. Older binaries must not edit upgraded catalogs. |
| 052 | Implemented manual assignment boundary | Rename only the catalog; explicitly move one approved document by atomically updating its approved notebook UUID and revision/provenance after integrity verification. Keep original path/bytes and all other metadata; no implicit or bulk movement. |
| 053 | Implemented catalog-aware AI context | Pin actual notebook choices plus revision for prompt counting, generation, unique-name resolution and checkpoint compatibility. No AI creation or silent draft replacement. Oversized catalogs fail within existing budgets; no truncation or naming-instruction changes. |
| 054 | Implemented navigation; future organization deferred | Counts include non-cancelled saved and pending assignments; calculate once per metadata snapshot, sort notebook display names alphabetically and persist destination by library UUID. Parent stacks/order/archive/ACLs/ENEX mapping and distributed conflict semantics require later versioned design, not placeholder functionality. |

## V0.2 Increment 3 — user-local AI instructions

| ADR | Status | Decision and trade-off |
|---|---|---|
| 055 | Implemented under Increment 3 authorization | Eight stable capability IDs in a bundled versioned factory resource and portable private JSON overrides. Missing override selects factory; exact empty text deliberately omits optional advice. Native Settings owns drafts; explicit Save publishes, Revert reloads, restore changes drafts only. Bulk restore confirms first. |
| 056 | Implemented factory compatibility boundary | Factory-only requests retain accepted literal instructions, schema descriptions, source cues and naming selection. Custom requests use a separate protected policy and neutral structural guides, with resolved capability advice in the same combined request. Custom filename generation avoids factory editorial ranking/refinement when grounded; evidence/date/safety guards remain. No new request per editor. |
| 057 | Implemented persistence and provenance | User/device-local Configuration/active.json and immutable revisions/UUID.json, atomic active replacement, exact-text canonical SHA-256, revision ancestry and compare-before-publication. Invalid files remain untouched until explicit Restore All and Save, which preserves their bytes. This is local single-process persistence, not distributed synchronization or backup. |
| 058 | Implemented conservative compatibility | Pin configuration before extraction/analysis. Record revision/hash/factory/composer/custom-capability identity on runs and derived document metadata. Resume requires matching full provenance plus prior catalog/source/extraction/provider/policy/budget identities. Legacy missing identities and new restore revisions invalidate reuse. No Settings-triggered document mutation. |
| 059 | Implemented capacity boundary | Save validates current on-device schema/instructions/catalog with source and response reserves. Execution preserves factory-planned source slices and rejects custom prompts that cannot fit them; no silent truncation or additional chunking to accommodate settings. Save-time acceptance cannot guarantee every future document/catalog fits. |

## V0.3.1 — Notebook Groups and Hierarchy

| ADR | Status | Decision and trade-off |
|---|---|---|
| 060 | Implemented under V0.3.1 authorization | Extend the existing catalog to schema 2 for group UUIDs, optional parents, ordering and retained group revisions/tombstones. Atomically upgrade flat catalogs; preserve document files and notebook identity/history. Validate parent existence/cycles and disallow nonempty deletion; no second storage authority or physical filing change. |
| 061 | Implemented classification context | Supply hierarchy-qualified notebook labels, with UUID disambiguation for colliding paths, within existing combined AI requests. Resolve only existing notebook UUIDs. Pin exact labels and catalog revision using existing budgeting/checkpoint guards; no new classification request or filename-guidance changes. Group expansion is a local library-keyed UI preference, not portable document authority. |

## V0.3.2 — Advanced Tag Management

| ADR | Status | Decision and trade-off |
|---|---|---|
| 062 | Implemented | Portable UUID tag authority with exact legacy spellings and parallel optional document tag IDs. Normalize uniqueness only for new names; retain ambiguous legacy variants. Marker version 2 rejects old writers. No PDF moves or content changes. |
| 063 | Implemented | Durable tag-only before/after journal, atomic per-record writes and idempotent roll-forward recovery; block competing metadata writes while pending. Retain completed plans privately. Pin bounded tag vocabulary and revision into existing combined prompts/checkpoint compatibility; proposals require explicit approval. No distributed transaction or undo UI. |

## V0.4.1 — ENEX inspection boundary

| ADR | Status | Decision and trade-off |
|---|---|---|
| 064 | Implemented | Standalone read-only service uses Foundation streaming XML, disabled external resolution, explicit entity rejection, incremental attachment size counting and private per-note temporary records. Parse ENML after the outer XML pass; show inert source only. Native paged inspection has no store dependency. Explicit caps/unsupported warnings prevent implying complete migration readiness; preservation mapping and limits are in ENEXInspection.md. No migration engine, new dependency or library schema change. |

## V0.4.2 — restartable source-preserving migration

| ADR | Status | Decision and trade-off |
|---|---|---|
| 065 | Implemented in isolated test libraries only | Extend existing document authority with optional migration provenance and ENML-anchored packages for PDF/image/rich-note/native/composite sources. Preserve exact per-export archives plus complete note-level content, unknown metadata and attachment relationships. Marker 3 rejects old writers; legacy PDFs still decode. No production rich-note format or wizard is selected. |
| 066 | Implemented | Pin explicit notebook/group/tag mapping and stable export-hash/ordinal UUID plans; checkpoint all staged file hashes before synchronized verified publication. Resume recognizes already published directories. Cross-export complete-note fingerprints require explicit retain/skip decisions; never deduplicate by title or attachment alone. Persist skips and retain failed/unresolved source data. Recovery limits and production gates are in MigrationStrategy.md. |

## V0.4.3 — wizard plans and reports

| ADR | Status | Decision and trade-off |
|---|---|---|
| 067 | Implemented for isolated development libraries | Keep the native five-step wizard separate from the current library. Persist schema-1 library-bound plans and verified full-source preparations; adopt them into existing engine checkpoints after explicit mapping/destination confirmation. Stable proposed UUIDs support restart without duplicate catalog creation. Reconciliation verifies published packages and exposes failed/unresolved/skip/retain decisions; retries rebuild only unpublished source from the archive and retain old staging. Portable JSON reports omit bodies/bytes and cannot be imported as execution authority. Production migration and broader recovery remain gated. |

## V0.5.1 — filesystem scanner integration

| ADR | Status | Decision and trade-off |
|---|---|---|
| 068 | Implemented for while-open PDF capture | Use top-level polling and app-scoped bookmarks for explicitly chosen non-overlapping folders; reject library/Git/recursive loops. Persist library-bound capture intents with document UUIDs and monotonic state revisions, reuse verified Inbox imports, and retain incomplete attempts. Optional processing is separate from detection; optional Processed moves follow durable verification. No daemon, driver, new dependency or change to manual approval. Stability remains a producer heuristic; hardware/power-loss gates are documented in FolderCapture.md. |

## V0.5.2 — native scanning and PDF preparation

| ADR | Status | Decision and trade-off |
|---|---|---|
| 069 | Implemented for review | ImageCaptureCore discovery remains unselected until explicit user choice; use Apple’s native scanner view for supported controls and private reusable profiles. Assemble received files through PDF preparation into the existing Inbox. Monitored folders remain the universal fallback; no driver/daemon. Hardware acquisition is unverified. |
| 070 | Implemented for review | PDF edits create new Inbox UUIDs with verified source-byte archives and output-page provenance. Existing originals/manual metadata/checkpoints are immutable; new identities have fresh analysis state. Verify archives during import/approval/reopen. Temporary plans are session-only; split retries skip acknowledged outputs within the session. Details and limits: NativeCapturePreparation.md. |

## V0.5.3 — mobile capture inputs

| ADR | Status | Decision and trade-off |
|---|---|---|
| 071 | Implemented for review | Keep iCloud capture in the existing folder/history authority. Wait for current local cloud state, request downloads, reset stability on unavailability and preserve verified copy/duplicate recovery; do not synchronize the library. Native AppKit service-pasteboard capture preserves multipage payloads and reuses PDF preparation/Inbox approval. Files fallback stays available; actual iPhone/shared-account/live-cloud checks remain manual. Details: FolderCapture.md. |

## Accelerated Version 1 — Package 1

| ADR | Status | Decision and trade-off |
|---|---|---|
| 072 | Implemented for review | Use system SQLite FTS5 as a rebuildable local derived index, reconciled from portable records/text; no new external dependency or storage authority. Render ENML through an XML-to-native-formatting allowlist, never a web view. Basic edits append verified plain-text revisions while immutable ENML/originals/attachments and approved metadata stay intact. Attachment views/opens use verified copies. Rich editing and UI polish defer to Version 2; production storage/sync/backup and migration/release remain Package 2/3 gates. |

## Accelerated Version 1 — Package 2

| ADR | Status | Decision and trade-off |
|---|---|---|
| 073 | Implemented for review | Schema-4 library descriptors distinguish test/private/shared authority. Keep device state and FTS outside production roots; use file coordination, optimistic checksum baselines and immutable revision receipts. Detect replicated branches without automatic merging; OS/Finder grants sharing, labels do not. Backups copy verified portable authority into independent immutable versions; restore publishes only a new library. See ProductionStorage.md for limitations and recovery semantics. |

## Version 1 release candidate

| ADR | Status | Decision and trade-off |
|---|---|---|
| 074 | Implemented for manual production acceptance | Production wizard borrows the active coordinated store with explicit library-UUID authorization, leaving its lifecycle intact. Final plan confirmation still gates execution. Production retains schema 4; plans/checkpoints use coordinated reads/writes and unique publication tokens to prevent repeated operational states appearing as revision branches. Debug libraries/preferences are isolated and production opening is refused; Release keeps the existing bundle identity and sandbox. Local release/install instructions and acceptance limits: Version1Setup.md. |

| 075 | Version 1 correction, implemented for manual acceptance | Reuse local processing with device-local staging/transactions associated with destination UUID/root. Publish only approved verified packages with immutable checksum manifests; readers gate visibility on complete assets, independent of iCloud event ordering. Retain local work for replay and include it in backups. Schema-5 libraries/schema-2 published records gate older binaries; no automatic conversion/repair of legacy pending cloud files. Details: ProductionStorage.md. |

| 076 | V1 read-only rich viewing; supersedes ADR 072’s no-web-view choice | XML/tag/inline-CSS allowlists produce sanitized HTML for nonpersistent WKWebView. Verified raster images use opaque memory-only resource tokens; content JavaScript, network/file schemes and navigation are blocked independently. Current edits remain separate from original formatting. Attachment-only PDF/image notes reuse native viewers with verified temporary copies; generated opaque attachment links dispatch only mapped resource indexes to native controls, never network navigation. Mixed notes retain formatting. No original/migration writes. |

| 077 | V1 Trash, implemented for manual acceptance | Keep soft-deleted payloads in place, with compact versioned lifecycle catalogs (shared for approved records; local for unpublished work). Overlay Trash status in memory, filter derived indexes/counts, and journal purged intent before deleting owned payloads/revisions. Retain minimal tombstones; compare high-water catalogs and immutable receipt evidence to refuse stale state. Schema 6 gates old clients. Source ENEX archives/migration evidence and independent backups remain; no secure-erasure claim. |

V1 deleted-note migration decisions are explicit, plan-persisted and pinned to lifecycle revisions. Restore retains identity; permanent-deletion reimport uses a new identity while old tombstones remain authoritative. Verified active source matches prevent duplicate recovery; later deletion invalidates old decisions.

## V2 Package 1

| ADR | Status | Decision and trade-off |
|---|---|---|
| 078 | V2 Package 1 | Extend the existing device-local SQLite FTS database with a checksum-validated library projection, catalog/count cache and per-record file signatures. Return cached state before touching document trees; perform cooperative background reconciliation and changed-content indexing. Cached metadata is never authoritative: validate catalog/lifecycle/conflict state before writes, retain stale records when files are unavailable, verify selected originals/attachments on demand, and preserve explicit baseline adoption and immutable receipts. No portable schema change or external dependency. |

## V2 Package 2

| ADR | Status | Decision and trade-off |
|---|---|---|
| 079 | V2 Package 2 | Keep private/shared values as compatible internal storage markers but present one active whole-folder library. Reuse the migration service with per-intent session checkpoints under `migrations/<export SHA>/sessions/<session UUID>`; one verified source archive remains shared. New intent means new document UUIDs, automatic retries mean the same UUIDs and tombstones still gate them. Legacy jobs keep their original namespace. No source format relocation, external dependency or weakened XML/conflict protection. Source dates populate new records and legacy dates remain read-time projections; notebook moves preserve modification dates. |

## V2 Package 4

| ADR | Status | Decision and trade-off |
|---|---|---|
| 080 | Implemented for manual UAT | Reuse the offline allowlisted ENML renderer and native PDF viewer. Mixed-note PDFs become lazy PNG page requests through the existing opaque custom scheme; decode verified immutable snapshots off the main actor with bounded image/document caches. No JavaScript, PDF plug-ins, network access or broad file grants. Native editing imports only sanitized inert HTML after media references become private attachment tokens; plain-text paste and explicit file insertion prevent arbitrary pasted file wrappers. Append rich ENML plus bounded checksummed added bytes inside existing immutable note JSON; original imported resources remain in place. Metadata schema 3 and body/reference schema 2 fail closed in older clients; legacy records remain unchanged. Existing coordinated publication/conflict, local index and backup authority are reused. Embedded new attachments trade revision size for a small atomic persistence boundary; deduplicated asset storage and exact advanced CSS round-trip remain future work. |


## V2 Package 5

| ADR | Status | Decision and trade-off |
|---|---|---|
| 081 | Implemented for manual UAT | Extend existing device-local SQLite with checksummed, schema-versioned per-source/page text checkpoints and worker pause state. Bind keys to library/root, verified content SHA, MIME, preserved recognition and existing engine/configuration. Deduplicate identical sources within the same library; index native PDF text/supported inert recognition before optional OCR. Process one page at a time off the main actor and retain only successful completed/blank pages for retry. FTS rebuild preserves compatible extraction artifacts; deleting all derived state safely requires reprocessing. No authoritative metadata/schema changes or new database/service. Pending cloud files wait; checksum/conflict failures remain visible. Per-notebook display/sort preferences are device-local, keyed by stable UUIDs. |


| ADR | Status | Decision and trade-off |
|---|---|---|
| 082 | V2 candidate | Bill approved isolated DocVault-owned editing code to preserve viewer layout/caret positioning. Keep WKWebView page JavaScript disabled, CSP script/network/object prohibitions and opaque resource validation. Only the named isolated content world enables inert DOM editing; protect media wrappers, accept plain-text paste, block drops and serialize allowlisted tags/attributes back to ENML with original media references. Reuse immutable revision/conflict saves; retain pending edits atomically in device-local drafts and flush before navigation/library switch/quit. Keep original rendering read-only and unsupported active/unknown content non-editable. Move controls outside the hosted inspector/scroller boundary and reuse native note actions in header context menu. No production deployment or V3 work. |


Direct-PDF commentary follow-up: reuse the existing rich note body/reference schema for two escaped, labeled ENML divs (`docvault-pdf-before`, `docvault-pdf-after`). Keep the original PDF as the authoritative original at its existing path; no attachment-byte duplication or new asset-reference schema. Native text areas surround the existing PDFWorkspace and retain bounded device-local drafts. Existing immutable note history, publication/conflict checks, backups and local text indexing apply; unchanged original PDF extraction/analysis references are retained. No production migration or deployment.
