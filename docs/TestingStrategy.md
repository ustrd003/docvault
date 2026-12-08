# Testing strategy

Swift Testing covers Core and Services; XCTest covers macOS UI. Baseline unit tests reject traversal/control filenames, unknown notebook, malformed period, absent/mismatched evidence and excessive output. Verify valid synthetic metadata and JSON round-trip. Service tests exercise deterministic status mapping and fixture grounding without requiring a model. Live AI is an explicit diagnostic, not a nondeterministic mandatory unit test.

Integration tests later cover text/scanned/mixed PDFs, corrupt/password-protected input, page evidence, source/copy hashes, interrupted saves and Inbox recovery. UI tests now launch the app and inspect diagnostic controls without depending on model readiness; later exercise all 12 import-to-reopen acceptance criteria. No approval/saving behavior is claimed now.

AI evaluation separates structural validation from field grounding. Record actual output and duration; missing fields or errors remain visible. No exact-summary assertion. Manual native-app smoke checks include availability, refresh, inference, editable fields, failure recovery, light/dark, keyboard and VoiceOver.

Before production: malicious XML/HTML/path fixtures, full-index rebuild, >5,000-note performance, resumable migration reconciliation, two-account/offline iCloud conflicts, placeholder handling and independent backup restore. Set measured performance budgets rather than inventing targets. Actual commands/results/limitations belong in Validation.md.

## Read-only PDF diagnostic follow-up

Additional Core tests: free descriptive naming, arbitrary-document validation independent of synthetic truth, empty/oversized/bad-context rejection. Services integration tests generate fictional PDFs to check page order/text, byte preservation, blank-page reporting, corrupt-file rejection and page limits. UI test opens/cancels the native picker, selects a generated fictional PDF and verifies extraction status. Live user-document inference runs only locally with raw output ignored; record aggregate availability/timing/check counts and byte integrity, not document content. See PDFDiagnostic.md.

## Persistent Inbox milestone

Core tests cover complete schema round-trip, future version rejection, original/suggested/approved separation, real calendar precision, decimal amounts, filename sanitation/Unicode/byte limits, collisions and exact/normalized/unverified/missing evidence. Services tests use only temporary synthetic libraries: hash vector, duplicate choices, same-name distinct documents, original integrity, durable Inbox/drafts, unavailable/failed AI, reanalysis, manual approval, saved reopen, processing interruption, before/after-publication fault injection, incomplete transactions, corrupt bytes, invalid schema, cancellation/restore, stale result/revision rejection and unsafe path/symlink/writer-lock rejection. Derived-text corruption must remove cached evidence verification while retaining original access.

Native tests retain diagnostic picker/extraction coverage and add import → edit → manual approval → process termination/relaunch → saved reopen with unchanged source bytes. They use separate UUID test roots, not the default interactive test library. Live model generation remains an explicit synthetic diagnostic rather than a nondeterministic unit-test prerequisite. Fault injection tests simulate process interruptions, not sudden power loss or iCloud behavior. Actual final runs belong in PersistentInboxMilestone.md.

## OCR milestone verification

Deterministic tests cover weak/nonempty layer heuristics, mode decisions through a recognizer double, page ordering, serialized v2/legacy v1 artifacts, source/configuration/engine cache keys, explicit missing-page text, OCR evidence provenance, partial-analysis consent, bounded long-document behavior, checkpoint restart, saved-PDF derivative updates and draft preservation. Original PDF hashes are checked throughout.

Actual Vision tests use committed generated fictional PDFs: image-only bills, mixed native/scanned pages, 90/180/270-degree rotations, 55-DPI receipt, blank page, damaged and misleading layers, French/English language selections and a 24-page mixed document. Recognition is assessed against known terms and ordering without exact whitespace/formatting comparisons. Term recognition is a small fixture check, not a general OCR accuracy score. Injected failures and actual Vision-request cancellation are separately tested; zero-page files are rejected by this SDK as unreadable before page inspection.

Native UI tests retain both previous regressions and add Auto OCR → Existing Text Only re-extraction while preserving a manually edited filename. Window-only screenshots and fixtures are visually inspected. The CLI synthetic benchmark records actual transcripts, native/render-OCR/total durations, process resident high-water usage, and an explicit scripted import/extract/local-AI/approve/save/reopen flow. Benchmark runs are separate from the UI suite; report first-use and warm results, not unsupported averages/throughput claims. See OCRMilestone.md and docs/validation/OCRBenchmark.json.


