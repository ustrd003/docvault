# Requirements and traceability

Approved source: master initialization request and Sprint 1 Steps 1–3 approval. Status includes the authorized persistent Inbox/local storage milestone; design/backlog is not implemented. IDs are stable and must not be renumbered.

| ID | Requirement | Status | Acceptance / evidence |
|---|---|---|---|
| FR-IMPORT-001 | File picker and drag-and-drop PDF import | partial | Persistent PDF picker import implemented; drag/drop remains planned |
| FR-IMPORT-002 | Private staging; approved filing only after user review | implemented locally | Explicit approve/save; cancellation retains staging |
| FR-IMPORT-003 | Persistent Inbox survives restart | implemented locally | Approved lifecycle refinement: pendingImport, readyForAnalysis, processing, awaitingReview, approved, failed, cancelled; restart/retry tests |
| FR-IMPORT-004 | Preserve source bytes, original filename and import provenance | implemented locally | Source/staged/saved hash and original-name tests |
| FR-IMPORT-005 | Multiple watched folders, completed writes, deduplicated events, retries and PDF/JPEG/PNG/TIFF/HEIC | PDF portion implemented in V0.5.1; image formats remain backlog | Focused stable/capture/recovery tests; FolderCapture.md |
| FR-IMPORT-006 | Universal manufacturer-independent capture; optional hardware-validated ImageCaptureCore | Folder-based PDF capture implemented; ImageCaptureCore/hardware validation deferred | Native synthetic folder check; actual hardware remains unverified |
| FR-IMPORT-007 | iPhone Files/shared Inbox and optional Continuity Camera | backlog | Authorized capture reaches Inbox |
| FR-AI-001 | SystemLanguageModel on-device only, runtime readiness and manual fallback | implemented | Availability shown; no cloud client; app usable when unavailable |
| FR-AI-002 | Structured filename, type, billing period, notebook, tags and summary suggestions | implemented | Synthetic generation plus output validation |
| FR-AI-003 | All AI suggestions editable; approval before filing or creating notebooks | partial | Editable diagnostic and persistent review; explicit approval/save implemented; notebook creation deferred |
| FR-AI-004 | Track page, excerpt, explicit/inferred and missing/ambiguous values where practical; no invented evidence or confidence scores | partial | Persisted evidence, page matching and whitespace status; text match is not factual proof |
| FR-AI-005 | Distinguish document/import dates and billing period; unknown fields remain unknown | partial | Optional period and semantic synthetic validation |
| FR-AI-006 | Prefer existing notebook/tag IDs, bounded long-document context and untrusted-input isolation | partial | Synthetic allowed notebook check; bounded Quick/Deep context and coverage tests implemented |
| FR-AI-007 | Optional future Ollama; individual features disableable; persistent resource-aware batch queue with pause/resume/progress | backlog | Restart/retry/concurrency tests; no installation authorized |
| FR-AI-008 | Migrated content AI enhancement is separate and opt-in | backlog | Migration retains original titles and metadata |
| FR-ORG-001 | Arbitrary UUID notebooks, nested stacks, tags, icons/colors, ordering, moves, rename, archive and annual creation | partial — Increment 2 | Persistent basic create/rename/review assignment and explicit single approved-document moves implemented; stacks/order/archive/annual creation remain deferred |
| FR-ORG-002 | Favorites, recent, Inbox, AI Review Queue, smart collections, archives and recoverable trash | backlog | Navigation and lifecycle acceptance tests |
| FR-ORG-003 | Preserve supplied hierarchy exactly; unknown stack contents remain unknown | fixture | Compare fixture names and unknown flags |
| FR-STORAGE-001 | Versioned portable JSON authoritative; UUID identities; originals and attachments recoverable in Finder | partial | PDF metadata/staging/saved files implemented; attachments deferred |
| FR-STORAGE-002 | SHA-256 exact duplicates; distinguish filename collisions, rescans and revisions; no silent discard/overwrite | partial | Exact matches require choice; same names/different bytes remain separate; semantic matching deferred |
| FR-STORAGE-003 | Local rebuildable SQLite FTS5; never sync a live database | design | Delete index and rebuild from files |
| FR-STORAGE-004 | User-selected iCloud production storage with separate Apple IDs and private/shared boundaries | provisional | Two-account permission/offline/conflict experiments |
| FR-STORAGE-005 | Safe updates, explicit conflicts, offline operation, placeholder download and observation/coordinated access | provisional | Concurrent revisions and interrupted writes recover |
| FR-STORAGE-006 | Evaluate human-readable notebook folders versus UUID layout; complete notebook-folder export | provisional | Rename/collision/Finder/backup comparison |
| FR-STORAGE-007 | Evaluate portable HTML rich notes, images, attachments and web clips; preserve unsupported sources | provisional | Rich-content round-trip and recovery |
| FR-MIGRATION-001 | ENEX notebook/bulk import preserves titles, dates, tags, rich content, resource names, URLs and supported metadata | V0.4.2 isolated engine and V0.4.3 native wizard implemented; production gated | Focused preservation/recovery/mapping tests and one private real-export reconciliation; MigrationStrategy.md |
| FR-MIGRATION-002 | Preserve ENEX, separate stack mapping, disable external XML entities and unsafe HTML/extraction | Implemented for isolated engine | Verified per-export archive, explicit notebook/group/tag mapping, entity rejection, inert placeholders and unchanged source checks; MigrationStrategy.md |
| FR-MIGRATION-003 | Resumable/idempotent dry run, progress, retry, count reconciliation and resource checksums | backlog | Interrupt/restart and source/destination reconciliation |
| FR-SEARCH-001 | Search titles, content, PDF/OCR, tags, notebook names, attachment names, summaries and metadata | backlog | Search fixture matrix |
| FR-SEARCH-002 | Filter notebook/stack/tag/type/date/merchant/archive/source and saved searches | backlog | Filter intersection tests |
| FR-UI-001 | Native SwiftUI/AppKit light/dark accessible interface, menus, keyboard, resizable three columns, context menus, multiselection and settings | partial | Increment 1 workspace/Settings; visual/accessibility acceptance pending; multiselection/context menus remain deferred |
| FR-UI-002 | PDF viewing/manipulation, rich editor, images, attachments, metadata and editable review | partial | PDF controls, editable inspector and readable saved metadata; other content/manipulation features deferred |
| FR-SECURITY-001 | No document content sent to external AI; no sensitive log content; development uses synthetic/redacted fixtures | implemented | Provider/source review; no network client |
| FR-SECURITY-002 | Evaluate sandbox bookmarks, Keychain and optional Touch ID; Touch ID is not file encryption | design | Relaunch access and security review |
| FR-SECURITY-003 | Reject unsafe paths and extraction; production destructive operations need approval | partial | PDF/metadata traversal and symlink tests pass; archive extraction remains deferred |
| FR-SECURITY-004 | Independent verified backups and restore; download placeholders; evaluate Synology | backlog | Restore offline and verify checksums |
| FR-QUALITY-001 | Maintainable native modular services reusable on future mobile platforms; no paid service/dependency requirement | implemented | Two library modules; dependency-free build |
| FR-QUALITY-002 | Support more than 5,000 notes and restartable resource-aware processing | backlog | Large synthetic library performance/recovery tests |
| FR-QUALITY-003 | Maintain authoritative docs, decisions, changelog, meaningful commits and actual test reports | implemented | Milestone record and clean Git status |
| FR-QUALITY-004 | No Evernote cancellation until validated migration and independent restore | backlog | Production readiness checklist |

