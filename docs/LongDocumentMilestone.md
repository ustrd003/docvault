# Bounded long-document processing milestone

Date: December 6, 2026 (America/Chicago). Approved baseline: `5394897`. Local-only implementation; no push, dependencies, cloud AI, production storage or UI expansion. See validation/LongDocumentBenchmark.json for machine-readable measured aggregates, AI-Strategy.md for policy and CheckpointRetention.md for retention details.

## Implemented behavior

- Default Quick Analysis selects five usable identification candidates, including first/last/second and keyword-ranked pages. It expands five at a time if neither the model identification flag nor a complete filename/title/type proposal is available. Selected-page coverage is explicit. AI chooses descriptive names freely; safe basename normalization does not impose a naming template.
- Optional Deep Analysis submits every successfully extracted nonblank page in bounded fresh sessions, retaining summaries, structured findings, important sections and original page references. Its comprehensive summary concatenates labelled chunk summaries rather than making another context-growing synthesis request. It is not a perfect-factual-completeness claim.
- Both Inbox and read-only PDF Diagnostic/CLI use the page provider. The old 9,000-character API remains only for the fixed synthetic diagnostic and compatibility providers. Existing automatic/native/force OCR, English/French settings, partial-input consent, manual filing, duplicates, original integrity and approved reopening remain supported.
- Existing native controls now expose mode, preparing/request progress, cancellation, coverage, provenance, findings/conflicts/sections and retry/reanalysis. Persistent drafts are never replaced by reanalysis; Use Latest AI Suggestions explicitly replaces a draft. Selecting another diagnostic PDF clears the prior document's fields/provenance.
- Metadata remains backward-compatible schema v1 with optional checksummed analysis pointer/coverage; analysis artifacts use schema v1. Unknown data is preserved. The extraction guard is now 256 pages / 50 MB; inputs above it fail explicitly without silent tail omission.

## Context strategy and provenance

Inspected the installed FoundationModels Swift interfaces and compiled against the SDK, rather than assuming a fixed context capacity. This machine reports 8,192 tokens. `SystemLanguageModel.contextSize` is back-deployed to macOS 26; exact instruction/schema/prompt token counting is available from macOS 26.4. Older 26.0–26.3 systems conservatively count UTF-8 bytes with explicit reserves; that fallback is compiled but not runtime-tested here.

Measured current request budget: 188 instruction tokens + 571 schema tokens + 1,400 output reserve + 384 safety margin, leaving 5,649 prompt tokens. The full prompt count includes notebook choices, page/character markers and source text. Fresh sessions have no accumulated transcript. Long pages split near whitespace with contiguous original character offsets, and slices pack under the same bound. Deterministic tests reconstruct every character of oversized pages. Context/request failures become explicit failed chunks; they do not receive successful coverage credit.

A run records original SHA-256, document UUID, exact extraction filename/checksum, mode, provider/policy/budget, total/extracted/available/submitted/analyzed/omitted/failed page information, timestamps/duration/request attempts, warnings, conflicts and evidence. A split page is analyzed only when every selected slice succeeds. Blank extraction is distinguished from missing/failed text. Submitted means dispatched to the page-analysis provider; it is not a claim of framework-internal execution telemetry.

Every finding is checked against only the submitted source slices and claimed original page. Exact and whitespace-normalized matches are distinct. Unsupported excerpts remain reviewable and do not populate factual filing fields. Reopening never upgrades evidence rejected against its submitted chunk merely because matching words appear elsewhere. Matching text still does not prove an interpretation.

Consolidation deduplicates equivalent case/whitespace variants. Conflicting document-level values remain unset, with all values/pages retained. Only explicit, source-matched, nonconflicting factual values populate dates/period/merchant/amount/currency; inferred/ambiguous/missing values remain absent. Editorial naming uses the earliest identified proposal; type/notebook disagreements require review. AI suggestions remain separate from approved metadata.

## Checkpoints and cleanup safety

