# Persistent metadata, recoverable Inbox and isolated storage — completion

Milestone authorized by the user's 2026-12-06 approval following successful interactive PDF analysis. This record describes implemented behavior, actual checks and remaining limits. No production documents were imported during implementation; automated fixtures were synthetic. The earlier supplied bill was read locally only for a content-free evidence-match investigation. Its file, text and personal AI output remain outside Git.

## Changes and decisions

- Schema v1 metadata includes UUID identity, original provenance, source format/size/SHA-256, import and record timestamps, optional document date/precision/billing month/merchant/decimal amount/currency, separate suggested/review-draft/approved filenames/notebook UUIDs/tags/title/type/summary, provider/evidence and UUID revision ancestry.
- Persistent Inbox copies and verifies original bytes; numbered extracted text, AI suggestions, review drafts and processing state survive restart. Processing failures are retryable; reanalysis preserves a human draft until Use Latest AI Suggestions is chosen. Manual filing does not require AI.
- Exact duplicates identify existing title/status/UUID and require explicit cancel/keep-separate choice. Different documents with identical filenames stay separate. No silent discard or overwrite.
- Approval verifies bytes, stages complete approved metadata and publishes a UUID directory atomically. Interrupted approved transactions recover safely; incomplete/conflicting data stays retained and visibly reported. Cancelled imports retain resources and can be restored.
- Minimal native Inbox/Saved/Cancelled list, PDF preview, editable fields, analyze/reanalyze, explicit approval and cancellation confirmation; default test-library label/path and Show in Finder. The existing PDF Diagnostic remains available as a separate tab.
- AI independently chooses descriptive filenames from actual contents. No mandatory convention or naming template; examples are illustrative. Preserve original filename and source bytes, editable output, correct extension and compatibility/collision safety. No invented missing details. Future ENEX migration preserves existing titles by default; optional naming preferences remain future work.

ADRs 014 and 016–020 record naming, schema, local storage, publication/recovery, duplicates and evidence decisions. Production filesystem layout, shared/private iCloud boundaries and rich-note format remain provisional. No architectural substitution, dependency installation, Ollama or cloud AI was introduced.

## Schema and lifecycle

See [DataModel.md](DataModel.md) for the complete field table and evolution strategy. Metadata JSON is authoritative, dates use UTC ISO 8601 for timestamps and explicit precision for document dates; monetary values use decimal strings. Unknown schema versions are preserved with warnings, not rewritten. Initial support is PDF only; optional fields remain absent when unavailable. Revisions provide ancestry information, not a complete historical record archive.

```text
pendingImport → readyForAnalysis → processing → awaitingReview → approved
                               ↘ failed → retry processing or manual approval
reviewable states → cancelled → restore readyForAnalysis
```

Actual failure branches also cover interrupted/partial copying. Startup returns interrupted processing to a retryable state and flags incomplete copies without deleting them. Only a prior explicit approval with complete verified transaction metadata permits recovery into approved storage. Suggested and approved fields never share mutable storage. A saved original can be reopened after application termination/relaunch.

## Exact storage location and layout

Default sandboxed application root:

`/Users/bill/Library/Containers/local.docvault.app/Data/Library/Application Support/DocVault/LocalTestLibrary/`

The app displays its actual runtime path. Show in Finder reveals the root; Finder → Go → Go to Folder can also open the path. This is outside Git and iCloud. Native tests use the separate `.../DocVault/UITestLibraries/<UUID>/` roots; service tests use unique temporary directories. See [LocalTestLibrary.md](LocalTestLibrary.md) for the full layout and recovery rules.

```text
LocalTestLibrary/
├── library.json                 # local-test marker, version, UUID, demo notebook IDs/names
├── .writer.lock
├── staging/<document-UUID>/
│   ├── original.pdf
│   ├── metadata.json
│   └── extracted-text.json      # optional; checksum is in metadata
├── transactions/<attempt-UUID>/ # only incomplete/conflicting attempts remain
└── documents/<document-UUID>/
    ├── <AI-or-user-name>.pdf
    ├── metadata.json
    └── extracted-text.json      # optional
```

Stage originals remain after approval as recoverable copies and are not listed as second saved documents. No automatic cleanup or permanent deletion was added. Original filenames stay in metadata even when approved copies use another descriptive name. Identical descriptive names are safe in different UUID directories; an occupied destination is never overwritten.

