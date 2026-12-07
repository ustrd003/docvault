# Testing strategy

Swift Testing covers Core and Services; XCTest covers macOS UI. Baseline unit tests reject traversal/control filenames, unknown notebook, malformed period, absent/mismatched evidence and excessive output. Verify valid synthetic metadata and JSON round-trip. Service tests exercise deterministic status mapping and fixture grounding without requiring a model. Live AI is an explicit diagnostic, not a nondeterministic mandatory unit test.

Integration tests later cover text/scanned/mixed PDFs, corrupt/password-protected input, page evidence, source/copy hashes, interrupted saves and Inbox recovery. UI tests now launch the app and inspect diagnostic controls without depending on model readiness; later exercise all 12 import-to-reopen acceptance criteria. No approval/saving behavior is claimed now.

AI evaluation separates structural validation from field grounding. Record actual output and duration; missing fields or errors remain visible. No exact-summary assertion. Manual native-app smoke checks include availability, refresh, inference, editable fields, failure recovery, light/dark, keyboard and VoiceOver.

Before production: malicious XML/HTML/path fixtures, full-index rebuild, >5,000-note performance, resumable migration reconciliation, two-account/offline iCloud conflicts, placeholder handling and independent backup restore. Set measured performance budgets rather than inventing targets. Actual commands/results/limitations belong in Validation.md.

## Read-only PDF diagnostic follow-up

Additional Core tests: free descriptive naming, arbitrary-document validation independent of synthetic truth, empty/oversized/bad-context rejection. Services integration tests generate fictional PDFs to check page order/text, byte preservation, blank-page reporting, corrupt-file rejection and page limits. UI test opens/cancels the native picker, selects a generated fictional PDF and verifies extraction status. Live user-document inference runs only locally with raw output ignored; record aggregate availability/timing/check counts and byte integrity, not document content. See PDFDiagnostic.md.

## Persistent Inbox milestone

Core tests cover complete schema round-trip, future version rejection, original/suggested/approved separation, real calendar precision, decimal amounts, filename sanitation/Unicode/byte limits, collisions and exact/normalized/unverified/missing evidence. Services tests use only temporary synthetic libraries: hash vector, duplicate choices, same-name distinct documents, original integrity, durable Inbox/drafts, unavailable/failed AI, reanalysis, manual approval, saved reopen, processing interruption, before/after-publication fault injection, incomplete transactions, corrupt bytes, invalid schema, cancellation/restore, stale result/revision rejection and unsafe path/symlink/writer-lock rejection. Derived-text corruption must remove cached evidence verification while retaining original access.

Native tests retain diagnostic picker/extraction coverage and add import → edit → manual approval → process termination/relaunch → saved reopen with unchanged source bytes. They use separate UUID test roots, not the default interactive test library. Live model generation remains an explicit synthetic diagnostic rather than a nondeterministic unit-test prerequisite. Fault injection tests simulate process interruptions, not sudden power loss or iCloud behavior. Actual final runs belong in PersistentInboxMilestone.md.

## OCR milestone verification

Deterministic tests cover weak/nonempty layer heuristics, mode decisions through a recognizer double, page ordering, serialized v2/legacy v1 artifacts, source/configuration/engine cache keys, explicit missing-page text, OCR evidence provenance, partial-analysis consent, bounded long-document behavior, checkpoint restart, saved-PDF derivative updates and draft preservation. Original PDF hashes are checked throughout.

Actual Vision tests use committed generated fictional PDFs: image-only bills, mixed native/scanned pages, 90/180/270-degree rotations, 55-DPI receipt, blank page, damaged and misleading layers, French/English language selections and a 24-page mixed document. Recognition is assessed against known terms and ordering without exact whitespace/formatting comparisons. Term recognition is a small fixture check, not a general OCR accuracy score. Injected failures and actual Vision-request cancellation are separately tested; zero-page files are rejected by this SDK as unreadable before page inspection.

Native UI tests retain both previous regressions and add Auto OCR → Existing Text Only re-extraction while preserving a manually edited filename. Window-only screenshots and fixtures are visually inspected. The CLI synthetic benchmark records actual transcripts, native/render-OCR/total durations, process resident high-water usage, and an explicit scripted import/extract/local-AI/approve/save/reopen flow. Benchmark runs are separate from the UI suite; report first-use and warm results, not unsupported averages/throughput claims. See OCRMilestone.md and docs/validation/OCRBenchmark.json.