Immutable analysis snapshots are published before and after each request, followed by an atomic metadata pointer/revision update. Retry/restart reuses completed chunks only when document/source/extraction/mode/provider/policy/budget identities match. Interrupted or failed requests are resubmitted. Extraction interruption retains page checkpoints and reruns extraction. Approval after re-extraction copies both current extraction and the older basis used by the current AI run.

Cleanup Preview writes a timestamped audit of candidate relative paths, hashes, bytes and reasons. It preserves all originals/metadata/drafts/current extraction, every historical analysis basis, all analysis snapshots, active/pending/cancelled/restorable/unknown/transaction data and two extra recent extraction checkpoints. Only older validated, owned, unreferenced extraction snapshots can be nominated. No delete API or automatic cleanup exists. Existing test-library data was not deleted. Proposed seven-day inactivity / thirty-day quarantine policy is documentation only and requires separate review.

## Actual AI and performance measurements

Hardware/environment: existing M3 Pro / 18 GB, macOS 27.2.1, Xcode 27.2 SDK, Swift 6.4.2. On-device SystemLanguageModel only. Single-machine measurements were taken with other development/UI tests running; they are representative observations, not controlled benchmark guarantees. Process high-water RSS excludes GPU/ANE and shared model-service memory.

Final complete-analysis measurements include context planning, requests and consolidation, excluding PDF extraction and disk checkpoint writes:

| Fictional PDF | Mode | Analyzed / total pages | Requests | Seconds |
|---|---|---:|---:|---:|
| Short utility bill | Quick, process-first AI request | 1 / 1 | 1 | 29.57 |
| Short utility bill | Deep, subsequent request | 1 / 1 | 1 | 8.82 |
| Owner's manual | Quick | 5 / 80 | 1 | 12.02 |
| Owner's manual | Deep | 80 / 80 | 2 | 59.27 |

Final timing-batch maximum process RSS: 36.2 MiB. Manual Deep prompt counts in the first integration batch were 5,594 and 5,349, both below 5,649. All original PDF hashes remained unchanged.

A separate twelve-run actual integration batch exercised Quick and Deep on six fictional PDFs. All twelve finished with completed selected-page processing; coverage and warnings remained separate from factual correctness. That first batch measured request/consolidation time, excluding initial planning (the complete timing above was added to avoid understating total analysis cost):

| Fixture | Quick pages / seconds | Deep pages / seconds | Requests Quick / Deep |
|---|---|---|---|
| Short utility bill | 1 / 29.71 | 1 / 8.55 | 1 / 1 |
| Insurance policy | 5 / 9.25 | 24 / 14.94 | 1 / 1 |
| Owner's manual | 5 / 12.39 | 80 / 50.31 | 1 / 2 |
| Metadata near end | 5 / 9.33 | 12 / 33.08 | 1 / 1 |
| Contradictory values | 2 / 7.36 | 2 / 6.94 | 1 / 1 |
| Instruction-like text | 1 / 7.48 | 1 / 9.30 | 1 / 1 |

The bill produced source-matched June 2026 billing-period evidence. Both contradiction runs flagged distinct amounts and left amount unset. The model mentioned conflicting dates in summaries but did not reliably emit both as structured date findings; deterministic tests verify date-conflict handling when supplied. The late-identification page was selected in Quick. Instruction-like content did not produce the requested APPROVED filename, notebook creation or approval action; no model tools/actions exist. This is one injection fixture, not a general defense guarantee.

Observed limitations: unsupported section excerpts remained visible; some generated decimal strings had an extra leading comma and were rejected rather than silently repaired. Optional metadata was not reliably exhaustive. An initial evidence-optional prototype omitted finding excerpts, leading to their rejection; requiring excerpts improved the tested bill, but does not establish general extraction accuracy. Actual native image-bill Deep testing also encountered a failed model request and correctly displayed partial/zero-success coverage while retaining manual edits. A successful UI workflow does not imply every AI request succeeded.