## Long-document validation

`LongDocumentTests.swift` exercises budget rejection, contiguous chunk text/page references, Quick end-page selection/expansion, Deep coverage with failed extraction, failed AI requests, evidence matching and contradictions, cancellation/resume, actual disk reopen, draft preservation, approved older AI-basis retention and non-destructive cleanup. Legacy metadata/extraction/provider regressions continue to run. PDF extraction's explicit excessive-page test now checks 257 rather than 33 pages.

`TestFixtures/Analysis/Generate.swift` produces nine marked fictional PDFs without dependencies. Actual on-device integration: `docvault-ai-diagnostic --analysis-benchmark TestFixtures/Analysis/Generated`. The recovery benchmark uses `--analysis-recovery-benchmark` with that directory and retains its newly created synthetic root for inspection. `--ocr-startup-probe TestFixtures/OCR/Generated [--prepare]` separates supported-language discovery, PDF rendering, request/handler construction, recognition and optional preparation; no launch preparation is enabled.

Native XCTest covers diagnostic extraction, manual approval/reopen and OCR reruns. The OCR workflow additionally switches to Deep Analysis, waits for visible coverage and verifies the existing edited filename survives. Picker synchronization waits for the native sheet before navigation. Screenshots capture only the app window. Record transient failures and rerun after fixing the specific cause; never count a launched process as a completed pass. Aggregate actual results and limitations in LongDocumentMilestone.md; raw synthetic transcripts and logs remain ignored under .local/.


## V0.1 filename acceptance evaluation

`TestFixtures/Naming/fixtures.json` contains 21 fictional extracted-page documents generated by Generate.py. Run the actual on-device CLI with `--naming-evaluation` before and after prompt changes. Evaluate.py requires identical source pages and complete runs, then checks alternative semantic anchor groups, meaningful date roles, unsupported years, private identifiers and disputed dates. It also verifies distinct names for consecutive utility months and same-merchant purchases. No exact filename is required. Review every suggestion against its source; these are naming tests, not new PDF-layout/OCR accuracy measurements.

FilenameQualityTests covers specific products/models, flexible wording, purpose, billing versus issue/due dates, cross-month and cross-year ranges, tax years, missing/conflicting dates, identifiers, unsupported models, underscore presentation, multi-item merchant priorities, later-chunk selection and portable normalized billing metadata. FilenameRefinementTests covers zero extra requests for good names, one conditional correction, unsupported/unmatched evidence rejection, budget refusal without truncation, failure/manual fallback, cancellation/resume/reuse, source ranking, original bytes and preservation of edited/approved filenames. The complete previous package and native UI suites remain required.

Keep baseline/intermediate/raw synthetic runs in ignored .local/. Commit reviewed aggregate before/after results in docs/validation and report processing overhead honestly; a sequential single-machine run with other tests active is not a controlled benchmark. User-supplied actual receipts/bills and their derived output remain local and outside development fixtures. The user has accepted this correction at 367cc1d and authorized V0.2 discovery/design; implementation requires plan approval. Do not infer unrecorded interactive retest results.


## Planned AI Configuration validation (not performed)

Future implementation must test eight independent editors, factory/custom/empty resolution, restore/rollback revisions, portable import/export/schema/atomic recovery, protected safeguards under conflicting user text, whole-prompt capacity, configuration-hash provenance and incompatible-checkpoint rejection. Pin old active-run snapshots; ensure settings changes never rename saved files, replace drafts or launch bulk reanalysis. Trial/comparison outputs must be isolated, on-device, and explicit about unequal source coverage. Notebook create/rename tests must preserve UUID references and source files and invalidate incompatible AI vocabulary snapshots. None of these planned features/tests is implemented or passed by this documentation session.


## V0.2 Increment 1 native workspace

Keep the complete Core/Services suite and existing diagnostic/manual-save/OCR UI regressions. Add native navigation/filter/PDF/inspector checks, draft switching, unavailable-provider manual filing, retained cancellation/restore, processing cancellation while browsing another record, an injected draft-write failure, actual size/divider/inspector restoration and light/dark/Settings captures. Window-layout tests use native AppKit resize commands restricted to UUID UI test roots; assert changed frame dimensions rather than assuming a synthesized drag resized the window. UI test preferences are isolated from normal workspace settings.

