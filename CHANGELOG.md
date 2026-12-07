# Changelog

## Unreleased — OCR and extraction quality

- Added per-page native quality checks and selective local Vision OCR, with Automatic/Existing Text Only/Force OCR and English/French settings.
- Added bounded page rendering, geometry-based orientation/order, overlapping OCR strips and actual recognition-confidence diagnostics.
- Added progress/cancellation, immutable per-page checkpoints, cache validation and schema v1-compatible artifact v2 persistence.
- Preserved review drafts and approved metadata; added saved-PDF derivative re-extraction, explicit partial-AI consent and bounded page context plans.
- Added repeatable fictional fixtures, actual Vision integration tests, native mode/rerun coverage and measured OCR/end-to-end benchmarks.
- Originals remain byte-identical; searchable PDF generation and production storage remain deferred.

## Persistent Inbox and local test library

- Added schema v1 document metadata with original provenance, optional dates/amounts, revisions and separate suggested/review-draft/approved fields.
- Added durable staging, exact-duplicate choices, processing recovery, retries, cancellation/restoration and manual filing.
- Added verified approval transactions, safe names, UUID collision isolation and saved-document reopening.
- Added minimal native Inbox/Saved UI with PDF preview and persisted review drafts; retained PDF Diagnostic tab.
- Recorded AI-independent naming: no mandatory templates, examples illustrative, editable safe extension-preserving names, no invented details, migration titles preserved.
- Reproduced the earlier evidence issue as whitespace differences; added explicit normalized/unverified statuses and recovery-time revalidation.
- Added synthetic integrity, recovery, schema, duplicate, evidence and native workflow tests.

## Read-only PDF AI diagnostic

- Added user-selected read-only PDF access and page-aware PDFKit extraction.
- Generalized the on-device diagnostic to selected PDFs with visible input/evidence validation.
- AI chooses descriptive filenames without a fixed naming convention; removed exact-pattern checks.
- Added synthetic PDF extraction and naming regression tests, plus native picker UI coverage.
- Kept supplied bill and raw analysis outside Git; no OCR, persistent import or filing implemented.

## Sprint 1 Steps 1–3

- Established requirements, architecture decisions, environment record and backlog.
- Added a native SwiftUI bootstrap, local Swift package and baseline tests.
- Added explicit on-device model availability detection and synthetic structured-generation diagnostics.
- Production import, OCR, filing, search and synchronization are not implemented.
