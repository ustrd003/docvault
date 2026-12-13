# Changelog

## V2 isolated blank-library installation

- Separate normal V2 startup preferences/library fallback and AppKit layout keys from V1; never inherit V1’s production bookmark.
- Release build3 installed and normal zero-note launch verified. New empty iCloud library created/selected; normal restart and zero notes verified. No existing library was accessed or imported.

## V2 local Release staging

- Refined the Document Vault icon for Dock readability and regenerated all macOS sizes.
- Staged a signed local Release candidate, isolated Release UAT launcher and explicit-source installer option; installed V1/production untouched.
- Targeted Release import/edit/search/integrity/backup checks passed; fresh-search latency remains a manual acceptance item.

## V2 direct-PDF commentary

- Add editable text above and below directly imported PDFs while retaining native PDF controls and immutable original files.
- Reuse local drafts, revision-safe Save, note history and local search. Focused integrity test, Debug build and native save/reopen check passed.

## V2 attachment-note writing space

- Open image/PDF attachment notes in the editable note view with space above and below; remove the mode-switch/Add Note Text step.
- Keep full attachment previews available through Attachments. Focused image/PDF test, Debug build and native image text/save/reopen checks passed.

## V2 editor isolation follow-up

- Scope editor state to document identity and bind local drafts to library/document UUIDs; preserve unverified older drafts for recovery.
- Add text around PDF-only Evernote notes while retaining native PDF access and original attachments. Focused tests/native switching and save/reopen checks passed; production untouched.

## V2 review candidate — inline editing and visible controls

- Same-renderer click-to-caret editing, isolated app-owned code, atomic local drafts and revision-checked Save; native keyboard focus/save access.
- Corrected the nested inspector boundary that obscured controls/first content; note-header actions now use a native context menu.
- Synthetic focused recovery/security/import/backup checks and native save/reopen/search/background pause checks passed. Former Packages 6–7 deferred to V3; production remains untouched.

## V2 Package 5 — Search and Background OCR

- Local resumable page OCR/recognition/native-text search with checksum-bound reuse, pause/retry/download status and unchanged authoritative documents.
- Created/edited/title/date sorting and notebook-specific view preferences; explicit solid note controls. Focused tests and Debug build passed; native visual UAT remains blocked by unavailable window automation.

## V2 Package 4 — Unified Note Viewer and Editor

- Continuous offline mixed-content notes with lazy inline PDF pages, native single-attachment viewing and verified file controls.
- Native rich editing appends checksum-protected ENML/asset revisions, preserving originals, metadata/history and conflict guards; older clients reject the new record format.
- Applicable print/PDF and portable JSON export; fixed Command-N. Complex editing fidelity and native image-picker/print acceptance remain limited; details in V2Backlog.md.

## V2 Package 3 — Workspace Redesign

- Approved lighter icon; notebook plus/top-level organization, lazy cached preview cards, breadcrumbs, pane controls, native menus and context-sensitive note actions.
- Avoid republishing unchanged library snapshots and rebuilding unchanged note text; throttle synchronization progress and retain PDF documents during thumbnail rendering.
- Existing viewers, import copies, metadata, originals and installed V1 preserved. Future context actions remain disabled; Package 4 not begun.

## V2 Package 2 — Simplified Library and Import

- Present one active DocVault library with location/sync/backup controls and Keep Downloaded guidance, preserving existing storage markers, sharing and identity. Replace the visible ENEX wizard with file/notebook/Import and a concise completion summary.
- New intentional import sessions create independent UUIDs; retries and legacy recovery retain their IDs and deletion/conflict safeguards. Offer bulk Import Anyway/Skip/Restore, permit duplicate PDFs/titles/filenames and distinct capture inputs, and preserve filesystem-event idempotency.
- Preserve original dates (including read-time compatibility for older imports), formatting/tags/resources, truthful progress/cancellation/indexing status and automatic workspace/destination refresh. No AI/OCR, production migration or Package 3 changes.
- Five focused synthetic cases passed, including duplicate/deleted copies, interruption/index failure, legacy/data compatibility and the two-note UAT fixture. Debug build/signature verified; installed V1 untouched. UAT and known limits: docs/V2Backlog.md.

## V2 Package 1 — Performance and Reliability

