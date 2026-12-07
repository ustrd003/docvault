# OCR and extraction-quality milestone completion

Completed against baseline **4bc30ad**, authorized on 2026-12-06 (America/Chicago). No production/iCloud/scanner configuration, personal document processing, software installation, external dependency, cloud OCR/AI or remote Git push was introduced. Only fictional fixtures were used.

## Implemented functionality

- Page-level PDFKit/native quality assessment and local Vision OCR for searchable, scanned and mixed PDFs. Automatic default, Existing Text Only and Force OCR, English/French/bilingual settings and requested resolution controls.
- Original page numbers and methods/statuses preserved, practical rotated reading-order normalization and overlapping OCR strips. Native adequacy avoids unnecessary OCR; complete reading/factual fidelity is not assumed.
- Progress, active-request cancellation, partial/failed/skipped diagnostics, text previews, warnings and durable per-page checkpoints. Interrupted work is recoverable; manual filing remains available.
- Extraction v2 artifacts plus metadata v1 optional summaries/configuration, identity/hash/config/engine cache invalidation and tested legacy read/lazy upgrade. Re-extraction of staged or saved PDFs preserves edited review/approved fields and original bytes.
- Page-boundary/method markers to the unchanged on-device AI provider, native/OCR evidence provenance, explicit partial-input consent and a bounded long-input plan without silent truncation.
- Existing Inbox, free editable AI naming, manual filing, duplicates, SHA-256, cancellation/restoration, approval/save/reopen, PDF Diagnostic and prior regressions retained. No mandatory naming template was added.

## Architecture, APIs and schema

See [OCR-Extraction.md](OCR-Extraction.md) for exact heuristics, request/render/order choices, cancellation and limits, and [DataModel.md](DataModel.md) for wire fields. ADRs 021–025 record the decisions. Core/Services module structure and local test-library location remain unchanged. CoreImage is an installed native framework used only for derived orientation normalization, not an additional software dependency.

Native policy rejects very short, replacement/control-heavy, low-alphanumeric, isolated-glyph or repeated-character layers. These heuristics cannot establish semantic truth; the fluent misleading-layer fixture deliberately passes Automatic and needs Force OCR. Blank sampling is also heuristic and never removes a page.

Vision APIs selected: VNRecognizeTextRequest revision 3; accurate recognition; minimumTextHeight=0; supportedRecognitionLanguages(); recognitionLanguages; usesLanguageCorrection; automaticallyDetectsLanguage for multiple choices; VNImageRequestHandler; progressHandler/cancel(). Text quadrilaterals supply reading direction. Engine recorded in final measurements:

`DocVaultExtraction/2.1 orientation+tiles; PDFKit 1537.1.4; Vision 10.1.7 VNRecognizeTextRequest revision 3; macOS 27.2.1`

Metadata schema remains v1; additive optionals refer to immutable extraction-<UUID>.json artifacts. Artifact v2 includes document/source identity, configuration, engine, timestamps, actual durations, ordered page text/method/status/warnings/languages/confidence/render dimensions/orientation. Artifact payload is not duplicated inside metadata. Legacy pages-only v1 results and existing metadata decode without rewriting; explicit extraction lazily upgrades into a new artifact. Future unsupported versions remain preserved. Cached complete results must match source, configuration and engine; partial/interrupted results remain inspectable and are rerun.

## Fixture and actual recognition results

Native repeatable generator: TestFixtures/OCR/Generate.swift. Corpus: 15 synthetic PDFs covering all nine requested scenarios, additional 180/270 rotations, fluent misleading layer and corrupt/empty/protected inputs. Names, addresses, accounts and amounts are fictional. English, French, raster/native/mixed, rotation, low-resolution, blank, damaged-layer and large-page appearances were rendered and visually inspected. The output directory is marked; an unrelated nonempty directory is refused.

Final recognition/refinement findings: whole-page Vision could omit short lines even while returning confidence 1 for detected text. Overlapping strips recovered tested bill title/account details and a previously missed large-fixture phrase. Quadrilateral direction fixed reversed rotated reading order; 90/180/270 variants pass term and relative-order assertions. These improvements do not establish general OCR accuracy.

Known-term results below ignore case/diacritics/whitespace, not numerical punctuation. A 7/7 result means seven selected fixture anchors were found, not 100% transcription accuracy. French/French+English/English all found the four selected French anchors on this small sample; do not generalize that English-only is sufficient for arbitrary French documents. The intentionally misleading native layer remains a documented Automatic limitation.

