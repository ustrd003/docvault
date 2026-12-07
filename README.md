# DocVault

Native, local-first macOS document management to replace Evernote. Local test milestone: persistent PDF Inbox, selective native Vision OCR, on-device AI review and explicit approval/save/reopen, alongside the PDF Diagnostic tab. Production storage remains provisional.

## Build and test

Requires Xcode 27.2 (validated environment), macOS 26 or later, and Swift 6. No external dependencies.

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGNING_ALLOWED=NO build
swift test --package-path Packages/DocVaultKit
swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic
```

Open `DocVault.xcodeproj` in Xcode, select the DocVault scheme and My Mac, then Run. The PDF Diagnostic tab shows actual local model availability. Choose Run Synthetic AI Test to generate metadata from the fictional water bill. The output is editable for inspection, and this diagnostic tab does not file documents. The Test Library tab supports explicit local approval and filing. Refresh Availability retries the readiness check. There is no cloud fallback or remote model client.

UI tests: `xcodebuild -project DocVault.xcodeproj -scheme DocVault -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test`. A graphical login session and macOS automation permissions may be needed. See docs/Validation.md for actual results.

## Project record

Start with docs/Requirements.md, docs/Architecture.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. TestFixtures contains fictional content only. Development via Codex is separate from the application's on-device processing; do not supply sensitive documents to development services.

## Test a PDF locally

Run the app in Xcode. Choose **Choose PDF…**, select a downloaded PDF, inspect its extraction status, then choose **Analyze Selected PDF**. AI selects an appropriate descriptive filename without a required title/date pattern. Review and edit every suggestion; no file is renamed or filed. Use **Run Synthetic AI Test** to return to the fictional example. Notebook suggestions currently use demo choices.

Native, scanned and mixed PDFs are supported through the selected extraction mode. Diagnostic limits: 50 MB / 32 pages / 9,000 source characters. Long inputs are rejected without truncation. See docs/PDFDiagnostic.md for actual results and limitations. Keep actual bills and raw diagnostic output outside Git.

For a local command-line test: `swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic /absolute/path/to/bill.pdf`. This prints extracted metadata to the local terminal; do not paste sensitive output into development services.

## Persistent local test library

The default **Test Library** tab imports a verified copy into a recoverable Inbox. Analyze/Reanalyze is optional; edit metadata and choose **Approve & Save** to publish a saved PDF and portable JSON. Manual filing works without AI. Cancel Import retains the staged document under Cancelled; Restore returns it to Inbox. Identical content prompts a cancel/keep-separate choice. Saved Documents reopen after relaunch.

Default sandbox location on this Mac:

`/Users/bill/Library/Containers/local.docvault.app/Data/Library/Application Support/DocVault/LocalTestLibrary/`

The app displays its actual path and provides **Show in Finder**. This is outside Git and iCloud. UI tests use separate UUID-named roots. See docs/LocalTestLibrary.md and docs/PersistentInboxMilestone.md for layout, schema, exact results and interactive steps. AI chooses the name; no naming template is enforced. Existing files are never overwritten.

## OCR and extraction quality

Both Test Library and PDF Diagnostic now offer Automatic (default), Existing Text Only and Force OCR. Select English, French or both; requested OCR DPI is capped by a 2400-pixel maximum dimension. Inspect progress, selected native/OCR counts, warnings and Page extraction diagnostics. Cancel Processing/Extraction retains documents and completed page results. First Vision use can take substantially longer than subsequent pages; see the measured report.

Extract / Re-extract preserves your review draft and original PDF; saved PDFs can also receive new derived text without changing approved fields. Analyze may reuse a compatible completed extraction. Incomplete input requires an explicit confirmation; oversized input is retained for manual filing with a page grouping plan instead of silent truncation.

Generate synthetic fixtures with `swift TestFixtures/OCR/Generate.swift`. Run actual measurements with `swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic --ocr-benchmark /absolute/path/to/DocVault/TestFixtures/OCR/Generated --include-ai`. That command accepts only the marked fictional fixture directory; it prints synthetic transcripts/metrics locally. See docs/OCRMilestone.md.