- Close V1 UAT at 5141d4c / local v1-uat-complete tag; establish codex/v2-package1 and consolidated V2Backlog. Preserve the installed V1 app and production data/configuration.
- Extend local SQLite FTS with rebuildable checksum-validated records/catalog/count projections. Cache-first startup, cooperative signature-based reconciliation and changed-content indexing, retained offline rows, download retries and explicit synchronization/reload progress. Preserve revision baselines, tombstones, original verification and draft-safe own-import refresh.
- Isolate V2 Debug preferences/default library. Three targeted safety tests and the valid synthetic 10,000-note before/after scenario passed. Cached open 0.73 s versus 55.72 s; search 46 ms; unchanged reconciliation 6.79 s. Initial background population 69.66 s; native/cloud targets unverified. Debug application build passed; installed V1 unchanged. Details/UAT: docs/V2Backlog.md.

## Refresh the library after migration

- Explicitly refresh the current library workspace after successful or partially failed production migration. Own publications intentionally do not trigger remote-change polling, so that poll alone could leave notebook lists/counts stale. Reuse draft-preserving refresh and guard destination identity.
- One focused synthetic bulk-reimport test passed: report, snapshot, notebook/search counts, published files/attachments and restart agree even when external-change polling returns false. Release build and guarded installation/signature verification passed. No production access or AI/OCR.

## Migration working-metadata revision identity

- Reproduced the reported shared-library reimport conflict: different document UUIDs were journaled at the same reusable migration work path. Track validated migration metadata by document UUID; interpret legacy receipts without deleting or rewriting them. Same-document branches remain protected.
- Retire only verified moved work-file baselines and reuse the durable prepared proposal on retry. Two focused synthetic shared-library/legacy-recovery/integrity/conflict tests, one Release build and guarded install/signature verification passed. No production data or AI/OCR.

## Explicit Evernote deleted-note recovery

- Distinguish recoverable Trash from permanently deleted notes in migration review/reconciliation. Confirm Restore or Reimport Previously Deleted Notes for all eligible notes in a plan, with affected-document counts.
- Restore verifies retained content/attachments and preserves assignments. Reimport pins a new UUID to the deletion revision, reconstructs verified source staging, retains tombstones, and survives interruption without active duplicates. Automatic retries remain blocked; explicit skips remain skipped in reports.
- Three focused synthetic tests passed, including new-plan persistence, stale decisions, integrity/search and interrupted publication; the affected overlapping-export case also passed. Single Release build and guarded install/signature verification passed. No production data or AI/OCR.

## Imported-note attachment viewing

- Default unedited attachment-only PDF/image notes to the native preview; keep mixed notes in Original Formatting and edited notes on their current revision. Add an attachment selector and file-specific inline controls through opaque resource tokens.
- Preserve checksum-verified copies, original formatting/plain text/attachment access, missing/download/unsupported distinctions and offline rendering restrictions. Two focused synthetic tests, one Release build and verified guarded installation passed; native interaction and live iCloud availability remain manual acceptance.

## V1 Trash and document deletion

- Add confirmed multi-document Move to Trash (context/Document menu, Command-Delete), Trash sidebar/count, read-only viewing, Restore, permanent deletion and Empty Trash. Allow only empty notebook/group deletion.
- Keep recoverable payloads/history until purge. Versioned lifecycle catalogs, immutable revision evidence and device high-water state block stale sync/migration resurrection; permanent deletion journals a tombstone before removing owned copies.
- Focused synthetic Trash/restore/search/count/backup, conflict, purge-interruption and migration-retry tests passed. Final Release and verified installation completed; legacy Trash restore revisions remain protected. No production documents or AI/OCR used.

## Original Formatting layout refinement

- Preserve safe list-style shorthand/priority and logical indentation; add marker spacing defaults while respecting source none/inside/outside settings.
- Keep verified image proportions during responsive scaling, honoring width and height-only sizing where practical. Preserve additional safe border variants, rounded corners, shadows and divider attributes.
- Extended the existing synthetic recipe and security tests; both passed, including actual WebKit normal/narrow layout checks. One Release build and verified installation passed. No production data, AI/OCR or full regressions.

## Installer rollback and application registration