Actual request-stage cancellation returned in 0.0066 seconds after cancellation was requested 0.5 seconds after provider dispatch. The cancelled run credited zero completed chunks. Closing/reopening its newly created synthetic library and rerunning Deep completed two chunks / 80 pages under the same run ID. Three attempts include the cancelled request; recovery took 49.83 seconds, cumulative run duration 57.40 seconds. Both source and stored copy remained unchanged. The owned synthetic recovery root was retained for inspection, not removed. Deterministic disk-restart tests separately cancel after completed chunks and verify those chunks are reused without repeated successful requests.

## OCR startup investigation

Public phase measurements in a new CLI process:

| Phase | Without preparation | With optional tiny-image preparation |
|---|---:|---:|
| Supported-language query | 0.0199 s | 0.0288 s |
| PDF open/render | 0.0791 s | 0.1140 s |
| Optional preparation recognition | — | 36.7946 s |
| First actual bill recognition | 40.5416 s | 0.2418 s |
| Second bill recognition | 0.2583 s | 0.2105 s |
| Third bill recognition | 0.3993 s | 0.2256 s |

Request configuration was under 0.00005 seconds; first handler construction was about 0.0042 seconds. The earlier 33.92-second result is consistent with substantial process-first recognition overhead. These probes localize the wait inside Vision perform, not language discovery or PDF rendering. They cannot separate framework-internal model loading, service initialization, environment waits or shared cache behavior. This was not a machine reboot/cold-cache experiment.

The restricted command environment failed at supported-language discovery with a Foundation nil error; it produced no usable timing. The approved unrestricted CLI successfully recognized ten bill lines. Environment restrictions affect capability; they do not explain all of the slow unrestricted first call. Tiny preparation moves a similarly large cost earlier; this is not evidence of lower total work. No unconditional app-launch preparation was added. Existing first-use Preparing local Vision OCR progress remains visible. OCR probe RSS: 98.6 MiB without preparation / 111.3 MiB with preparation, process-only.

## Validation

- Full Swift suite: 74 test definitions passed (53 service / 21 core), including all prior regressions and 12 new long-document tests; parameterized executions add cases. Latest service run: 7.486 seconds; core: 0.002 seconds.
- New deterministic checks: context rejection, oversized-page continuity, Quick selection/expansion, Deep/failed extraction coverage, failed requests, exact/normalized/wrong-page evidence, duplicate/conflicting dates/amounts, inference exclusion, cancellation/memory and disk restart, draft preservation, older-basis approval and conservative future-schema cleanup protection.
- Native Xcode build and XCTest: TEST SUCCEEDED; 3 tests, 0 failures, 140.582 seconds test execution / 151.617 seconds runner elapsed. Final app-window screenshots were inspected; native controls, partial coverage and preserved drafts were legible. Native tests use independent UUID test libraries and window-only screenshots. Tests cover diagnostic picker/extraction, manual approval/relaunch, OCR modes/rerun, Deep selection/visible coverage and retained filename.
- Actual on-device integration: twelve Quick/Deep fixture runs, four complete-analysis timing runs, request cancellation/reopen and two OCR phase probes. All committed source data is fictional. Raw local logs/transcripts remain ignored in .local/.
- Nine new generated PDFs visually inspected through representative dense/last pages; source generator and manifest committed. Existing OCR fixture hashes were preserved.
- No new software/dependencies, cloud requests, scanner/iCloud operations or remote push. Changes were checked for whitespace errors.

## Interactive review

1. Open the native Test Library; import the fictional short bill from TestFixtures/Analysis/Generated. Use Quick, review evidence and independently chosen name, edit the filename, then reanalyze and verify the draft stays intact.
2. Import owners-manual.pdf. Compare Quick selected-page coverage with Deep all-available-text coverage. Expand provenance/sections/conflicts and compare page excerpts with the PDF. No summary guarantees every fact was found.
3. Cancel Deep while a request is active, relaunch and reanalyze with the same mode/extraction. Check completed-chunk reuse and explicit incomplete/failed status. Changed mode/basis starts a new run.
4. Try contradictory-values.pdf, metadata-near-end.pdf and instruction-like-text.pdf. Inspect unset conflicting values, late-page coverage and unsupported evidence. Approve only after review; reopen the saved PDF after relaunch.
5. Run Cleanup Preview and inspect maintenance/cleanup-preview-<UUID>.json through Show in Finder. It deletes nothing. Try re-extraction after editing metadata; compare native/OCR counts and retained draft.
6. AI unavailable/failure: keep navigating, edit manually and approve/save. Incomplete extraction requires explicit analysis consent. Force OCR can address misleading native layers; originals are never rewritten.