## Evidence validation findings

The prior excerpt contained 44 characters, no line break, no page claim and no length-limit violation. It had no exact page-text match, but matched both page 1 and page 2 after whitespace normalization. This identifies whitespace/extraction formatting as the cause of that run's warning; paraphrasing or fabrication is not indicated by that result. No bill text or excerpt was exposed in this investigation's output.

Validation now distinguishes exact, whitespaceNormalized, unverified and missing. Matched pages are reported; incorrect claimed pages remain unverified. Whitespace is the only normalization: no semantic paraphrase matching or automatic quote repair. Cached verification is recomputed against checksummed extracted page text on recovery; corrupted derived text cannot retain a matched flag. Source-byte integrity is checked independently. A match is not factual proof, and evidence warnings do not fail import or block a deliberate human filing decision.

## Build verification

Native Debug build passed using Xcode 27.2/SDK 27.2, macOS 26 deployment target and Apple Silicon destination. Final native test builds used local ad-hoc signing; no paid team or new entitlements were needed. Project/entitlement property-list validation and Git whitespace checks passed.

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build
```

## Automated package tests

```sh
swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild
```

Actual final result: **42 test definitions passed**, 0 failures: 16 Core, 26 Services. Parameter expansion gives **51 invocations** (nine filename cases and two publication checkpoints). Includes all existing package regressions.

| Requested coverage | Actual test evidence |
|---|---|
| Serialization, schema versions, optional date/money, original name | Full round-trip, future/invalid-schema rejection, precision/value tests |
| Filename safety, extension and collisions | Unicode/byte-budget/sanitization, case/normalization collisions, same approved names in separate UUIDs |
| SHA-256 and original integrity | Published abc vector; import, approval and reopen bytes/hash checks; corruption rejection |
| Exact duplicates | Duplicate-choice exception identifies existing item; explicit keep separate; different bytes/same name preserved |
| Inbox persistence and restart | Restored drafts, status, source bytes, extracted text, suggestions and evidence |
| Interrupted import/processing | Partial incoming copy retained/failed; processing resets to ready and retries |
| Failed/unavailable AI and reanalysis | Injected deterministic provider failure/unavailability/success; manual filing; human draft preserved |
| Suggested/approved separation | Original AI suggestion retained after human edits and approval |
| Approval/save/reopen | Store and native tests verify publication and post-relaunch reopening |
| Interrupted save | Faults before/after publication recover once; incomplete/corrupt transactions never appear saved |
| Evidence | Exact/whitespace/missing/paraphrased/fabricated/incorrect-page tests; corrupted derivative removes match status |
| Unsafe paths/no overwrites | Traversal, symlink, existing destination, single-writer lock, unrelated-root preservation, stale processing/revision rejection |
| Cancel/restore | Retained bytes/metadata survive restart and return to Inbox |

Initial validation found an existing-directory initialization error on reopen. It was corrected and all recovery tests pass. New error comparisons needed Equatable conformance during test compilation; final package compilation reports no warnings or errors.

## Native UI verification

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test
```

Combined suite passed: **2 tests, 0 failures, 95.180 seconds**. Diagnostic selection/extraction regression passed; new persistent workflow selected a synthetic PDF through the native picker, edited the filename/title, explicitly approved it, terminated/relaunched the app, selected Saved Documents and verified the saved fields and unchanged original bytes.

Early native runs saved correct bytes but failed an accessibility status assertion. macOS exposed the status through value as well as label; the test now handles both. Selection also ignores automatic nil resets during list section moves. The final layout follow-up caps the list width to keep detail fields usable and captures only the DocVault window. Its focused native save/reopen test also passed: 1 test, 0 failures, 39.239 seconds. Light-mode layout was inspected; dark mode and a full VoiceOver/keyboard audit are not claimed.

Nonfatal Xcode/App Intents metadata, debugger-version and UI display-manager messages remain in local logs. No build/test failures remain in the completed combined suite. Logs/result bundles/screenshots are ignored under .local/ and are not committed.

## Actual on-device AI regression

Synthetic-only diagnostic: model available, structured suggestion generated, **no validation issues**, 4.517050792 seconds including validation. Exact fictional output: [validation/PersistentMilestoneSyntheticAIResult.json](validation/PersistentMilestoneSyntheticAIResult.json). This confirms the existing real provider still runs; deterministic provider doubles test persistent failure/manual/retry paths. This milestone did not rerun personal bill inference or expose its metadata. The native persistent AI workflow awaits the user's interactive review; the native automated test intentionally files manually.