- Keep only the canonical app in Applications; store one verified previous app as a ZIP outside Applications, stage replacements privately and preserve rollback on installation failure.
- Skip unchanged installations; add explicit verified legacy-backup cleanup and unregister build/retained temporary app paths during installation. Verified archive integrity, installer syntax/no-op, canonical bundle identity/content/signature, targeted registration and isolated launch. No application rebuild or library/settings changes.

## V1 rich migrated-note viewing

- Add sanitized offline WebKit preview of original ENML with safe formatting/tables/columns and verified in-position raster images; preserve plain-text revisions, attachment controls and originals.
- Focused sanitizer and synthetic recipe/native-WebKit integrity tests, one Release build and verified installation passed. Advanced rich editing remains V2.

## Automatic capture review synchronization

- Track the editor’s loaded draft baseline separately from refreshed list metadata; update clean inspectors with completed capture/AI results without inventing draft edits.
- Retain genuine edits during processing and allow revision rebasing only when the manual-draft basis/source remain unchanged. Competing drafts and approval/publication safeguards remain protected.
- Two deterministic tests passed for the stale-revision reproduction, local-only persistence and edit/conflict preservation; one Release build and verified installation passed. No AI/OCR reruns; native automatic-capture acceptance remains manual.

## V1 document drag mitigation

- Disable document drag sources, notebook document-drop handlers and drag highlighting following a reported drag/activation hang. Preserve notebook/group dragging and right-click Move to Notebook. Defect deferred to V2; one Release build and verified installation completed. No root-cause investigation or unrelated tests.

## Publication warning and notebook usability

- Classify retained local transactions using verified completion markers and published package integrity; keep incomplete/unverifiable warnings and all retained files.
- Place New Notebook directly after New Notebook Group; add saved-document context-menu and multi-selection notebook drag moves with valid-target highlighting and revision-pinned conflict protection.
- Two focused deterministic tests and one Release build passed; installed bundle/signature verified. No AI/OCR/regression reruns. Native menu/drag interaction remains manual acceptance.

## Local processing and approval-only iCloud publication

- Keep production captures, drafts and OCR/AI checkpoints in durable device-local staging; preserve iCloud/shared authority for approved documents.
- Publish immutable payloads with checksum completeness manifests and final metadata; retain local sources/transactions for verified, idempotent recovery. Gate receiving-device visibility on complete verified content.
- Include this device’s staging in backups; provide explicit legacy Inbox copy recovery without changing the cloud source. New approvals use library schema 5 and metadata schema 2; older records remain readable.
- Three focused deterministic integrity tests passed; no AI/OCR, personal-library access or full regressions.

## Production metadata ancestor-conflict recovery

- Add explicit review/confirmation for resolving iCloud metadata conflict versions only when exact payload hashes and revision identities prove they are strictly older ancestors in an unbranched receipt chain.
- Preserve verified private copies, original NSFileVersion copies, receipts and drafts; refuse competing or uncertain histories. No automatic production recovery or AI requests.
- Two focused synthetic proof tests passed. Live conflict resolution remains for manual acceptance.

## 1.0.0-rc.2 — production analysis recovery

- Withdraw only this Mac’s unpublished revision receipt after a failed coordinated metadata write, retaining its payload privately; prevent false branch conflicts during failure recovery.
- Distinguish local checkpoints/upload status from external metadata changes, retain recoverable failure state, bound expanded warnings and expose content-free error domain/code.
- Two deterministic synthetic regressions cover Deep Analysis/polling and injected checkpoint failure/retry with source/draft preservation. The initiating real iCloud/model error remains unconfirmed; no personal library or actual AI requests used.

## 1.0.0-rc.1 — Package 3

- Enable explicitly confirmed production Evernote wizard destinations with durable resume/reconciliation, coordinated plan reads and preserved schema-4 identity.
- Set version 1.0.0 (build 1); add repeatable local Release installation and concise setup instructions. Isolate Debug library/preferences and block production opening.
- Essential synthetic production migration safety test, Release build, local signature verification and isolated installed-app launch passed. No personal migration. Manual production acceptance precedes the final v1.0.0 tag; deferred features remain Version 2.

## Accelerated Version 1 — Package 2

- Add explicit private/shared production library selection, persistent scoped access, device-local indexes/capture state, coordinated revisions and conflict warnings.
- Add verified versioned backups, separate-library restore and explicit whole-test-library transfer. Preserve originals and recover interrupted local work.
- Focused synthetic storage tests and Debug build; actual iCloud, separate Apple IDs, NAS and Settings interaction remain manual. See docs/ProductionStorage.md.

