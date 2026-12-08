# DocVault

The V0.2 Increment 1 workspace replaces the prototype tabs with native library navigation, a filename-first list, PDF controls and a collapsible metadata inspector. Storage is still an isolated local test library, not production iCloud storage. Open **Developer Tools → PDF Diagnostic** for the standalone diagnostic or **Fictional Demonstration Library** for five isolated fictional documents. **DocVault → Settings…** provides workspace/appearance preferences and library information; AI Configuration adds eight private instruction editors with explicit Save/Revert and default restoration; later sections are marked planned. See [Increment 3 validation report](docs/V02Increment3.md). Basic notebook management adds persistent create/rename, actual notebook assignment and explicit single approved-document moves; see [Increment 2 report](docs/V02Increment2.md). See the historical [Increment 1 report](docs/V02Increment1.md) and current [visual/usability refinement report](docs/V02Increment1Refinement.md).


Native, local-first macOS document management to replace Evernote. Local test milestone: persistent PDF Inbox, selective native Vision OCR, on-device AI review and explicit approval/save/reopen, alongside a secondary PDF Diagnostic window. Production storage remains provisional.

## Build and test

Requires Xcode 27.2 (validated environment), macOS 26 or later, and Swift 6. No external dependencies.

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGNING_ALLOWED=NO build
swift test --package-path Packages/DocVaultKit
swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic
```

Open `DocVault.xcodeproj` in Xcode, select the DocVault scheme and My Mac, then Run. Developer Tools → PDF Diagnostic shows actual local model availability. Choose Run Synthetic AI Test to generate metadata from the fictional water bill. The output is editable for inspection, and this diagnostic window does not file documents. The library workspace supports explicit local approval and filing. Refresh Availability retries the readiness check. There is no cloud fallback or remote model client.

UI tests: `xcodebuild -project DocVault.xcodeproj -scheme DocVault -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test`. A graphical login session and macOS automation permissions may be needed. See docs/Validation.md for actual results.

## Project record

Start with docs/Requirements.md, docs/Architecture.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. TestFixtures contains fictional content only. Development via Codex is separate from the application's on-device processing; do not supply sensitive documents to development services.

## Test a PDF locally

Run the app in Xcode and open **Developer Tools → PDF Diagnostic**. Choose **Choose PDF…**, select a downloaded PDF, inspect its extraction status, then choose **Analyze Selected PDF**. AI selects an appropriate descriptive filename without a required title/date pattern. Review and edit every suggestion; no file is renamed or filed. Use **Run Synthetic AI Test** to return to the fictional example. Notebook suggestions currently use demo choices.

Native, scanned and mixed PDFs are supported through the selected extraction mode. Diagnostic limits: 50 MB / 32 pages / 9,000 source characters. Long inputs are rejected without truncation. See docs/PDFDiagnostic.md for actual results and limitations. Keep actual bills and raw diagnostic output outside Git.

For a local command-line test: `swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic /absolute/path/to/bill.pdf`. This prints extracted metadata to the local terminal; do not paste sensitive output into development services.

## Persistent local test library

The default **Test Library** tab imports a verified copy into a recoverable Inbox. Analyze/Reanalyze is optional; edit metadata and choose **Approve & Save** to publish a saved PDF and portable JSON. Manual filing works without AI. Cancel Import retains the staged document under Cancelled; Restore returns it to Inbox. Identical content prompts a cancel/keep-separate choice. Saved Documents reopen after relaunch.

Default sandbox location on this Mac:

`/Users/bill/Library/Containers/local.docvault.app/Data/Library/Application Support/DocVault/LocalTestLibrary/`

The app displays its actual path and provides **Show in Finder**. This is outside Git and iCloud. UI tests use separate UUID-named roots. See docs/LocalTestLibrary.md and docs/PersistentInboxMilestone.md for layout, schema, exact results and interactive steps. AI chooses the name; no naming template is enforced. Existing files are never overwritten.

## OCR and extraction quality

Both Test Library and PDF Diagnostic now offer Automatic (default), Existing Text Only and Force OCR. Select English, French or both; requested OCR DPI is capped by a 2400-pixel maximum dimension. Inspect progress, selected native/OCR counts, warnings and Page extraction diagnostics. Cancel Processing/Extraction retains documents and completed page results. First Vision use can take substantially longer than subsequent pages; see the measured report.

Extract / Re-extract preserves your review draft and original PDF; saved PDFs can also receive new derived text without changing approved fields. Analyze may reuse a compatible completed extraction. Incomplete input requires an explicit confirmation; longer documents use bounded Quick/Deep requests with visible page coverage instead of silent truncation.

Generate synthetic fixtures with `swift TestFixtures/OCR/Generate.swift`. Run actual measurements with `swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic --ocr-benchmark /absolute/path/to/DocVault/TestFixtures/OCR/Generated --include-ai`. That command accepts only the marked fictional fixture directory; it prints synthetic transcripts/metrics locally. See docs/OCRMilestone.md.


## Quick and Deep Analysis

Quick is the default for routine filing. It samples useful identification pages, including the end of the document, and expands if needed. Deep submits all available extracted text in bounded requests. Select the mode before Analyze / Reanalyze. Coverage distinguishes extraction failures, omitted pages and unsuccessful AI requests; a completed analysis is not a factual-completeness guarantee. Expand Analysis provenance and findings to inspect source hashes, summaries, sections and conflicts. Existing review edits survive reanalysis; Use Latest AI Suggestions explicitly replaces them.

Cancel Processing retains checkpoints. Reanalyze with the same mode/extraction to resume completed chunks; changing the basis starts a new run. Cleanup Preview writes a local audit of safely identified superseded checkpoints and deletes nothing. Originals, drafts, current/analysis basis, active/recoverable/cancelled and unknown artifacts remain protected.

For interactive testing import `TestFixtures/Analysis/Generated/short-utility-bill.pdf`, then `owners-manual.pdf`; compare Quick/Deep coverage, inspect evidence, edit a filename and reanalyze, cancel/resume, approve/relaunch/reopen and inspect Cleanup Preview. Extraction remains bounded at 50 MB / 256 pages. See docs/LongDocumentMilestone.md for actual results, known limitations and remaining V0.1 acceptance gates.


## V0.1 descriptive naming correction

Analyze/Reanalyze now prioritizes product/model, service/subject, purpose, issuer and applicable source dates rather than generic headings. Names remain independently chosen and editable; there is no required naming template. A weak name can trigger one optional local naming request, with source checks and visible review warnings. Inspect Analysis provenance and findings for the refinement audit. Existing review edits and approved filenames stay unchanged. To apply a new suggestion to an existing draft, explicitly choose Use Latest AI Suggestions; a saved document is not renamed automatically. See docs/FilenameAcceptance.md for actual synthetic before/after results and local retesting steps. V0.2 Increment 1 engineering is accepted; the focused workspace refinement preserves these naming instructions.


## Current status — December 7, 2026

The user accepts 367cc1d as the V0.1 application baseline and current naming as sufficient. Built-in naming refinement is frozen. See docs/V01Closeout.md for recorded evidence and unverified interactive checks; acceptance does not imply tests that were not performed. User-configurable AI instructions are a permanent planned requirement in docs/AIConfiguration.md. The V0.2 workspace/Settings proposal and wireframes are in docs/V02DesignPlan.md. Increment 1 engineering is accepted at f7c3bd4 / documentation 414b195; the focused refinement is accepted at 719c077. Increment 2 basic notebook management is authorized; editable AI instructions remain gated for Increment 3. No live personal prompt configuration belongs in Git.
