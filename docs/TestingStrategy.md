# Testing strategy

Swift Testing covers Core and Services; XCTest covers macOS UI. Baseline unit tests reject traversal/control filenames, unknown notebook, malformed period, absent/mismatched evidence and excessive output. Verify valid synthetic metadata and JSON round-trip. Service tests exercise deterministic status mapping and fixture grounding without requiring a model. Live AI is an explicit diagnostic, not a nondeterministic mandatory unit test.

Integration tests later cover text/scanned/mixed PDFs, corrupt/password-protected input, page evidence, source/copy hashes, interrupted saves and Inbox recovery. UI tests now launch the app and inspect diagnostic controls without depending on model readiness; later exercise all 12 import-to-reopen acceptance criteria. No approval/saving behavior is claimed now.

AI evaluation separates structural validation from field grounding. Record actual output and duration; missing fields or errors remain visible. No exact-summary assertion. Manual native-app smoke checks include availability, refresh, inference, editable fields, failure recovery, light/dark, keyboard and VoiceOver.

Before production: malicious XML/HTML/path fixtures, full-index rebuild, >5,000-note performance, resumable migration reconciliation, two-account/offline iCloud conflicts, placeholder handling and independent backup restore. Set measured performance budgets rather than inventing targets. Actual commands/results/limitations belong in Validation.md.
