# V0.2 Increment 1 — native workspace completion report

Status: Increment 1 engineering accepted by Bill at `f7c3bd4` with documentation `414b195`. The historical completion evidence below is preserved. The subsequent focused [visual/usability refinement report](V02Increment1Refinement.md) records the new review gate. Application baseline: `367cc1d`; documentation baseline: `7c4c9fb`. Authorization is limited to Increment 1. No push, production-storage change, deletion/reset of existing libraries, notebook editing or AI instruction editing is included.

## Implemented workspace

- Native three-column library navigation: Inbox, All Documents, Needs Review, Saved, Cancelled—Retained and the existing manifest notebooks. Counts are real; unknown notebook references remain visibly unresolved.
- Filename-first document rows with actual first-page thumbnails, date/period, notebook and status. Matching titles are suppressed. Filename/title filtering uses metadata only; sorting supports import date, document date/period and name.
- PDFKit preview with previous/next page, page count, zoom in/out, fit width/page and external opening. The app never saves preview changes to the source PDF.
- A native resizable/collapsible inspector with independently scrolling fields, tag chips, summary, evidence, warnings, extraction settings/results, analysis coverage and collapsed provenance/filename diagnostics. Approval/cancel/restore controls remain fixed at the foot. Saved records have readable metadata and no approval controls.
- Compact windows devote space to the PDF and open metadata in a sheet. Native sidebar visibility, full-screen controls and window resizing remain available. Window size, divider positions and inspector preference are retained; restoration clamps size to the available screen.
- A compact native toolbar and secondary library-tools menu. PDF Diagnostic has its own window, also available through Developer Tools. Cleanup Preview remains an audit-only sheet with no deletion action.
- Native Settings: functional General, Appearance (System/Light/Dark), Library and Advanced pages. AI Configuration, OCR/scanning settings, import/export and backup/recovery explicitly describe planned functionality. Existing per-document OCR controls remain functional.
- An explicitly opened, separate `DemonstrationLibrary-v1` contains five fictional utility, receipt, financial, insurance and manual PDFs. Initial metadata is manually prepared and labelled as such; no AI result is fabricated. Seeding occurs only when creating that root. There is no reset action.

## Architecture and preservation

Core and Services remain authoritative for processing and storage. The only service changes expose the existing notebook catalog read-only and forward existing refinement checkpoints into nonpersisted progress. Built-in naming guidance, generation/refinement schemas, evidence decisions, context budgeting, checkpoint compatibility, duplicate checks and approval publication are unchanged.

Selection captures pending edits, waits for draft writes and rejects stale asynchronous preview loads. Failed draft writes retain the edited document in memory and block switching/processing until retry or successful approval. A running job retains its document identity; completing it does not steal another selection. Progress distinguishes extraction/OCR, bounded analysis, conditional filename refinement and cancellation.

Metadata filtering/sorting runs in cancellable background tasks keyed by snapshot/filter/sort changes. Progress-only updates do not repeatedly sort the collection. Native List requests thumbnails lazily; a serial actor confines PDFKit rendering and keeps a disposable cache configured for 200 images/12 MiB. Original URLs come through store integrity checks.

UI test libraries and preferences use independent UUID roots/suites. Debug-only unavailable-AI, draft-write failure and native window-size controls are gated to those roots. They are absent from Release behavior. No new dependencies or batch-processing architecture were added.

## Build and package regression checks

The complete package suite passed **101 tests: 36 Core and 65 Services**, including the new test that reads an existing notebook catalog without rewriting its manifest. Debug and Release builds succeeded. Environment: Apple M3 Pro, 18 GiB RAM, macOS 27.2.1, Xcode 27.2 (27B52), arm64. The macOS 26 deployment target compiles; a macOS 26 runtime was not available.

Package log: `.local/v02-package-final.log`. Full native run: `.local/v02-final-regression.log`, result bundle `Test-DocVault-2026.12.07_07-22-56--0600.xcresult` under `.local/DerivedData/Logs/Test/`. Release evidence: `.local/v02-release-closeout.log`. The build tool emits its expected AppIntents metadata-skip warning; no AppIntents capability was added. Naming-related runtime files were compared against 367cc1d with no changes.

Reproduce from the repository root:

```sh
swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/ReleaseDerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build
```

## Native UI regression checks

**All eight native UI test methods passed with zero failures**: seven functional UI tests and one audit-recording test. The follow-up viewer/navigation/visual scenario also passed after the explicit two-dimensional Fit to Page correction and display-bounded capture preset: `.local/v02-pdf-viewer-final.log`, bundle `Test-DocVault-2026.12.07_07-37-21--0600.xcresult`. Earlier failed layout/automation attempts are retained locally and superseded by these successful checks. The suite contains seven functional UI tests and one audit-recording test. These use actual native controls, actual fixture PDFs and isolated persistent libraries; they are automated executions, not user acceptance signoffs.