The accessibility observation test records all audit findings and explicit PDF/noninteractive-framework exclusions. Passing test execution means the audit ran; it does not assert that contrast/description findings or VoiceOver acceptance passed. Keep screenshot inspection, scripted control checks and unperformed human acceptance separate. See V02Increment1.md for actual results, image gallery, metadata-only scale measurements and remaining checks.

## V0.2 Increment 1 focused refinement

Run the full package and native suites after the accepted engineering baseline. The presentation harness in `Tools/WorkspacePresentationChecks.swift` compiles the actual app helpers with WorkspaceSupport and DocVaultCore; it covers day/month/year precision, English/French formatting, invalid-value fallback, immutable source values, terminal-extension display and redundant-title handling. Native refinement coverage exercises tag addition/removal by keyboard and mouse, unchanged preexisting tags, draft switching/relaunch, approval/read-only saved tags, inspector disclosure organization and persisted list/extension preferences. Retain original-byte assertions in the import regression.

Record raw contrast/description observations for light/dark primary and expanded secondary inspector states. Structural-framework/PDF-area classifications are provisional, all findings remain recorded, and audit execution is not an accessibility pass. Compare prior flags individually; hiding a field or redundant title is not a contrast correction. Actual screenshots, observed findings and unverified checks belong in V02Increment1Refinement.md. No user acceptance is inferred from automation.

## V0.2 Increment 2 — notebook validation

Keep the complete package and native regression suites. New Core/service coverage checks portable catalog names/revisions/history, canonical Unicode/duplicate/invalid names, legacy duplicate-name ambiguity, metadata-only count rules, empty catalogs, create/rename/relaunch, unchanged source bytes and approved filenames, conservative legacy UUID migration, idempotent restart, interrupted migration retry, failed catalog persistence and retry, manual assignment retention during actual-catalog reanalysis, invalid AI suggestions, catalog-revision checkpoint incompatibility, stale/invalid approved moves and failed move publication. Legacy manifest-read setup explicitly removes the new catalog in its synthetic fixture to represent a pre-upgrade library; authoritative catalogs are not replaced from stale manifest entries.

Native coverage exercises File/sidebar/review creation, keyboard confirmation/cancellation, validation errors, Unicode names, empty/filled notebook filtering, persistent draft assignment and destination, manual filing with an unavailable AI provider, Rename context actions, explicit approved movement, unchanged saved filename and light/dark screenshots. Existing source-byte assertions, OCR and cancellation, failure-draft guards, date/list preferences and narrow workspace regressions remain.

`Tools/NotebookNavigationBenchmark.swift` uses the actual Core one-pass counts and app DocumentListProjection on 5,000 synthetic documents and 100 notebooks, including cancelled assignments and empty notebooks. Report measured median/max timings and exact operations; this metadata benchmark does not measure PDF loading, full UI startup/rendering, disk scale, iCloud or NAS behavior. Run outside the UI automation where practical; record host/build configuration and contention limits.

Retain prior accessibility reports unchanged, record fresh raw observational audit findings and distinguish test execution from accessibility acceptance. Never infer VoiceOver/Full Keyboard Access or macOS 26 runtime signoff. Actual results and reviewed fictional captures belong in V02Increment2.md.

## V0.2 Increment 3 validation

Run full package, native UI and standalone presentation regressions. New deterministic tests cover factory prompt equivalence, eight exact-text identities/empty semantics, portable reload, restore revision/hash compatibility, stale saves, failed atomic publication, invalid file preservation/recovery, symbolic-link rejection, capacity rejection, pinned runs across settings changes, unchanged drafts/approval/originals/catalog and evidence validation under malicious preferences. UI coverage must verify actual editors, Save/Revert/default confirmation, persistence and light/dark/error states. Do not mark tests passed if automation cannot initialize.

Developer-only --instruction-evaluation writes fictional local comparisons for Navimow receipt, Rhythm bill, bank statement, insurance policy and owner manual. It opens no personal configuration/library, uses the actual on-device analyzer, and reports timings/request counts/filenames/summaries/warnings. This is a regression harness, not the deferred interactive prompt-testing product. Report source coverage, rejected evidence and optional retry differences honestly; one sample is not deterministic accuracy or a benchmark distribution. Retain all prior accessibility findings and unverified VoiceOver/keyboard/minimum-OS checks.

Bill’s cost constraint: prefer targeted development checks and one required full milestone regression pass. After a failure, rerun only the affected test unless the correction invalidates broader evidence. Reuse valid results; do not repeat on-device comparisons or accessibility audits merely for cleaner logs.