## Nonfunctional requirements

| ID | Requirement | Verification |
|---|---|---|
| NFR-PRIVACY-001 | Local-only AI and synthetic development data | Provider review; no cloud fallback |
| NFR-INTEGRITY-001 | Original bytes preserved; never silently overwrite | SHA-256 and failure-injection tests, planned |
| NFR-PORTABILITY-001 | Recover without proprietary app/database | Files + JSON recovery/export, planned |
| NFR-RELIABILITY-001 | Recover imports, conflicts and failed saves | Restart and interruption matrix, planned |
| NFR-PERFORMANCE-001 | Scale beyond 5,000 notes without blocking UI | Establish measured baselines before setting budgets |
| NFR-ACCESSIBILITY-001 | Keyboard, VoiceOver, contrast and light/dark support | Native controls now; full audit planned |
| NFR-COMPATIBILITY-001 | macOS 26 minimum, validate API availability | Deployment-target build; macOS 26 runtime still needed |

## Current automated mapping

Core validation tests: FR-AI-002/005/006. Service tests: FR-AI-001/002, NFR-PRIVACY-001. UI launch test: FR-UI-001. Actual executions are recorded in Validation.md. Remaining acceptance tests are planned, not claimed as passing.

## Additional approved capture and demonstration requirements

| ID | Requirement | Status | Acceptance |
|---|---|---|---|
| FR-DEMO-001 | Separate synthetic demonstration/test libraries using fictional identities, accounts and amounts | Implemented: isolated five-PDF fictional demo | Never select production roots; inspect generated corpus |
| FR-DEMO-002 | Repeatable demo creation/reset including bills, receipts, statements and manuals | Initial creation implemented; reset deferred | Separate marked root; five fictional document types; no reset/deletion action |
| FR-CAPTURE-001 | Native scanner discovery, hardware-supported controls, reusable profiles and multipage Inbox capture | Implemented for review | NativeCapturePreparation.md; owned hardware acquisition unverified |
| FR-CAPTURE-002 | Rotation, blank indicators, merge/split/reorder and previewed derivatives; searchable PDF generation remains deferred | Preparation implemented for review | NativeCapturePreparation.md; page order/original/archive integrity tests |
| FR-CAPTURE-003 | Future automatic/barcode separation and scanner buttons | Future | Hardware-specific acceptance |

## PDF diagnostic and naming refinement

| ID | Requirement | Status | Acceptance |
|---|---|---|---|
| FR-AI-009 | AI independently selects a descriptive filename from actual contents; no mandatory convention/templates; examples illustrative; user can edit; no invented details | Implemented | Free naming, extension/compatibility and no-overwrite tests; original filename preserved; migration titles unchanged by default |
| FR-PDF-001 | Read-only PDFKit text extraction preserves page association and source bytes | Implemented | Synthetic multipage extraction/byte tests; supplied PDF checksum before/after |
| FR-PDF-002 | Surface missing-text pages, locked/corrupt/oversized PDFs and context limits; no silent truncation | Implemented diagnostic limits | Missing/failed-page/corrupt/page-count/input-size tests, native Vision OCR and explicit partial analysis |