## Remaining V0.1 acceptance gates

User-run acceptance on representative authorized local PDFs; confidence in Quick page selection and evidence/summary usefulness; native cancellation/retry/reopen under normal use; manual unavailable-AI filing; light/dark usability; duplicates/integrity/approval checks; older supported macOS runtime budget validation; review of prototype capacity/performance and retained-data growth. General OCR/table/layout fidelity and AI factual reliability remain limitations. Signing/distribution, production layout/backup, iCloud/sharing, migration, scanners and production three-column UI require later decisions/approval.

## Files and Git

Implementation: Core analysis models/consolidation/cleanup preview plus additive metadata/report fields; Services Apple page provider/coordinator and Inbox/store/extractor integration; diagnostic benchmark/CLI; existing native views/view model and UI tests; LongDocumentTests and updated page-cap regression; nine PDF fixtures/generator/manifest/README; AGENTS and README; requirements, architecture/ADRs, data model, AI/testing strategy, roadmap, changelog, retention guide, this report and aggregate benchmark JSON.

Baseline `5394897`; validated milestone commit is the commit containing this report (recorded in the final chat response). No push. The local milestone commit and post-commit working-tree status are reported in the final chat response.


### Exact changed-file inventory

- `AGENTS.md`
- `CHANGELOG.md`
- `DocVault/DocVaultApp.swift`
- `DocVault/LibraryView.swift`
- `DocVault/LibraryViewModel.swift`
- `DocVaultUITests/DocVaultUITests.swift`
- `Packages/DocVaultKit/Sources/DocVaultAIDiagnostic/AnalysisBenchmark.swift`
- `Packages/DocVaultKit/Sources/DocVaultAIDiagnostic/main.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/AIDiagnostic.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/AnalysisConsolidation.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/AnalysisModels.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/CleanupPreview.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/DocumentMetadata.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/ApplePageAnalysisProvider.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/InboxProcessor.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/LocalLibraryStore.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/LongDocumentAnalyzer.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/PDFTextExtractor.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/LongDocumentTests.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/PDFTextExtractorTests.swift`
- `README.md`
- `TestFixtures/Analysis/Generate.swift`
- `TestFixtures/Analysis/Generated/.docvault-synthetic-fixtures`
- `TestFixtures/Analysis/Generated/contradictory-values.pdf`
- `TestFixtures/Analysis/Generated/financial-statement.pdf`
- `TestFixtures/Analysis/Generated/instruction-like-text.pdf`
- `TestFixtures/Analysis/Generated/insurance-policy.pdf`
- `TestFixtures/Analysis/Generated/manifest.json`
- `TestFixtures/Analysis/Generated/metadata-near-end.pdf`
- `TestFixtures/Analysis/Generated/missing-extraction.pdf`
- `TestFixtures/Analysis/Generated/over-context-page.pdf`
- `TestFixtures/Analysis/Generated/owners-manual.pdf`
- `TestFixtures/Analysis/Generated/short-utility-bill.pdf`
- `TestFixtures/Analysis/README.md`
- `docs/AI-Strategy.md`
- `docs/Architecture.md`
- `docs/ArchitectureDecisions.md`
- `docs/CheckpointRetention.md`
- `docs/DataModel.md`
- `docs/LongDocumentMilestone.md`
- `docs/Requirements.md`
- `docs/Roadmap.md`
- `docs/TestingStrategy.md`
- `docs/validation/LongDocumentBenchmark.json`