| Fixture / configuration | Native pages | OCR pages | Known anchors | Total extraction (s) | Process RSS high-water (MiB) |
|---|---:|---:|---:|---:|---:|
| searchable-utility-bill / automatic / en-US / 200 DPI | 1 | 0 | 7/7 | 0.0797 | 20.0 |
| image-only-utility-bill / automatic / en-US / 200 DPI | 0 | 1 | 7/7 | 33.9204 | 115.7 |
| mixed-statement / automatic / en-US / 200 DPI | 2 | 1 | 3/3 | 0.4330 | 141.6 |
| rotated-scan / automatic / en-US / 200 DPI | 0 | 1 | 4/4 | 0.8475 | 245.2 |
| low-resolution-receipt / automatic / en-US / 200 DPI | 0 | 1 | 3/3 | 0.3168 | 245.2 |
| blank-page-document / automatic / en-US / 200 DPI | 1 | 1 | 2/2 | 0.3839 | 245.2 |
| poor-text-layer / automatic / en-US / 200 DPI | 0 | 1 | 3/3 | 0.3978 | 245.2 |
| french-statement / automatic / fr-FR / 200 DPI | 0 | 1 | 4/4 | 0.3861 | 245.2 |
| french-statement / automatic / en-US,fr-FR / 200 DPI | 0 | 1 | 4/4 | 0.4045 | 245.2 |
| french-statement / automatic / en-US / 200 DPI | 0 | 1 | 4/4 | 0.3640 | 252.3 |
| large-mixed-document / automatic / en-US / 200 DPI | 20 | 4 | 3/3 | 1.5646 | 277.3 |
| misleading-fluent-layer / automatic / en-US / 200 DPI | 1 | 0 | 0/2 | 0.0010 | 277.3 |
| misleading-fluent-layer / forceOCR / en-US / 200 DPI | 0 | 1 | 2/2 | 0.3807 | 277.3 |
| image-only-utility-bill / forceOCR / en-US / 150 DPI | 0 | 1 | 3/3 | 0.3347 | 277.3 |
| image-only-utility-bill / forceOCR / en-US / 300 DPI | 0 | 1 | 3/3 | 0.3938 | 277.3 |

## Actual performance and integrity

One serial synthetic benchmark run on the validated M3 Pro/18 GB Mac, separate from native UI tests. These are observations, not averages, latency guarantees or large-library throughput projections. The first Vision request in this fresh process took **33.9204 s** including render/OCR/preparation; subsequent unrotated examples generally took **0.32–0.43 s** total. The rotated case took **0.8475 s**, including orientation work.

| Workload | Native text/assessment (s) | Render/OCR (s) | Total document extraction (s) |
|---|---:|---:|---:|
| searchable-utility-bill | 0.001131 | 0.000000 | 0.079677 |
| image-only-utility-bill | 0.000043 | 33.919608 | 33.920397 |
| large-mixed-document | 0.010262 | 1.551916 | 1.564631 |

The scripted synthetic import → extraction → on-device AI → explicit test approval → save → close/reopen flow took **4.280144 s**. AI generation/validation: **3.889176 s**. Model available: True; generated suggestions: True; saved/reopened bytes verified: True. This is scripted fixture approval, not automatic product filing or measured human review time.

Process resident high-water rose from about 20.0 MiB after native extraction to **277.3 MiB** during the run. Darwin getrusage ru_maxrss is a process-lifetime resident high-water measure, not per-page allocation, GPU/unified-memory usage or total on-device AI-service memory. A 200-DPI letter render was 1700×2200 pixels (~14.3 MiB RGBA); a rotated page can temporarily require an additional upright bitmap. Framework caching remains possible. No array of rendered document pages is retained. Requested 300 DPI is capped to 2400 pixels, so effective DPI can be lower.

Responsiveness: extraction/render/recognition runs on a worker, while native controls show progress and cancellation. UI automation successfully selected modes, edited fields, re-extracted and reopened documents. No instrumented frame-latency or broad accessibility benchmark was performed; cancellation is cooperative, particularly during first-use framework preparation.

All 15 benchmark executions reported unchanged original hashes, and scripted saved/reopened bytes verified. Benchmark source hashes also match the generated fixtures currently in this commit. The PDF is never replaced by a rendered/OCR-generated file; no page is removed/reordered/rotated in the original.