PDF content is untrusted data, never user/developer instructions. Source excerpt matching is a basic check, not factual validation. Free naming supersedes the original exact expected filename example; it is not an acceptance constraint.

## Persistent library traceability

| ID | Requirement | Implementation / verification |
|---|---|---|
| FR-INBOX-001 | Durable staging, text, suggestions and processing state | LocalLibraryStore + InboxProcessor; persistence and interrupted-processing tests |
| FR-INBOX-002 | Retry failure, reanalyze, manual review/file without AI | Stubbed failure/unavailable/success tests; native manual-save UI test |
| FR-INBOX-003 | Explicit cancellation retains resources and supports restoration | Cancel/restore restart test; confirmation dialog |
| FR-INBOX-004 | Separate suggested, review-draft and approved metadata | Schema round-trip and reanalysis/draft/approval tests |
| FR-LIBRARY-001 | Isolated local test root outside Git/iCloud; portable UUID storage | Marked sandbox root and independent UI test roots; Finder action |
| FR-LIBRARY-002 | Recoverable approval publication; no partial saved success | Before/after-publication and incomplete-transaction tests |
| FR-LIBRARY-003 | Reopen saved document after restart | Store reopen/hash tests and native relaunch/reopen test |
| FR-LIBRARY-004 | No unsafe paths, symlinks or overwrites | Traversal/symlink/destination/collision tests |
| FR-LIBRARY-005 | Schema version handling and integrity | Future-schema preservation, SHA-256 vector, source/derived checksum tests |

NFR-INTEGRITY-001 now has local import/save/reopen/failure-injection coverage. Production backup, power-loss durability, cross-account synchronization and large-library performance remain unverified. See PersistentInboxMilestone.md for actual executions.

## OCR and extraction quality requirements

| ID | Requirement | Implementation / acceptance |
|---|---|---|
| FR-OCR-001 | Assess native text per page; selectively use local OCR | TextQualityAssessment + PDFTextExtractor; native/poor/mixed decision tests |
| FR-OCR-002 | Automatic, Existing Text Only, Force OCR; rerun without replacing drafts | Shared native controls and cache configuration; unit/native UI tests |
| FR-OCR-003 | Native accurate Vision OCR, configurable languages, rotation and practical reading order | Revision 3; English/French/bilingual and rotated actual Vision fixtures |
| FR-OCR-004 | Progress, cancellation and bounded per-page rendering | Current-request cancellation, checkpoint recovery, 2400px default cap and worker/autorelease pools |
| FR-OCR-005 | Portable persistent extraction identity/configuration/method/status/text/warnings/timestamps/timing | Artifact schema v2; metadata v1 optional summary and basis fields; serialization tests |
| FR-OCR-006 | Invalidate incompatible caches; preserve existing v1 documents | Identity/hash/config/engine checks; persisted legacy lazy-upgrade test |
| FR-OCR-007 | Never change source bytes, order, orientation or silently remove blank pages | Before/after hash checks, source-preserving render and blank/rotation tests |
| FR-OCR-008 | Page-aware AI input, evidence provenance, explicit missing/failed pages and partial consent | Page markers, normalized OCR evidence, explicit partial-analysis test and review warnings |
| FR-OCR-009 | No silent long-document truncation | Bounded Quick/Deep requests and oversized-page slices; explicit coverage; legacy-provider bound retained |
| FR-OCR-010 | Recover errors, cancellation and application interruption; manual filing remains | Corrupt/locked/empty/blank/failure/cancel/checkpoint/restart tests; original staging retained |
| FR-OCR-011 | Repeatable synthetic fixtures and actual measurements | Native generator and Vision benchmark; known-term results, measured durations/RSS, no fabricated accuracy |

FR-PDF-002 now includes implemented OCR modes and explicit partial results; OCR is no longer deferred. Existing filename, draft separation, duplicate, approval, original integrity and reopening requirements remain unchanged. Full-text search and searchable PDF derivatives are still backlog items.


## Long-document milestone requirements

| ID | Requirement | Implementation / acceptance |
|---|---|---|
| FR-ANALYSIS-001 | Budget all context; preserve pages/characters without truncation | Dynamic context size; instruction/schema/full-prompt tokens and output/margin reservations; chunk continuity tests |
| FR-ANALYSIS-002 | Default efficient Quick; optional Deep | Five relevant initial pages including last; expansion when identification insufficient; Deep all usable text; native picker |
| FR-ANALYSIS-003 | Coverage/provenance visible and persistent | Source/extraction hashes, mode/provider/status/timing/requests and separate extracted/submitted/analyzed/omitted/failed page lists |
| FR-ANALYSIS-004 | Evidence-linked conflict-safe consolidation | Submitted-slice exact/normalized matches; unsupported/inferred facts excluded from automatic filing fields; distinct values flagged and unset |
| FR-ANALYSIS-005 | Cancellation, retry/recovery and drafts | Immutable request checkpoints, compatibility validation and persisted restart reuse; reanalysis never replaces edited draft |
| FR-RETENTION-001 | Conservative auditable preview; no existing data deletion | Original/current/basis/active/recovery/cancelled/unknown/transaction protection, two extra recent checkpoints and persisted preview audit; no delete API |
| NFR-PERF-002 | Measure actual on-device short/long and cold/warm OCR | Synthetic CLI integration, phase timings, RSS and cancellation/reopen measurements in LongDocumentMilestone.md |