## Accelerated Version 1 — Package 1

- Add local incremental/rebuildable SQLite FTS5 search across filenames, titles, tags, metadata, extracted/native PDF text and note content.
- Add passive native ENML formatting, basic note creation/plain-text revision editing, and verified attachment copies for viewing/opening; originals and approved metadata remain unchanged.
- Four essential tests and Debug build passed. Routine UI acceptance is manual; no accepted capture/OCR/AI/migration suites repeated. Production storage/migration/release remain gated.


## V0.5.3 — iPhone and iPad Document Capture

- Reuse monitored folders for iCloud/authorized shared-folder inputs; wait for current downloads/synchronization, request hydration and preserve stable/checksummed capture and duplicate recovery.
- Add native Continuity Camera Scan Documents integration with a Files fallback, private original-byte reception and verified Inbox preparation.
- Add Settings setup/status guidance. Live iCloud/shared-account and actual iPhone scanning remain manual checks. Evidence/limits: docs/FolderCapture.md.


## V0.5.2 — Native scanning and PDF preparation

- Accept user-supplied ScanSnap end-to-end evidence; retain advisory orientation hints.
- Add explicit-selection ImageCaptureCore discovery, native controls/cancellation and private reusable profiles; monitored folders remain available.
- Add thumbnail rotation/reorder/removal, merge/split previews and new Inbox derivatives with verified original-source archives/provenance and fresh analysis state.
- Focused evidence and hardware limitations: docs/NativeCapturePreparation.md. Stop before V0.5.3.

## V0.5.2 — ScanSnap capture processing corrections

- Permit automatic suggestions from usable partial text with explicit coverage; retain manual approval and validation.
- Distinguish blank, image-only and failed OCR pages; detect likely orientation and offer preview rotation/separate corrected export.
- Add per-folder 200/300 DPI and persistent processing diagnostics. Evidence and remaining validation: docs/FolderCapture.md.


## V0.5.1 — Universal Scanner Integration and Monitored Folders

- Accept V0.4.3/close V0.4 at 4ea9ba6; add native Scanner & Capture Settings with named scoped folders, enable/pause/remove, Scan Now and persistent capture/error history.
- Reuse Inbox duplicate/integrity checks with stable complete-PDF detection, durable UUID capture intents, safe retry/restart and optional verified Processed moves. Sources stay untouched by default.
- Queue optional existing OCR/AI processing after capture; preserve manual approval, original bytes and review safeguards. No daemon/login item or hardware driver.
- Six focused synthetic tests and Debug build passed. Native isolated capture/bookmark restart checked; one unapproved PDF/source checksum and all 91 existing-library files verified, with one screenshot. Hardware and actual inference/OCR remain unverified; see FolderCapture.md.

## V0.4.3 — Evernote Migration Wizard and Reconciliation

- Accept V0.4.2 at ae19021; add File → Import from Evernote with five native steps, multiple-file/directory selection, explicit notebook/group proposals and tag mapping, review and destination confirmation.
- Reuse inspection/full-source preparation and migration checkpoints; persist private plans, resume interrupted work, expose progress/cancellation, retry unpublished failures and require explicit overlap decisions.
- Add portable fingerprint/count/attachment-verification reconciliation reports with native save dialogs and Git/library-folder export guards.
- Four focused tests and final Debug build passed. Separate-profile synthetic native walkthrough imported one note/attachment and exported a report; one screenshot captured. Sources and existing library remained unchanged; prior real-sample evidence reused. No production/full-library migration or V0.5.

## V0.4.2 — Evernote Migration Engine

- Accept V0.4.1 at 811220f; add an isolated-test-only migration service with verified per-export archives, complete ENML/source metadata and safe decoded attachment paths.
- Preserve source identities, titles, timestamps, tags, URLs, dimensions and unknown metadata; add portable typed provenance and read-only migrated-record placeholders without AI/OCR or automatic naming/classification.
- Add explicit notebook/group/tag mapping, overlap review, stable UUIDs, durable staged publication/checkpoints, cancellation/resume, persistent skip decisions and accurate reconciliation.
- Six focused synthetic tests passed; two affected tests and final Debug build passed after recovery refinements. One authorized private sample migration and independent integrity comparison completed. Detailed limits and validation are in MigrationStrategy.md; no wizard or production migration.