| Test | Behaviors exercised |
|---|---|
| Diagnostic | Availability, file picker cancellation, actual PDF extraction, manual inspection without requiring AI |
| Manual approval/reopening | Explicit unavailable-provider condition, analysis fallback, filename/title edits, approve/save, relaunch/reopen and original-byte comparison |
| OCR/Deep Analysis | Real image-only PDF, Automatic OCR, actual on-device Deep Analysis, metadata preservation, Existing Text Only rerun and unchanged source bytes |
| Workspace/visual states | Sidebar selection, filename/title filtering, PDF page/fit controls, keyboard inspector access, draft preservation, saved presentation, Settings, light/dark and standard/large/compact layouts |
| Cancel/recover/layout | Retained cancellation, relaunch, restoration, inspector visibility, changed window dimensions and divider restoration |
| Processing cancellation | Actual 200-page synthetic OCR job, global progress/cancel, switching to another record, no selection theft, reopening the retained draft and unchanged source bytes |
| Failed draft write | Injected storage failure retains the current edit and blocks selection instead of silently dropping it |
| Accessibility observation | Native contrast/description audit; records findings and exclusions without claiming an accessibility pass |

The window-layout tests use programmatic AppKit resizing through isolated debug controls. Earlier synthesized edge-drag gestures did not resize the window; those attempts are not counted as successful resize tests.

## Appearance and accessibility checks

Actual application screenshots were inspected, including native light/dark appearance, readable saved metadata, wrapping filenames, fixed approval actions, thumbnail/list spacing and compact layouts. Caption contrast was strengthened and disclosures made full-width keyboard-operable buttons. Cmd-Option-I routes through the active workspace's native menu command. Native text inputs, pickers and lists retain their keyboard semantics.

The automated accessibility audit is **observational, not a passed accessibility certification**. It retained **11 application contrast flags** (including one “nearly passed”) and **17 explicit exclusions** for PDF content or noninteractive/disabled framework elements. There were no remaining application-control description flags in this run. See [the complete observations](screenshots/V02Increment1/accessibility-audit.txt) and [the audited window](screenshots/V02Increment1/09-accessibility-audit-observations.png). It reports native contrast/description findings separately from authored PDF content and noninteractive/disabled framework elements. Findings and the inspected screenshot are retained with the evidence. Some reported contrast findings concern black text on a near-white background; read-only pixel inspection confirmed black foreground pixels for the Filename label and Inbox count. This does not establish that every audit finding is a false positive or replace VoiceOver/manual contrast testing.

VoiceOver, Full Keyboard Access traversal, Increase Contrast/Reduce Motion, native full-screen entry/exit, physical external-monitor behavior and macOS 26 runtime execution remain unverified. Bill's interactive visual acceptance remains pending. No prior unperformed V0.1 test was marked passed.

## Metadata scale measurement

A standalone harness compiles the actual workspace projection with synthetic metadata only. Nine executions per case on this Mac produced:

| Input | Results | Median | Maximum |
|---|---:|---:|---:|
| 5,000 records, import sort | 4,285 active | 5.93 ms | 6.92 ms |
| 5,000 records, name sort | 4,285 active | 7.72 ms | 10.38 ms |
| 5,000 records, date sort | 4,285 active | 6.88 ms | 7.04 ms |
| 5,000 records, `power` filter/name sort | 857 | 12.01 ms | 12.72 ms |

Cancelled records account for the excluded input. This is not a full 5,000-PDF startup, scrolling, disk-I/O, memory or thumbnail-throughput benchmark. Library startup still reads the authoritative metadata snapshot; full large-library performance remains a future validation item.

Reproduce after the package build (the local SwiftPM/Xcode build layout is environment-specific):

```sh
xcrun swiftc -parse-as-library -I .local/SwiftBuild/out/Products/Debug -L .local/SwiftBuild/out/Products/Debug -lDocVaultCore DocVault/WorkspaceSupport.swift Tools/WorkspaceProjectionBenchmark.swift -o .local/workspace-projection-benchmark
.local/workspace-projection-benchmark
```

## Actual application screenshots

These are window captures of the implemented application with fictional documents. Each image was inspected for overlap, clipping, spacing, contrast and filename visibility. PDF content remains scrollable at width-fitting zoom; the collapsed-inspector view uses Fit to Page to show the complete sheet. Narrow-list items can extend below the scroll viewport normally. The large-window capture is bounded to this Mac's display rather than presenting an off-screen crop as a complete view.