The extraction guard is now 256 pages / 50 MB, with no skipped tail pages. Larger inputs fail explicitly and remain manually fileable. These are prototype resource guards, not production capacity promises. All previous review, naming, integrity, duplicate and manual filing requirements remain in force. Acceptance testing and production UI are the next approval gates.


## V0.1 filename acceptance correction

| ID | Requirement | Implementation / acceptance |
|---|---|---|
| FR-NAME-001 | Specific, readable and distinguishable AI names without a mandatory template | Prioritize actual product/model/service/subject, purpose/type, issuer and applicable source date; spaces and capitalization; generic headings are insufficient |
| FR-NAME-002 | Correct date role and missing/conflicting facts | Billing/statement/coverage period or tax year outranks printing/due/import/current date; source-only normalization; unsupported/disputed details remain unapproved and editable |
| FR-NAME-003 | Purpose-aware purchases and recurring documents | Identify purchases rather than Order Summary; multi-item receipts use merchant/transaction; consecutive monthly utility bills and same-merchant purchases must be distinguishable |
| FR-NAME-004 | Conditional, bounded quality correction | Evidence-first initial schema; source-based lint, relevant page ranking and at most one extra naming request per execution when needed; no automatic doubling; exact context budget and coverage retained |
| FR-NAME-005 | Preserve user intent and stored identity | Do not rewrite approved names, manually chosen underscores or review drafts; AI-only readability changes; keep source filename, extension, UUID/collision and original-byte safeguards |
| FR-NAME-006 | Actual semantic evaluation | Fictional 21-case suite, actual on-device before/after names, source-specific anchors/date roles and comparison groups; no exact-name assertions or personal PDFs |

Status update, December 7, 2026: the user accepts the naming milestone and 367cc1d as the V0.1 application baseline. Naming limitations are accepted prototype limitations; stop built-in prompt refinement. Individual interactive test executions are not inferred from milestone acceptance. V0.2 discovery/design may proceed; source implementation requires approval. See V01Closeout.md.


## Permanent user-configurable AI instructions

Basic editing/default restore, protected composition, persistence, capacity and provenance are implemented under Increment 3 authorization and in validation. FR-AICFG-005/006 history, confirmed restore and portable import/export are implemented under Increment 5 authorization; 007 testing/comparison was accepted at Increment 4. FR-AICFG-012 advanced preferences remain future work. See AIConfiguration.md for current validation and limitations. See AIConfiguration.md and V02Increment3.md for actual evidence and unverified checks.

| ID | Requirement | Planned verification |
|---|---|---|
| FR-AICFG-001 | Native Settings → AI Configuration; ordinary text editing without source edits, rebuilding or developer tools | All eight independently editable capabilities accessible by keyboard |
| FR-AICFG-002 | Separate filename generation, filename refinement, notebook classification, tag suggestions, document summaries, metadata extraction, Quick preferences and Deep preferences | Save/relaunch/round-trip each capability independently; flexible AI names, no mandatory templates |
| FR-AICFG-003 | Protected policy and code guards cannot be overridden | Attempts to bypass privacy/security, on-device processing, untrusted-source isolation, schemas, budgets, evidence, filename safety/collisions, original integrity or manual approval do not enable those actions |
| FR-AICFG-004 | User instructions and factory advisory defaults are versioned portable configuration data, not hardcoded editable Swift strings | Schema validation, atomic persistence, factory/custom/empty distinction, unknown-version preservation |
| FR-AICFG-005 | Factory defaults, per-capability/all restore, immutable history and rollback | Restore/rollback creates a new revision; prior revisions retained |
| FR-AICFG-006 | Import/export custom instructions with validation and preview | No arbitrary path execution, no silent overwrite/activation, no implicit document/test-result export |
| FR-AICFG-007 | Selected-document non-destructive prompt tests and side-by-side current/modified comparison | On-device trial artifacts isolated from originals, suggestions, drafts and approved fields; show evidence/coverage/time/requests |
| FR-AICFG-008 | Full context capacity validation with custom instructions | Count all effective layers/schema/source/output; oversized activation/test refused without silent truncation |
| FR-AICFG-009 | Prompt configuration version/hash recorded in provenance and checkpoint compatibility | Pin immutable run snapshot; changed instructions do not reuse incompatible chunks; legacy identity absence is not assumed compatible |
| FR-AICFG-010 | Settings changes have no document-processing side effects | No automatic approved rename, draft overwrite, bulk reanalysis, filing or approval on edit/save/default restore/import/rollback |
| FR-AICFG-011 | Personal terminology/preferences remain private | All testing/analysis on-device; live personal configurations/history/exports outside Git; development uses synthetic examples only |
| FR-AICFG-012 | Future optional per-notebook instructions and personal terminology/naming preferences | Define precedence and scope before implementing; retain all protected invariants |

## V0.2 selected discovery direction

User selected PDF preview with a collapsible metadata inspector and basic notebook creation/renaming. Preserve UUID references on rename, original/approved filenames and drafts. Use a real library catalog consistently in UI and AI context; do not promote DemoNotebooks or unknown migration hierarchy into user configuration. Stacks, full notebook management, production storage and sharing remain separately scoped. The staged plan is V02DesignPlan.md; current authorized/implemented increments are recorded below.


