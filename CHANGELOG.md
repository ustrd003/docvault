# Changelog

## Unreleased — Read-only PDF AI diagnostic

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