## V0.4.1 — ENML compatibility refinement

- Normalize declaration padding only in transient parser input, retaining exact original ENML and all XML security protections. Add a minimal synthetic regression fixture.
- Verify ENML attachment references against incrementally decoded MD5 hashes, allowing repeated references; replace misleading partial-parse count warnings with explicit validation status.
- Add locale-aware dates with original timestamps in details, “No tags”, and an export-wide note/resource warning summary.
- Six focused synthetic tests passed across the targeted run/retry; one Debug build succeeded. One private actual-export inspection and source-integrity verification completed. Remaining limitations are recorded in ENEXInspection.md; no migration engine or unrelated validation.

## V0.4.1 — ENEX Discovery and Inspection

- Add read-only streaming ENEX inspection and a native File-menu workspace with paged notes, inert ENML, tags, resource sizes/classifications and migration warnings. No library writes, resource fetching, OCR or AI.
- Reject unsafe entities, report unsupported/truncated content, and keep inspection state private and temporary. Document proposed migration mapping and limits in ENEXInspection.md; engine remains deferred.
- Three focused synthetic tests and final Debug build passed; isolated native check and one screenshot captured. Source and 89 existing library files remained unchanged. Prior incomplete validation retained.

## Official application icon

- Adopt supplied DocVault-AppIcon.png, retaining the unchanged 1024 × 1024 transparent master for future iOS/iPadOS assets. Generate all ten macOS AppIcon size/scale slots without cropping or artwork changes.
- Add Assets.xcassets to the application resources and select AppIcon for Debug/Release. No previous catalog/placeholder assets existed.
- One Debug build passed; compiled AppIcon.icns and bundle icon declaration verified, with a brief Finder Get Info visual check. Dock/application-switcher and Launchpad were not separately exercised. No regression tests or application behavior changes.

## V0.3.2 — Advanced Tag Management

- Accept V0.3.1 at eec2420; add stable tag catalog, exact-spelling migration, management, chip autocomplete, Any/All sidebar filtering and explicit bulk assignment/removal.
- Journal tag-only metadata changes for interrupted-operation recovery; preserve originals/history and pin bounded existing-tag AI context without a new request stage.
- Debug build and five focused tests passed. Isolated native creation/confirmed rename checked; one screenshot and remaining limitations recorded in UI-Design.md. No broad validation reruns.

## V0.3.1 — Notebook Groups and Hierarchy

- Close accepted V0.2 at fa0db35, retaining prior incomplete UI/accessibility findings.
- Add nested Notebook Groups, catalog-only moves, drag/drop and context alternatives, counts/filtering, remembered expansion, alphabetical/manual order and safe empty-group deletion.
- Upgrade the existing catalog conservatively; preserve notebook/document identity and integrity. Supply hierarchy-qualified AI notebook context without changing naming instructions or adding requests.
- Debug build and four focused tests passed; brief isolated native check and one screenshot recorded in UI-Design.md. No full suites or AI/OCR/audit/benchmark reruns.

## V0.2 Increment 5 — AI Instruction History and Portability

- Add revision browsing/category comparison, confirmed restoration, native JSON export with optional history, and validated import preview/confirmation.
- Preserve unsaved edits and immutable archives; reassign imported identities and publish a new local revision atomically. No document or analysis mutations.
- Debug build and four targeted tests passed; isolated native restoration/draft retention and one screenshot verified. Prior incomplete UI/accessibility findings remain retained; see AIConfiguration.md.

## V0.2 Increment 4 — AI Prompt Testing and Comparison

- Add native read-only trials for existing/external PDFs with factory/saved/unsaved instructions, Quick/Deep, cancellation and independent retained side-by-side results.
- Reuse compatible extraction in memory; pin configuration/catalog context and preserve source integrity without writes to library records or saved instructions.
- Focused validation and limitations are recorded in docs/AIConfiguration.md. Increment 3 incomplete checks remain retained.

## V0.2 Increment 3 — in validation