## V0.2 Increment 1 authorization and implementation

The user approved only the workspace increment against 367cc1d/7c4c9fb. FR-UI-001/002 now include native three-column navigation, filename-first metadata filtering/sorting, lazy first-page thumbnails, PDF viewing controls, resizable/collapsible inspector, native Settings and preserved secondary diagnostics. FR-DEMO-001/002 include explicit creation of a separate five-document fictional library; destructive reset is intentionally absent. At Increment 1, FR-ORG-001 and FR-AICFG were deferred; the later Increment 2 and 3 sections supersede that historical status. No production storage, full-text indexing, scanner or migration work is included. Actual test evidence, screenshots and remaining acceptance checks are recorded in V02Increment1.md.


## Permanent future remote-access requirements

**Accepted/planned only; not implemented or authorized for current V0.2.** See [RemoteAccess.md](RemoteAccess.md) for the compatibility review, unresolved decisions and feasibility gates. Preserve the current development/visual-review scope and existing approval gates.

| ID | Permanent requirement | Future verification |
|---|---|---|
| FR-REMOTE-001 | Native macOS, native iPhone/iPad and browser clients; secure access outside the home network; multiple individually authorized users with separate Apple IDs | RA-F01/04/05/09; no assumption that an Apple ID alone grants API access |
| FR-REMOTE-002 | iCloud Drive remains the planned primary store for original documents, attachments, rich notes and portable authoritative metadata | RA-F01/10; exact production layout/sharing implementation remains provisional |
| FR-REMOTE-003 | Mac remains local-first, supports offline downloaded content and never requires NAS/API availability; search databases remain separate/rebuildable derivatives | RA-F01/06/07/08; no live SQLite/WAL synchronization |
| FR-REMOTE-004 | Evaluate DS923+ Docker deployment with authorized document/portable-metadata/extracted-text replica, independent search index, authenticated REST API, responsive web client and independent versioned backup/recovery | RA-F02/06/08; SQLite FTS5 first candidate, PostgreSQL only if justified; no public database ports |
| FR-REMOTE-005 | Evaluate Tailscale as preferred private access, authenticated HTTPS reverse proxy or secure tunnel as alternatives; every document operation still requires application authentication/authorization | RA-F04/05/07; network membership alone is insufficient |
| FR-REMOTE-006 | Enforce private/shared access in API and search index, including metadata, summaries, results, snippets, counts/facets, thumbnails, previews and downloads | RA-F04/07/09; current policy rechecked despite stale index/cache; no unauthorized existence leakage |
| FR-REMOTE-007 | Evaluate a Mac publisher; assume neither native NAS iCloud sync nor conventional browser access to private iCloud Drive | RA-F01/02; explicitly validate access, hydration, entitlements, background execution and separate Apple IDs |
| FR-REMOTE-008 | Incremental durable sync with UUIDs, revision ancestry, checksums, coherent manifests, interrupted-transfer recovery, status, conflicts, deletion/restoration, permission changes and idempotent retries | RA-F02/03/07/10; no silent overwrite, partial serving or deletion inferred from placeholder/offline absence |
| FR-REMOTE-009 | NAS serves previously synchronized authorized documents when Mac is offline; serving replica remains separate from independent versioned backups | RA-F07/08; define policy freshness, revocation and fail-closed expiry before claiming immediate enforcement |
| FR-REMOTE-010 | Native iOS remote search, notebook/tag browsing, PDF/image viewing, downloading/sharing, authorized direct iCloud where appropriate, offline cache and Face ID; later scanning/Share Sheet import | RA-F01/09/10; evaluate platform-independent Swift Core reuse and file protection separately from biometric gating |
| FR-REMOTE-011 | Initial responsive web app is read-only: full-text search, notebook/stack/tag browsing, metadata/summaries, PDF/image viewing, download/print, individual accounts and private/shared libraries | RA-F04/09; no direct database/private-iCloud dependency; end-user remote edits/uploads deferred until validated sync/conflicts |
| FR-REMOTE-012 | Preserve portable schemas, stable identifiers, extracted text/provenance, relative references, revisions and UI/storage/processing separation; do not create speculative interfaces, services or dependencies now | RA-F10; compatibility review and ADRs 044–049; no current schema migration |

These requirements extend FR-STORAGE-003/004/005/007, FR-SEARCH-001/002, FR-SECURITY-001/004 and FR-QUALITY-001. They do not mark future storage, remote access, clients, identity or feasibility tests implemented/passed.

## V0.2 Increment 2 — Basic Notebook Management

Authorized after engineering acceptance of `719c077`. Preserve the Increment 1 workspace, all historical accessibility observations and unverified acceptance checks. Implementation/evidence: [V02Increment2.md](V02Increment2.md).

