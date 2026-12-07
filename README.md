# DocVault

Native, local-first macOS document management to replace Evernote. Sprint 1 Steps 1–3 are complete. The authorized follow-up adds read-only local PDF analysis. Persistent import/filing is not implemented.

## Build and test

Requires Xcode 27.2 (validated environment), macOS 26 or later, and Swift 6. No external dependencies.

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGNING_ALLOWED=NO build
swift test --package-path Packages/DocVaultKit
swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic
```

Open `DocVault.xcodeproj` in Xcode, select the DocVault scheme and My Mac, then Run. The app shows actual local model availability. Choose Run Synthetic AI Test to generate metadata from the fictional water bill. The output is editable for inspection, and the app does not file documents. Refresh Availability retries the readiness check. There is no cloud fallback or remote model client.

UI tests: `xcodebuild -project DocVault.xcodeproj -scheme DocVault -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test`. A graphical login session and macOS automation permissions may be needed. See docs/Validation.md for actual results.

## Project record

Start with docs/Requirements.md, docs/Architecture.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. TestFixtures contains fictional content only. Development via Codex is separate from the application's on-device processing; do not supply sensitive documents to development services.

## Test a PDF locally

Run the app in Xcode. Choose **Choose PDF…**, select a downloaded PDF, inspect its extraction status, then choose **Analyze Selected PDF**. AI selects an appropriate descriptive filename without a required title/date pattern. Review and edit every suggestion; no file is renamed or filed. Use **Run Synthetic AI Test** to return to the fictional example. Notebook suggestions currently use demo choices.

Text-layer PDFs only; missing-text pages require OCR, which is not implemented yet. Diagnostic limits: 50 MB / 32 pages / 9,000 source characters. Long inputs are rejected without truncation. See docs/PDFDiagnostic.md for actual results and limitations. Keep actual bills and raw diagnostic output outside Git.

For a local command-line test: `swift run --package-path Packages/DocVaultKit docvault-ai-diagnostic /absolute/path/to/bill.pdf`. This prints extracted metadata to the local terminal; do not paste sensitive output into development services.