- Add native eight-capability AI Configuration editing, private versioned JSON/immutable revisions, atomic publication and explicit default restoration.
- Keep accepted factory naming; separate custom advisory composition from protected schemas/evidence/budgets/integrity/approval. Pin configuration provenance and conservatively reject incompatible checkpoints.
- Add deterministic persistence/integration tests and five-fixture on-device comparison harness. Existing native regressions passed; the new Settings end-to-end check and dark/error/restore captures remain incomplete after automation problems. Further retries stopped under Bill’s cost constraint; see docs/V02Increment3.md.

## V0.2 Increment 2 — Basic Notebook Management

- Added versioned portable notebook records/catalog with stable UUIDs, timestamps, revision ancestry and notebook history; conservative atomic legacy-manifest migration preserves source metadata and unresolved references.
- Added native File/sidebar/review creation, context renaming, Unicode/duplicate validation, alphabetical navigation, metadata-only counts and per-library destination persistence.
- Added explicit single approved-document notebook movement with revision/provenance, preserving filenames, original bytes, other approved metadata and review drafts.
- Integrated actual catalog context into bounded AI counting/generation, unique name-to-UUID resolution and checkpoint compatibility; no AI creation or built-in filename instruction changes.
- Added targeted Core/service/native tests and a 5,000-document/100-notebook measurement harness. Validation: 114 package tests, 11 native UI methods (including observational six-state auditing) and 13 presentation checks passed. Metadata benchmark measured 5,000 documents/100 notebooks; existing interactive-library integrity matched 87 files. Completion evidence, actual screenshots, remaining accessibility findings and scope limits: docs/V02Increment2.md.
- No production-library migration executed by development, remote push, network/cloud/NAS setup, notebook deletion/stacks/bulk moves or editable AI instructions.

## V0.2 Increment 1 — focused visual/usability refinement

- Prioritized review fields and grouped secondary inspector information into six disclosures; retained fixed approval/cancellation and read-only saved presentation.
- Added editable wrapping tags with keyboard/mouse actions, persisted Detailed/Compact display and display-only extension visibility.
- Added locale-aware partial-date presentation, descriptive toolbar labels and Cancelled recovery help; strengthened semantic heading/caption colors.
- Added targeted presentation/native regression coverage and expanded raw light/dark accessibility observations. Validation: 101 package tests, 9 native UI methods (including six-state audit recording), 13 presentation checks and two targeted visual/preferences follow-ups passed. Actual screenshots, unresolved contrast observations and unverified accessibility checks: docs/V02Increment1Refinement.md.
- Preserved processing/storage/approval architecture, built-in AI instructions and future remote-access planning. No Increment 2 work or push.

## Documentation — permanent future remote-access architecture

- Recorded future native Mac/iPhone/iPad and read-only web clients, separate authorized users/Apple IDs and secure off-home-network access.
- Retained iCloud-primary portable authority, independent/offline Mac operation and rebuildable local/NAS indexes.
- Planned DS923+ Docker replica/API/search/web/independent backups, a Mac iCloud publisher and preferred Tailscale versus authenticated HTTPS alternatives.
- Added API/index/cache permission boundaries, sync/conflict/delete/restore requirements, compatibility review and unperformed feasibility gates.
- Documentation only: no source, schemas, dependencies, infrastructure, exposure or V0.2 approval-scope changes.

## V0.2 Increment 1 — native workspace

- Added native library navigation, filename-first list with metadata filtering/sorting and lazy bounded PDF thumbnail caching.
- Added PDF page/zoom/fit controls, native resizable metadata inspector, fixed approval actions and readable saved-document details.
- Preserved extraction, OCR, Quick/Deep analysis, manual review, cancellation/recovery and diagnostic tools; added explicit refinement/cancellation progress.
- Added native Settings with functional workspace/appearance/library controls and clearly planned future sections.
- Added a separate five-document fictional demonstration library without a reset operation.
- Existing notebooks remain read-only; built-in AI naming and future AI Configuration scope remain unchanged. Validation: 101 package tests, seven functional native UI tests and audit recording; actual screenshots and remaining acceptance checks: docs/V02Increment1.md.

## Documentation — V0.1 closeout and V0.2 design proposal