| State | Actual window size (points) | Screenshot |
|---|---|---|
| Light workspace, inspector expanded | 1320×860 | [Open](screenshots/V02Increment1/01-light-workspace-inspector.png) |
| Inbox awaiting review | 1320×860 | [Open](screenshots/V02Increment1/00-inbox-awaiting-review.png) |
| Inspector collapsed / Fit to Page | 1320×860 | [Open](screenshots/V02Increment1/02-light-inspector-collapsed.png) |
| Saved viewing | 1320×860 | [Open](screenshots/V02Increment1/03-saved-document.png) |
| Native Settings | 900×478 | [Open](screenshots/V02Increment1/04-native-settings.png) |
| Dark workspace | 1320×860 | [Open](screenshots/V02Increment1/05-dark-workspace.png) |
| Compact workspace | 940×680 | [Open](screenshots/V02Increment1/06-narrow-workspace.png) |
| Actual on-device analysis progress | 1320×860 | [Open](screenshots/V02Increment1/07-processing-progress.png) |
| Actual OCR progress | 1320×860 | [Open](screenshots/V02Increment1/08-extraction-progress.png) |
| Compact metadata sheet | 940×680 | [Open](screenshots/V02Increment1/10-compact-inspector.png) |
| Large available-display layout | 1512×864 | [Open](screenshots/V02Increment1/11-large-workspace.png) |

Screenshots are at 2× pixel resolution. Large-window resizing was programmatic on the available Mac; no physical external-monitor test is implied.

## Known limitations and deferred functionality

Storage is still an isolated local test library. This interface does not authorize production adoption, distribution, migration or backup replacement. Production iCloud/shared libraries, migration, scanners/watch folders, full-text indexing, rich notes, mobile and production backup/restore remain deferred.

Existing notebooks are read-only. The accepted prototype AI vocabulary remains the demo notebook choices; coherent catalog editing/provider-context work belongs to Increment 2. User-configurable AI instructions retain all eight capabilities and protected/versioned/budget/provenance requirements for Increment 3. No prompt editor, testing/history/import/export or built-in naming tuning is included.

Very long filenames may still ellipsize in narrow list columns; the tooltip and multiline inspector retain the full name. PDF appearance follows the source document. Demo seeding is not a reset/reconciliation tool: interruption during initial creation may leave a partial demo root, which is retained rather than replaced. Individual page/zoom positions are not persisted across application relaunch. Fit commands apply to the current viewport; reapply them after a manual viewport change when needed.

## Interactive visual review instructions

1. Build/run DocVault in Xcode. For fictional content, open Developer Tools → Fictional Demonstration Library; the existing local test library is not reset. Alternatively launch the built app with `--demonstration` to open that root directly.
2. Compare Inbox, All Documents, Needs Review, Saved, Cancelled—Retained and the existing notebooks. Filter by filename/title; check all three sort choices.
3. Select the utility bill, edit its filename/tags, switch to the insurance document and back, then relaunch and check the draft. Analyze only on explicit request; use latest suggestions only when you intend to replace the draft.
4. Try PDF zoom, fit width/page and navigation on a multipage fixture. Toggle metadata with the toolbar or Cmd-Option-I. Resize the window and dividers by hand, including a narrow window; check compact metadata access and restored size/visibility after relaunch.
5. Inspect a saved receipt: no approval controls should appear. On an unapproved fictional document, test approve/save, retained cancellation and restore.
6. Open Settings with Cmd-comma. Compare System, Light and Dark. Confirm planned sections do not offer functional future controls. Check PDF Diagnostic and Cleanup Preview through the secondary tools.
7. Check keyboard traversal/VoiceOver, full-screen and an actual external monitor. Record any clipping, contrast, focus, spacing or truncation problems before approving the next increment.

## Files modified and Git closeout

Application: `DocVaultApp.swift`, `LibraryView.swift`, `LibraryViewModel.swift`, `ExtractionViews.swift`, and new `PDFWorkspace.swift`, `WorkspaceSupport.swift`, `WorkspaceSettings.swift`, `DemonstrationLibrary.swift`; explicit project references in `DocVault.xcodeproj/project.pbxproj`.

Package: `AnalysisModels.swift`, `LocalLibraryStore.swift`, `LongDocumentAnalyzer.swift` and `LocalLibraryStoreTests.swift`. Native tests: `DocVaultUITests.swift`. Tool: `Tools/WorkspaceProjectionBenchmark.swift`.

Documentation: `AGENTS.md`, `README.md`, `CHANGELOG.md`, requirements, architecture/decisions, AI strategy, UI design, roadmap, V0.2 design plan, testing strategy, this report and its screenshot/audit evidence. Personal PDFs, configurations, libraries, caches and raw UI hierarchies remain outside Git.

Implementation, tests and screenshot evidence are committed locally as **`f7c3bd4` — `feat: add native macOS workspace for V0.2 increment 1`**. The working tree was clean after that milestone commit. This documentation-only closeout records its identity; the final handoff gives the documentation HEAD and verifies clean status again. No remote push was performed.

Stop here for Bill’s visual review. Increment 2 notebook management and all later increments remain separately approval-gated.