| ID | Requirement | Implementation / boundary |
|---|---|---|
| FR-NB-001 | Portable notebook UUID, name, record timestamps, schema and revision ancestry/history | Core NotebookRecord and NotebookCatalog; atomic library-relative notebooks.json; no machine paths |
| FR-NB-002 | Native create/rename, Unicode names, invalid/duplicate validation, alphabetical sidebar | File menu, sidebar, review action, native sheets and context Rename; UUID is independent of display name |
| FR-NB-003 | Conservative existing-library compatibility | Import legacy manifest UUID/name pairs once; preserve manifest and document bytes/metadata; no inferred or merged identities; unresolved references retained |
| FR-NB-004 | Review assignment and explicit single approved move | Actual catalog picker, create-and-assign while reviewing, manual filing, explicit Move sheet, revision/provenance; no filename or source changes |
| FR-NB-005 | Notebook counts/filtering and persistent navigation | Saved plus pending visible assignments (including suggestions when no human draft), excluding cancelled; one metadata pass, no PDF reads; per-library destination preference |
| FR-NB-006 | Actual catalog AI classification and checkpoint compatibility | Same snapshot for prompts/counting/resolution, unique normalized-name resolution to UUID, revision-aware checkpoint reuse; no AI creation or silent manual draft replacement |
| FR-NB-007 | Future architecture compatibility without implementation | Stable library/notebook IDs, portable records/history and optional-schema evolution support future stacks/ENEX/shared roots/NAS/API/iOS/web; no dependencies/services/configuration added |

No notebook deletion, nesting/stacks, ordering, archiving, annual rollover, bulk moves, tag catalog, editable prompts, migration, production iCloud/sharing/NAS/network/search/scanning is authorized or implemented by this increment.

## V0.2 Increment 3 implementation status

Increment 2 is accepted at 69a48f0 / cc18411; Increment 3 basic AI instruction editing is authorized and in validation. FR-AICFG basic capabilities are now implemented: eight native editors, actual factory defaults, explicit draft Save/Revert/restores, private portable versioned persistence, protected composition, length/context checks, pinned provenance and conservative checkpoint invalidation. Settings edits never auto-rename/reanalyze/apply/overwrite. Flexible AI filenames remain; factory naming is frozen at accepted behavior. Increment 4 adds isolated testing/comparison; Increment 5 adds history, confirmed restoration and import/export. Per-notebook instructions and terminology management remain future requirements. Prior acceptance limitations are retained. Full acceptance evidence and unperformed checks are in V02Increment3.md; implementation does not imply user or accessibility signoff.

## V0.3.1 Notebook Groups — implemented, awaiting review

V0.2 is accepted/closed at fa0db35; prior incomplete checks remain retained. Notebook Groups support create/rename, nested parents, notebook/group moves including root, drag-and-drop plus context-menu alternatives, remembered expansion, descendant notebook filtering/counts, alphabetical/manual ordering and confirmed empty-group deletion. The existing catalog provides stable UUID/parent/order/revision authority with conservative flat-catalog compatibility. Organization never moves PDFs or changes document assignments, approved metadata or drafts. AI uses pinned hierarchy-qualified existing-notebook context, never group assignments or extra requests. Details and actual validation: UI-Design.md and DataModel.md. Advanced tags, ENEX migration, sharing/permissions, annual rollover, production iCloud and remote access remain out of scope.

## V0.3.2 — Advanced Tag Management

Provide a persistent UUID tag catalog; native create/rename/merge/delete, chip autocomplete, collapsible searchable Tags sidebar/counts, Any/All filters and explicitly confirmed assignment/removal on selected documents. Confirm global operations with affected counts. Deleting tags never deletes documents. Conservatively preserve exact legacy spellings/associations; normalize case-insensitive uniqueness for new names. Preserve unrelated metadata, original bytes, document identities and revision history. Interrupted multi-document changes must be recoverable with accurate partial reporting.

AI receives bounded pinned existing-tag vocabulary within existing context limits and requests, may propose new tags, and must not create them automatically. Review distinguishes existing/proposed tags. No nested tags, colors, smart collections, migration, sharing or remote functionality is included.

## V0.4.1 — Read-only ENEX discovery

Inspect multiple selected exports without importing or changing the library. Report notes/dates/attributes, tags/associations, inert ENML, resource sizes/types/names, content classifications and malformed/unsupported/special content. Disable external entities/fetching and active rendering; use bounded streaming/spooled inspection and explicit limits. Preserve source files and keep personal results outside Git. Proposed migration preservation/mapping and focused evidence: [ENEXInspection.md](ENEXInspection.md). V0.4.1 did not include an engine; V0.4.2 adds the separately gated isolated service, with its V0.4.3 wizard described in MigrationStrategy.md.

## V0.4.3 — migration wizard and reconciliation

Provide native File → Import from Evernote with multiple files/export-directory selection, explicit existing/proposed notebook/group/tag mapping, counts/storage/warning/overlap review, confirmed isolated destination, progress/cancellation/resume, persisted plans and reconciliation/retry. Reports preserve source fingerprints/counts/verification/failures/unresolved status without note bodies or attachment bytes. Existing security, original integrity, unrelated metadata and no-AI/OCR protections remain. Implementation boundaries and evidence: [MigrationStrategy.md](MigrationStrategy.md). No production/full-library migration or V0.5 is authorized.

## V0.5.1 — Scanner & Capture

Provide native named monitored folders with persistent scoped access, enable/disable/pause/remove, Scan Now, capture/error history, optional existing OCR/AI suggestions and manual approval. Wait for stable complete PDFs, preserve sources by default, acknowledge only verified durable Inbox copies, prevent duplicate/recursive loops, and recover interrupted captures. Optional Processed moves follow verification without overwrite. Monitoring runs only while the app is open; no daemon/login item, native scanner drivers, ImageCaptureCore, iPhone capture or production iCloud is included. Evidence/limitations: [FolderCapture.md](FolderCapture.md).