- Recorded user acceptance of 367cc1d and froze further built-in naming refinement.
- Added permanent native AI Configuration requirements with eight editors, protected policy, portable revisions, context/provenance/checkpoint compatibility and privacy boundaries.
- Planned basic editing/default restore before local testing/comparison, history/rollback/import/export and future advanced preferences.
- Recorded selected collapsible inspector and basic notebook create/rename design, with an approval-gated staged V0.2 plan and illustrative wireframes.
- Kept unrecorded interactive checks unverified; no application source changes or Settings implementation.

## V0.1 descriptive filename acceptance — accepted at 367cc1d

- Strengthened flexible AI naming to identify actual subject/product/model, document purpose, issuer and appropriate source dates/periods.
- Highlight bounded untrusted source cues and prioritize the filename guide; focused refinement copies naming facts before suggesting complete alternatives. Retain normalized metadata formats.
- Added source-based filename quality checks, better later-chunk selection, relevant Quick page ranking and one optional budgeted naming refinement.
- Added a narrow disputed-date omission safeguard and explicit document-date fallback without inventing billing periods.
- Added persisted refinement provenance, request/time accounting, cancellation/reuse and source evidence; retained manual/approved filenames and original bytes.
- Added 21 fictional naming evaluation documents and actual before/after semantic comparison tooling; no fixed naming templates, dependencies or cloud AI.
- V0.2 interface development remains gated on user review and local acceptance retesting.

## Bounded long-document processing

- Added default Quick and optional Deep page-aware on-device analysis, dynamic context budgeting and lossless oversized-page slicing.
- Added persistent coverage/provenance, immutable request checkpoints, retry/restart reuse and deterministic evidence-linked conflict handling.
- Preserved manual drafts and older analysis extraction bases through approval; retained native/OCR/manual workflows and schema compatibility.
- Added cleanup preview audits with conservative protection and no deletion API.
- Added nine fictional PDF fixtures, deterministic recovery/coverage/retention tests, actual AI benchmarks and instrumented cold/warm Vision probes.
- Extended existing native controls with modes, coverage, analysis progress, sections/conflicts/provenance and cleanup diagnostics. No production interface or storage changes.

## OCR and extraction quality

- Added per-page native quality checks and selective local Vision OCR, with Automatic/Existing Text Only/Force OCR and English/French settings.
- Added bounded page rendering, geometry-based orientation/order, overlapping OCR strips and actual recognition-confidence diagnostics.
- Added progress/cancellation, immutable per-page checkpoints, cache validation and schema v1-compatible artifact v2 persistence.
- Preserved review drafts and approved metadata; added saved-PDF derivative re-extraction, explicit partial-AI consent and bounded page context plans.
- Added repeatable fictional fixtures, actual Vision integration tests, native mode/rerun coverage and measured OCR/end-to-end benchmarks.
- Originals remain byte-identical; searchable PDF generation and production storage remain deferred.

## Persistent Inbox and local test library

- Added schema v1 document metadata with original provenance, optional dates/amounts, revisions and separate suggested/review-draft/approved fields.
- Added durable staging, exact-duplicate choices, processing recovery, retries, cancellation/restoration and manual filing.
- Added verified approval transactions, safe names, UUID collision isolation and saved-document reopening.
- Added minimal native Inbox/Saved UI with PDF preview and persisted review drafts; retained PDF Diagnostic tab.
- Recorded AI-independent naming: no mandatory templates, examples illustrative, editable safe extension-preserving names, no invented details, migration titles preserved.
- Reproduced the earlier evidence issue as whitespace differences; added explicit normalized/unverified statuses and recovery-time revalidation.
- Added synthetic integrity, recovery, schema, duplicate, evidence and native workflow tests.

## Read-only PDF AI diagnostic

- Added user-selected read-only PDF access and page-aware PDFKit extraction.
- Generalized the on-device diagnostic to selected PDFs with visible input/evidence validation.
- AI chooses descriptive filenames without a fixed naming convention; removed exact-pattern checks.
- Added synthetic PDF extraction and naming regression tests, plus native picker UI coverage.
- Kept supplied bill and raw analysis outside Git; no OCR, persistent import or filing implemented.

## Sprint 1 Steps 1–3

- Established requirements, architecture decisions, environment record and backlog.
- Added a native SwiftUI bootstrap, local Swift package and baseline tests.
- Added explicit on-device model availability detection and synthetic structured-generation diagnostics.
- Production import, OCR, filing, search and synchronization are not implemented.
