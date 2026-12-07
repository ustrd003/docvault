# Sprint 1 Steps 1–3 validation

Executed on 2026-12-06, America/Chicago, using the environment recorded in Environment.md. Only synthetic input was used. No software installation, production document access, iCloud/scanner modification or remote Git push occurred.

## Application build

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGNING_ALLOWED=NO build
```

BUILD SUCCEEDED. macOS 26.0 deployment target compiled with SDK 27.2. This validates API compilation, not execution on an actual macOS 26 system. Active-architecture builds are configured for this prototype; Intel distribution was not validated. No paid developer membership was used.

Initial attempts: sandbox cache access failed; tests/build were rerun with permission outside the sandbox. Package tools version changed from 6.0 to 6.2 because `.v26` requires PackageDescription 6.2. An initial dual-architecture app build failed to resolve arm64 package modules for x86_64; active-architecture configuration and an explicit native destination resolved it. These failures are not counted as successful builds.

## Automated package tests

```sh
swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild
```

PASS: 7 Core test definitions (one parameterized across 9 unsafe filenames) and 2 Services tests. No failures. Core coverage: JSON round-trip, safe filenames, notebook/period validation, missing/false evidence, statement-versus-billing period, excessive/empty fields and explicit service-range evidence. Services: availability reason mapping and repository fixture/compiled sample parity. Swift Testing reports 9 test definitions; parameter expansion produces 17 test invocations. XCTest's separate zero-test preamble is not the Swift Testing result.

## Automated UI test and launch

```sh
xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .local/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO test
```

TEST SUCCEEDED: 1 XCTest, 0 failures, final test 3.986 seconds. Native app launched, accessibility exposed model status and both diagnostic actions, and app terminated successfully. Locally ad-hoc signed, no developer-team provisioning required for this run. This test does not click the live AI action and does not constitute a visual, VoiceOver or complete keyboard audit.

## Foundation Models runtime and inference

The compiled diagnostic runner calls the same AppleLocalAIProvider as the GUI. Actual readiness: available. The first sandboxed generation attempt failed with NSError after 0.0285 seconds even though readiness was available. A permitted execution outside the sandbox succeeded in 4.5222 seconds. It exposed a false negative in our synthetic evidence evaluator: an explicit June 1–30 service range was valid support but was rejected because the check expected the adjacent phrase June 2026. Corrected this evaluator and added a regression test.

Final independent inference: 4.142069 seconds including response mapping and validation, measured with ContinuousClock. Checks passed. Exact final report: validation/SyntheticAIResult.json.

| Field | Actual generated value |
|---|---|
| Filename | Water Bill - June 2026.pdf |
| Document type | Water Bill |
| Billing period | 2026-06 |
| Notebook | Bills 2026 |
| Tags | Water Usage; Billing Period |
| Summary | Water usage: 3,000 gallons |
| Evidence | Service period: June 1, 2026 through June 30, 2026 |

The summary is factual but terse. A single fixture/run does not establish production classification quality. Validation is not user approval. Source review confirms explicit SystemLanguageModel.default, no PrivateCloudComputeLanguageModel, network client, model tools or cloud fallback. No packet-level network audit was performed; on-device behavior relies on Apple's SystemLanguageModel contract.

## Warnings and limitations

Final Xcode run emitted: App Intents metadata extraction skipped because no AppIntents.framework dependency exists. The UI runner also emitted debugger-version lookup messages in an earlier run. Neither caused test failures. Restricted initial executions emitted cache, filesystem-event and simulator-service messages.

No PDF intake, OCR, persistent Inbox/library, checksums over imported documents, filing/reopening, FTS index, migration, scanner integration or synchronization is implemented. Only state/storage design is recorded. Synthetic demo PDFs and create/reset tooling await the storage milestone; the text fixture is repeatable now. Production layout, shared access, note format and macOS 26 runtime remain unverified.

## Interactive verification

1. Open DocVault.xcodeproj in Xcode; select DocVault / My Mac and Run. Automatic signing can be local; use Sign to Run Locally if Xcode requests a signing choice.
2. Check the model status; use Refresh Availability after Apple Intelligence/model readiness changes.
3. Expand Fictional source bill and inspect the June billing period and July statement date.
4. Choose Run Synthetic AI Test. Inspect outcome, measured duration, filename, period, notebook, tags, summary and excerpt. All generated fields are editable; changes rerun synthetic validation. Nothing is approved or filed.
5. If unavailable, inspect the reason and fictional source. If generation fails, retry interactively; there is no cloud fallback. No model assets/settings are changed automatically.

Local raw build/test logs and result bundles are under ignored .local/. Share only the committed synthetic report, never personal logs/content.