### V0.5.2 — hardware processing corrections

Distinguish confidently blank pages from image-only/failed extraction; blank pages do not make extraction incomplete. Automatic AI may use available partial text only with explicit coverage warnings and preserved evidence/manual approval. Offer likely-orientation correction without modifying originals, configurable 200/300 DPI per folder within safety limits, and clear persisted reasons for skipped/failed automatic processing. Implementation/evidence: FolderCapture.md.

### V0.5.2 completion — native scanning and preparation

Provide explicit-selection ImageCaptureCore discovery, hardware-supported native scan controls and reusable private profiles, multipage Inbox capture, progress/cancel/errors, and retained monitored-folder fallback. Provide thumbnail page organization, rotation/reorder/confirmed removal, merge/split and preview before creating new Inbox derivatives. Preserve original archives/provenance and manual source metadata; use fresh document identities and analysis state. Implementation, accepted ScanSnap evidence and hardware limitations: [NativeCapturePreparation.md](NativeCapturePreparation.md). Stop before V0.5.3.

### V0.5.3 — iPhone/iPad capture

Reuse user-selected monitored folders for Files-app PDFs in iCloud Drive, including authorized shared folders. Request local downloads, wait for current/stable complete files and display pending/conflict/access status without marking unavailable placeholders failed or imported. Preserve source bytes, restart/duplicate protection, existing automatic OCR/AI and manual approval. Provide native AppKit Continuity Camera document capture where available, original multipage payload preservation, verified Inbox confirmation and a clear Files fallback. No separate capture database, daemon, iOS app or production iCloud library synchronization. Focused evidence and manual-only hardware/shared-account gates: [FolderCapture.md](FolderCapture.md).

## Accelerated Version 1 — Package 1 implemented for review

Use the document search field for local FTS5 matches across filenames, titles, tags, metadata, saved PDF extraction, available native PDF text layers (including migrated PDF attachments) and note content. Index updates reconcile changed record/catalog revisions; Library Tools → Rebuild Search Index regenerates the disposable cache. Index failure visibly falls back to filename/title filtering. Indexing never runs OCR, AI or migration; image-only PDFs need the existing extraction workflow for text coverage.

File/Library Tools → New Note creates a reviewable note. Native note display safely renders basic ENML text formatting/lists without HTML execution, remote resources or automatic links. Edit Note saves a new plain-text revision; original ENML/attachments and prior revisions remain retained, and approved/manual metadata is preserved. Existing advanced formatting is not carried into the edited plain-text version; full rich editing/history UI is Version 2. Attachment View/Open uses checksum-verified temporary copies; unsupported inline formats require explicit external opening. Unavailable source resources/warnings remain visible.

Validation: four essential synthetic tests passed for note history/original/manual-metadata/stale-save protection, incremental FTS fields/PDF text/rebuild/reopen, safe ENML/entity/active-content handling, and migrated-note/attachment integrity. Only the affected search test was repeated after adding native PDF fallback; the Debug build passed after compile corrections. No routine UI tests/screenshots, regression suites, OCR/AI comparisons or migration reruns. Package 1 UI acceptance remains unverified and assigned to Bill. Personal libraries were not opened/modified/migrated. Stop for review; Packages 2/3 are not implemented.

## Version 1 Package 2 — production storage and backup

Support explicit user-selected private/shared production libraries, persisted scoped access, delayed iCloud availability and non-destructive revision conflict handling. Keep indexes/device permissions local. Require verified independent versioned backups and restore into a new library; transfer test documents only through an explicit confirmed copy. Preserve original/provenance bytes and manual approval. Details and acceptance limits: [ProductionStorage.md](ProductionStorage.md).

## Version 1 Package 3 — release candidate

The existing migration wizard may target the active production library only after explicit destination selection and final mapping confirmation. Preserve source archives, immutable originals, reconciliation and restart checkpoints; no personal migration is performed by development. Release version 1.0.0 preserves bundle identity/entitlements/icon and installs independently of Xcode. Debug defaults/preferences and production access are isolated. Setup/update procedure: [Version1Setup.md](Version1Setup.md). Final acceptance and v1.0.0 tag remain gated.

Version 1 storage correction: production processing/drafts/checkpoints remain device-local; only explicit approval publishes verified complete packages to shared iCloud authority. Preserve local replay state, completeness-gated receiving views, approved-edit conflict checks and staging-aware backups. See ProductionStorage.md; legacy pending data requires explicit non-destructive local copy.

V1 requires safe read-only rich viewing of preserved ENML, supported formatting and verified embedded images, without reimport or source/revision changes. Disable JavaScript, network/active content and filesystem access; retain attachment controls/plain fallback. Rich editing remains V2.

V1 Trash: confirmed single/multiple document trashing, Restore, permanent deletion/Empty Trash; sidebar counts and exclusion from normal notebook/tag/search views; read-only attachments in Trash. Preserve bytes/assignments/history until purge, version lifecycle metadata and retain minimal anti-resurrection tombstones. Backups include recoverable Trash; prevent populated notebook/group deletion. No production deletion during development. Limits/acceptance: ProductionStorage.md.

