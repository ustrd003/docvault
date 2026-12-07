# DocVault

Native, local-first macOS document management to replace Evernote. Current milestone: Sprint 1 Steps 1–3 only. No production document handling is implemented.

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