Full final transcripts/metrics: [validation/OCRBenchmark.json](validation/OCRBenchmark.json). The initial run illustrating short-line/order limitations is retained separately as [validation/OCRBenchmarkBeforeRefinement.json](validation/OCRBenchmarkBeforeRefinement.json). Before-refinement timings are not final-performance claims.

## Automated package tests

```sh
swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild
```

**62 test definitions passed, zero failures**: 21 Core and 41 Services (including a serialized actual Vision suite); **71 expanded invocations** including existing parameter cases. Final Services run: 6.374 s; Core: 0.002 s. All existing package regressions were included.

Coverage: native/poor-layer decisions; mode selection; page order; render/OCR errors; corrupt/protected/zero-page input; blank/low-resolution/mixed/rotated/French/large fixtures; actual request cancellation; source integrity; v2/legacy v1 serialization and persisted lazy upgrade; cache identity/source/config/engine invalidation; partial AI consent and page markers; no-truncation long-input block/manual filing; checkpoint/restart; draft preservation; saved-derivative extraction without approved-field changes; and OCR evidence provenance. Tests normalize recognition formatting rather than require an exact transcript. The zero-page fixture is rejected by this SDK at open as unreadable, before its pageCount can be inspected.

Initial checks exposed a sparse-native-text blank-sampling error (fixed by retaining nonempty native text and denser sampling), an insufficiently large context-bound fixture (enlarged to exercise the actual limit), and short-line/orientation deficiencies (refined and stronger assertions added). No unresolved package failure remains. Fixture-generator safety check refuses an unrelated unmarked nonempty output folder without changing its contents.

