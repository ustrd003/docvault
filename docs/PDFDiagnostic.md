# Read-only PDF AI diagnostic

Authorized by the user's request to test a redacted PDF bill and subsequent clarification that AI should name documents appropriately without a prescribed naming convention. This extends the completed Steps 1–3 diagnostic only; no durable import, approval/filing, OCR, scanner or iCloud work is included.

## Behavior

Choose PDF opens a native PDF-only picker with user-selected read-only sandbox access. PDFKit extracts text on a worker task, preserving page numbers. Text and suggestions live in application memory only. No source rename/write occurs. Analyze Selected PDF calls the same explicit on-device SystemLanguageModel provider as the synthetic test. AI chooses a descriptive filename from source context; filename validation checks a safe PDF basename, not a fixed title/date sequence. Every proposed field remains editable and unapproved.

Notebook choices remain the small demo vocabulary, not a real library classification integration. The supplied personal hierarchy remains a fixture only. Missing/ambiguous billing month may be absent; a cross-month service interval is not itself an explicit single billing month. An excerpt check validates verbatim presence, not whether it establishes the proposed fact.

Limits: 50 MB, 32 pages and 9,000 extracted source characters. Input is rejected rather than silently truncated. Pages with no extracted text block analysis and report that OCR is required. Mixed text/image content on a nonempty page may still be incompletely extracted; visually compare with the source. OCR and comprehensive text-quality checks remain outstanding.

## Supplied PDF check — 2026-12-06 America/Chicago

- Source remained outside the repository. A customer name was still visible in the rendered first page; further content and raw AI output were kept local.
- Two pages with existing text: 1,224 and 2,529 characters. Combined page-labelled input: 3,769 characters. No OCR needed for this text-layer test; this does not certify complete extraction or redaction safety.
- On-device model available. Generated a structured suggestion in 6.596654792 seconds, including output validation.
- One validation issue: billing-period evidence was not a short verbatim match to source text. Human correction is required; this run is not recorded as passing metadata validation.
- Before/after SHA-256 equality: true. Original PDF unchanged.
- Raw report and runtime log are in ignored .local/ storage, not committed or quoted in project documentation. No cloud fallback or remote model client was used. No personal metadata is included in this report.

## Automated verification

Package command:

```sh
swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild
```

Passed: 10 Core and 6 Services test definitions, zero failures. One filename test has nine cases (24 expanded invocations total). New coverage: arbitrary safe descriptive names accepted without a convention; arbitrary-document validation does not apply synthetic truth; empty/oversized inputs; synthetic multipage PDF extraction and unchanged bytes; missing-text page reporting; corrupt PDF and >32-page rejection. Generated PDFs are temporary fictional data and removed after testing. Locked PDFs and the 50 MB size limit have handling but no dedicated regression test yet.

Native build/UI command:

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test
```

Final result: TEST SUCCEEDED, 1 UI test, zero failures, 41.853 seconds. It launches a fresh native window, opens/cancels the native picker, creates/selects a fictional PDF through that picker and verifies the extraction status and analysis action. Inference is not clicked by the UI test; the supplied-PDF diagnostic runner validates that service path separately. Build uses macOS 26 deployment target with SDK 27.2 and local ad-hoc signing.

Earlier UI attempts failed: one launched with no visible window; disabling persistence restoration and requesting New Window when necessary resolved test setup. A subsequent extraction assertion used an unsuitable selectable-text accessibility query; a plain status text and generic accessibility lookup resolved it. Final run still emitted nonfatal App Intents and display-manager messages. No app build errors remain.

## Changed files

- Application: DocVaultApp.swift and read-only entitlement.
- Core: DocumentAnalysisInput.swift, AI provider protocol and removal of filename-pattern evaluation.
- Services: PDFTextExtractor.swift and generalized AppleLocalAIProvider.
- Diagnostic CLI: optional PDF argument, checksum equality and structured local output.
- Tests: PDF extraction integration tests, naming/input regressions, native picker/extraction UI test.
- Project record: AGENTS.md, README, changelog, requirements, ADRs, AI strategy, UI/security/testing notes, fixture instructions, roadmap, architecture and this report.

## Interactive test

1. Open DocVault.xcodeproj, select DocVault / My Mac and Run. If no window is visible, use File → New Window.
2. Choose PDF, select the downloaded bill and inspect extraction status/text locally.
3. Choose Analyze Selected PDF. Review the proposed filename, metadata, duration and any issues. The name is a suggestion, not a template requirement.
4. Correct any fields; compare evidence with the PDF. Nothing is renamed, saved or filed.

Do not share raw bill content or generated personal metadata with external development services. Independent production storage, persistent Inbox, long-document processing, OCR and full filing remain future milestones requiring approval. Recommended next step is to review local output, then approve persistent metadata/Inbox and storage work separately.
