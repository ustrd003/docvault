# Environment

Discovery date: 2026-12-06 (America/Chicago). Local tools, not assumptions:

- MacBook Pro Mac15,6; Apple M3 Pro; 12 cores (6 performance/6 efficiency); 18 GB.
- macOS 27.2.1 build 26B131.
- Xcode 27.2 build 27B52 at /Applications/Xcode.app/Contents/Developer.
- Apple Swift 6.4.2; arm64 target; macOS SDK 27.2.
- Git 2.54.0 (Apple Git-157); initially main, no commits.
- FoundationModels SystemLanguageModel and structured generation interfaces present. PDFKit, Vision, ImageCaptureCore and CryptoKit SDK frameworks present.
- System sqlite3 compile options include ENABLE_FTS5. App-linked SQLite integration is future work.

Discovery Xcode queries returned filesystem-event/cache warnings under restricted execution. SDK presence does not establish on-device model readiness, successful signing or macOS 26 runtime compatibility. Build/test/runtime measurements are in Validation.md. No software installed or scanner/iCloud settings changed.