## Native build and UI tests

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test
```

Final native build/test: **TEST SUCCEEDED; 3 UI tests, 0 failures, 115.882 s**. Existing diagnostic picker/extraction and manual approval/relaunch/reopen regressions passed. New OCR test imported a fictional image-only bill, preserved a human-edited filename after Automatic OCR, switched to Existing Text Only, re-extracted, verified failed/skipped counts and retained the draft/source bytes. Window-only UI screenshots were inspected; requested controls, source preview and warnings are visible.

Build uses Xcode 27.2/SDK 27.2, macOS 26 deployment target, Apple Silicon and local ad-hoc signing. No third-party dependency, paid developer membership or new network entitlement was needed. The progress-capture Swift warning was corrected. Remaining messages are nonfatal App Intents metadata extraction, debugger-version and XCTest/display-manager/QoS diagnostics. Property-list and Git whitespace checks passed. PDFs are marked binary in .gitattributes to preserve PDF streams and required cross-reference spacing. Actual macOS 26 runtime, dark-mode/VoiceOver completeness and sudden power-loss behavior are not claimed as tested.

## Interactive testing

1. Run DocVault / My Mac in Xcode. Test Library remains outside Git/iCloud; use the visible path/Show in Finder. Import TestFixtures/OCR/Generated/image-only-utility-bill.pdf or another synthetic fixture.
2. Leave Automatic + English + 200 DPI and choose Extract / Re-extract. On first use, allow for measured preparation delay. Inspect progress, processed/native/OCR/failed counts and Page extraction diagnostics/text. Original PDF stays unchanged.
3. Edit the filename/title, then re-extract with Existing Text Only: the image-only page should be skipped and marked incomplete; edits remain. Choose Force OCR to derive text again. Saved documents may also be re-extracted without changing approved fields.
4. Test mixed, blank and rotated fixtures. Select French or English + French for french-statement.pdf. Compare OCR transcript with the visible page; confidence is not factual accuracy or proof that all text was detected.
5. During a larger Force OCR run, choose Cancel Processing. Inspect retained page states, quit/relaunch and rerun; completed checkpoints survive, but extraction restarts traversal rather than resuming an unfinished request.
6. Analyze a complete result or explicitly confirm Analyze Available Text for a partial result. Review the incomplete warning and native/OCR evidence. Long input remains intact and is blocked with a page plan; manual filing remains possible.
7. Review/edit suggestions and Approve & Save only when satisfied. Reopen after relaunch and inspect portable JSON. The PDF Diagnostic tab provides the same modes/languages/progress/cancel/diagnostics without filing.
8. Use misleading-fluent-layer.pdf to observe the automatic heuristic limit; Force OCR should recover the visible bill. Do not use these tests as redaction certification or production-migration validation.

## Known limits and next milestone

50 MB/32-page prototype bounds remain explicit. Native layer heuristics cannot prove semantic correctness; low-contrast blank sampling, OCR omissions, multi-column/table/annotation fidelity, handwriting/noisy real scans and numerical accuracy still require manual comparison. English/French evidence comes from a small synthetic corpus. No general accuracy percentage is claimed. Very short legitimate pages may be flagged. First-use OCR is materially slower, and cancellation may wait for an uninterruptible initialization stage.

Immutable old/orphan checkpoints currently accumulate; cleanup/retention is deferred. Restart retains page states/text but reruns traversal. Long-document AI is bounded/planned, not multi-pass synthesized. No production iCloud/sharing, migration, scanner/watch-folder integration, full-text search, searchable PDF derivatives, complete notebooks, rich editor, mobile or full production three-column UI was added. Original storage layout remains provisional.

Recommended next milestone after interactive acceptance: bounded, evidence-linked long-document processing and a derivative retention/recovery policy. Keep ENEX fidelity and separate-Apple-ID sharing feasibility early in the risk backlog; their samples/account/storage changes need separate authorization. No further implementation is started.

## Git and changed files

Validated baseline: 4bc30ad. This report ships with the OCR milestone commit; exact commit identifier/final clean status are reported in the completion message and local Git history. No push. All PDFs/transcripts committed here are generated fictional fixtures, never personal documents. Raw local logs/screenshots/runtime libraries remain ignored.

- `.gitattributes`
- `AGENTS.md`
- `CHANGELOG.md`
- `DocVault.xcodeproj/project.pbxproj`
- `DocVault/DocVaultApp.swift`
- `DocVault/ExtractionViews.swift`
- `DocVault/LibraryView.swift`
- `DocVault/LibraryViewModel.swift`
- `DocVaultUITests/DocVaultUITests.swift`
- `Packages/DocVaultKit/Sources/DocVaultAIDiagnostic/OCRBenchmark.swift`
- `Packages/DocVaultKit/Sources/DocVaultAIDiagnostic/main.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/DocumentAnalysisInput.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/DocumentMetadata.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/EvidenceValidation.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/ExtractionModels.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/InboxProcessor.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/LocalLibraryStore.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/PDFTextExtractor.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/VisionOCRRecognizer.swift`
- `Packages/DocVaultKit/Tests/DocVaultCoreTests/ExtractionModelTests.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/LocalLibraryStoreTests.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/OCRExtractionTests.swift`
- `README.md`
- `TestFixtures/OCR/Generate.swift`
- `TestFixtures/OCR/Generated/.docvault-synthetic-fixtures`
- `TestFixtures/OCR/Generated/blank-page-document.pdf`
- `TestFixtures/OCR/Generated/corrupt.pdf`
- `TestFixtures/OCR/Generated/empty.pdf`
- `TestFixtures/OCR/Generated/french-statement.pdf`
- `TestFixtures/OCR/Generated/image-only-utility-bill.pdf`
- `TestFixtures/OCR/Generated/large-mixed-document.pdf`
- `TestFixtures/OCR/Generated/low-resolution-receipt.pdf`
- `TestFixtures/OCR/Generated/manifest.json`
- `TestFixtures/OCR/Generated/misleading-fluent-layer.pdf`
- `TestFixtures/OCR/Generated/mixed-statement.pdf`
- `TestFixtures/OCR/Generated/password-protected.pdf`
- `TestFixtures/OCR/Generated/poor-text-layer.pdf`
- `TestFixtures/OCR/Generated/rotated-scan-180.pdf`
- `TestFixtures/OCR/Generated/rotated-scan-270.pdf`
- `TestFixtures/OCR/Generated/rotated-scan.pdf`
- `TestFixtures/OCR/Generated/searchable-utility-bill.pdf`
- `TestFixtures/OCR/README.md`
- `TestFixtures/README.md`
- `docs/AI-Strategy.md`
- `docs/Architecture.md`
- `docs/ArchitectureDecisions.md`
- `docs/DataModel.md`
- `docs/LocalTestLibrary.md`
- `docs/OCR-Extraction.md`
- `docs/OCRMilestone.md`
- `docs/Requirements.md`
- `docs/Roadmap.md`
- `docs/ScannerIntegration.md`
- `docs/TestingStrategy.md`
- `docs/UI-Design.md`
- `docs/validation/OCRBenchmark.json`
- `docs/validation/OCRBenchmarkBeforeRefinement.json`
