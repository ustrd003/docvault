# Architecture decisions

Accepted by user after discovery; production choices listed as provisional are not accepted implementations.

| ADR | Status | Decision, rationale and trade-off |
|---|---|---|
| 001 | Accepted | SwiftUI with AppKit bridges; native UX over a cross-platform web shell. Apple-platform coupling is intentional. |
| 002 | Accepted | One Xcode app and local Swift package with Core/Services. Avoid many micro-modules; split later only for demonstrated need. |
| 003 | Accepted | macOS 26 deployment target subject to compile/runtime validation. Avoid unnecessary 27-only APIs. |
| 004 | Accepted | SystemLanguageModel on-device only behind provider protocol. Unavailability yields manual fallback; no cloud API or Ollama installation. |
| 005 | Accepted | Versioned JSON/files authoritative, UUID identities, SHA-256 integrity, local rebuildable FTS5. More file coordination work than database-only authority, but portable recovery. |
| 006 | Accepted for prototype | UUID document directories and readable filenames. Production layout remains open; compare notebook folders and complete readable export. |
| 007 | Accepted | Separate suggested/approved metadata, durable private staging and persistent Inbox. More lifecycle state than ephemeral imports; necessary for recovery. |
| 008 | Accepted | Exact checksum duplicate detection initially. Filename equality is not identity; semantic rescans/revisions deferred, never silently discarded. |
| 009 | Accepted | Evidence where practical: page/excerpt/explicit-or-inferred/missing-or-ambiguous; no fabricated evidence or confidence scores. Excerpt matching does not prove a claim. |
| 010 | Provisional | Separate shared/private library roots. Requires two-account iCloud experiments; notebook ACLs cannot supersede filesystem permissions. |
| 011 | Provisional | HTML plus assets for rich notes. Compare ENEX fidelity, editor behavior and sanitization before selection. |
| 012 | Accepted | Synthetic committed development fixtures (user-supplied redacted samples remain uncommitted) and distinct demo/test libraries. App local AI privacy does not make Codex an on-device development service. |
| 013 | Accepted | Swift Testing for package unit/integration tests, XCTest UI tests. AI evaluations assert grounded fields rather than exact prose. |

| 014 | Accepted by user follow-up | AI chooses a descriptive document filename using source context, without a fixed naming convention. Validate safe PDF basename, not a mandated title/date sequence. User may edit it; no source rename occurs in the diagnostic. |
| 015 | Accepted by user follow-up | Extend the diagnostic with read-only PDF selection, page-aware PDFKit text extraction and on-device analysis. Add only user-selected read-only sandbox entitlement. Keep supplied PDF/output local; defer OCR and all durable filing. |