V1 imported-note viewing: existing unedited single-PDF/image records default to native attachment preview, mixed notes retain Original Formatting with safe file-specific inline controls, and multiple attachments have a selector. Preserve current edited revisions, original attachments, checksums and note history; no reimport/metadata conversion. Missing or pending files remain distinct from unsupported inline formats.

## V2 Package 1 — Performance and Reliability

V1 UAT is accepted at 5141d4c; historical unperformed automated/native/cloud tests are not retroactively marked passed. Use a device-local, rebuildable SQLite projection for immediate cached notes, notebooks and counts; no complete metadata scan or content extraction on the startup path. Reconcile metadata incrementally in cooperative background batches, retain cached state during unavailable downloads, request/retry files, refresh after own imports/changes, and show meaningful sync/reload status. Preserve portable authority, original bytes, lifecycle tombstones, approval/drafts and optimistic revision/conflict checks. Cached state alone never grants write permission.

Validate with a synthetic 10,000-note library. Proposed targets: application display ≤1 s, indexed library ≤2 s, notebook switching ≤250 ms, typical indexed search ≤500 ms. Report actual measurements and distinguish library/API timings from native launch/render timings. Only Package 1 implementation is authorized; consolidated later packages: [V2Backlog.md](V2Backlog.md).

## V2 Package 2 — Simplified Library and Import

Use one active DocVault library, whole-folder iCloud sharing and Keep Downloaded guidance, without changing existing identities, locations or private/shared storage markers/permissions. Replace the visible wizard with ENEX selection, existing/new notebook and Import, retaining internal verified checkpoints/recovery. Allow explicit independent copies, deleted/Trash reimports, advisory duplicate/Skip/Restore choices and bulk decisions; retries remain idempotent and cannot erase deletion history. Preserve source dates, formatting, tags and attachments; no AI/OCR. Show truthful stage/count/title/progress/elapsed/ETA, withhold 100% during indexing/finalization/refresh, and finish with counts/attachments, Done/Import Another File and automatic destination selection. Existing data needs neither relocation nor reimport. Validation/UAT/limits: V2Backlog.md.

## V2 Package 4 — Unified Note Viewer and Editor

Package 3 was accepted by Bill at `e083aa0`; Package 4 implementation is retained; Package 5 is now directly authorized. Existing migrated notes display continuous safe ENML with inline verified images and lazily rendered PDF pages at their media positions, without reimport or source changes. Attachment-only notes open in the continuous editable note view, with writing space above and below the image/PDF; native viewers remain available through Attachments; file-specific selectors, verified export/open and Plain Text/original ENML access remain. No scripts, external resources, active PDF/HTML content or filesystem grants are added.

Rich editing appends immutable portable ENML revisions with supported native text styles, tables and explicit file insertion. Retain source ENML, original files, approved metadata, identity, history and optimistic conflict protection. Added files are bounded checksum-verified bytes in the revision; imported resources remain references to preserved originals. Metadata schema 3/body-reference schema 2 gates older clients for edited rich records. Complex source CSS can simplify when edited, with advance notice and original formatting retained. Applicable print/PDF export handles native PDFs and fully loaded text/image notes; mixed-PDF whole-note print/export remains disabled until complete composition is implemented. Portable JSON export includes verified current content/assets. Validation, limits and UAT: [V2Backlog.md](V2Backlog.md). No Packages 5–7 or production testing is authorized.


## V2 Package 5 — Search and Background OCR

Reuse local FTS5 for native PDF text, supported preserved Evernote recognition and interruptible background OCR of existing PDF/image attachments without reimport. Keep page checkpoints bound to library/root, checksums and engine/configuration in device-local derived storage, with progress, pause/resume, retry and delayed-download status. Preserve originals, note metadata/revisions and AI checkpoints. Search reflects completed usable pages only; incomplete coverage remains explicit. Support created/edited/imported/document-date/title sorting and library/notebook-specific sort/display preferences. No background daemon or searchable-PDF generation.


## V2 candidate — same-appearance inline editing

Bill requires the note to retain its displayed layout when editing begins, and approved isolated DocVault-owned editing code. Edit the existing sanitized WebKit DOM directly at the click/caret; imported scripts remain blocked, as do external resources, navigation and unauthorized file access. Preserve safe styles and verified media references when serializing ENML. Retain local drafts atomically; flush before navigation/library switch/quit and use existing expected-revision saves. No separate Edit Note button; Command-E focuses note text, Command-S saves. Header actions use a native right-click menu and retain native menu access. Unsupported active/unknown content stays read-only. Former V2 Packages 6–7 move to V3. No production deployment or compatibility acceptance is implied.


V2 attachment-note interaction refinement: Bill prefers the ordinary note view to expose text entry directly above/below images and PDFs, without a mode switch or Add Note Text action. Apply to existing imported notes without reimport. Preserve protected attachment previews, original bytes/provenance and document-scoped drafts/revision-safe Save. Standalone PDF documents retain their native viewer and controls, with editable commentary above and below the PDF.


Directly imported PDF commentary is stored in the existing immutable note-revision body, separate from the original PDF. Provide immediately editable plain-text areas above and below the native PDF viewer; reuse local draft recovery and expected-revision Save. Do not duplicate, relocate, rename or change the PDF bytes, manual filing metadata or PDF extraction/analysis checkpoints merely to add commentary. Commentary participates in local text search. Unsupported commentary formats fail closed rather than being silently converted.