## Interactive acceptance steps

1. Open DocVault.xcodeproj, select DocVault / My Mac, Run. Use File → New Window if needed. The Test Library tab shows the isolated path; inspect it with Show in Finder.
2. Import a synthetic or fully redacted PDF. Verify its original filename, status and preview. Quit/relaunch before analysis: the Inbox item must remain.
3. Select Analyze / Reanalyze. Inspect/edit the filename, title, type, date/precision, billing month, test notebook, tags, merchant, amount/currency and summary. Unknown optional fields may remain empty. Date precision is enabled after entering a date; currency after entering an amount. AI currently generates the original diagnostic subset; other fields can be entered manually.
4. Inspect evidence status and matching pages; normalized match is not factual verification. Edits persist as review drafts; wait for Saving draft to finish before quitting. Reanalysis retains the draft; Use Latest AI Suggestions explicitly replaces it.
5. Test manual filing without analyzing or when AI is unavailable. The UI previews the sanitized approved filename. Choose Approve & Save only after review.
6. Quit/relaunch, select the Saved Documents item and verify the PDF opens. Inspect its descriptive PDF and metadata.json in Finder. Compare the original source separately; no source writes occur.
7. Reimport the same PDF: verify the duplicate dialog identifies the existing item. Cancel or intentionally Keep Separate Copy. A different PDF with the same original filename remains separate.
8. Import another synthetic PDF and Cancel Import. Confirm retention, relaunch, select Cancelled and Restore to Inbox. No permanent deletion occurs.
9. Use PDF Diagnostic to confirm the prior read-only workflow remains available.

## Limits and next decision

PDF only; extraction retains prior 50 MB / 32-page / 9,000-character model-input limits. OCR, long-document context management, production iCloud/sharing, migration, scanner/watch folders, search, full notebooks, rich notes and mobile are not implemented. Notebook choices are explicitly test data. Merchant/amount/document-date generation is not added to the initial provider schema; optional metadata/manual editing is supported.

Single foreground processing operation; cancellation is available between operations and restart recovers interruptions. No permanent delete, cleanup, backup/restore, saved-document revision editor or complete historical revision archive. Wait for pending draft writes before quitting; an abrupt termination can lose an edit not yet committed, while the last complete metadata/bytes remain recoverable. Process-interruption recovery was tested, not sudden power loss, disk exhaustion at every write, actively hostile same-user filesystem races or distributed conflicts. Do not use this as the sole store of production records.

Recommended next milestone, subject to approval: user acceptance of this workflow followed by OCR for image-only/mixed PDFs and extraction-quality/evidence refinement. Keep early ENEX and separate-Apple-ID sharing experiments on the risk backlog; any source samples or account/storage configuration require separate authorization. Stop here for review.

## Git and changed files

Baseline before this milestone: 9184843. This report and implementation are included in the milestone commit; exact commit identifier and final working-tree status are reported in the completion message and local Git history. No remote push occurred. Raw documents, runtime library files and .local/ output are excluded.

- `AGENTS.md`
- `CHANGELOG.md`
- `DocVault.xcodeproj/project.pbxproj`
- `DocVault/DocVaultApp.swift`
- `DocVault/LibraryView.swift`
- `DocVault/LibraryViewModel.swift`
- `DocVaultUITests/DocVaultUITests.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/AIDiagnostic.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/DocumentMetadata.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/EvidenceValidation.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/FilenamePolicy.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/InboxProcessor.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/LocalLibraryStore.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/PDFTextExtractor.swift`
- `Packages/DocVaultKit/Tests/DocVaultCoreTests/PersistentMetadataTests.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/LocalLibraryStoreTests.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/PDFTextExtractorTests.swift`
- `README.md`
- `TestFixtures/README.md`
- `docs/AI-Strategy.md`
- `docs/Architecture.md`
- `docs/ArchitectureDecisions.md`
- `docs/DataModel.md`
- `docs/LocalTestLibrary.md`
- `docs/PersistentInboxMilestone.md`
- `docs/Requirements.md`
- `docs/Roadmap.md`
- `docs/Security.md`
- `docs/TestingStrategy.md`
- `docs/UI-Design.md`
- `docs/validation/PersistentMilestoneSyntheticAIResult.json`
