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
| 014 | Accepted by user follow-up | AI independently chooses an appropriate descriptive filename from actual contents. No mandatory templates; examples are illustrative. Names remain editable; preserve source filename, correct extension, compatibility and collision safety. Never invent missing details. Migration titles remain unchanged by default. Optional user preferences may be evaluated later. |
| 015 | Accepted diagnostic milestone; extended by 016–020 | Extend the diagnostic with read-only PDF selection, page-aware PDFKit text extraction and on-device analysis. Add only user-selected read-only sandbox entitlement. Keep supplied PDF/output local; defer OCR and all durable filing. |

| 016 | Accepted milestone implementation | Schema v1 JSON with immutable import identity/provenance, separate suggested/review-draft/approved fields, optional partial dates/decimal amounts and UUID revision ancestry. Reject unsupported versions without rewriting. Original bytes are authoritative; extracted text is a checksummed derivative. |
| 017 | Accepted milestone implementation | Sandbox-local Application Support test root, UUID staging/document directories and a marked manifest. Advisory single-writer lock plus actor serialization. No live database or cloud changes. Production layout remains provisional. |
| 018 | Accepted milestone implementation | Write approval transaction outside documents/, verify hashes, then publish by same-volume directory rename. Only verified approved records appear saved. Startup reconciles complete approved transactions and interrupted processing; incomplete/conflicting files are retained with warnings. Staged originals remain after approval pending future cleanup policy. |
| 019 | Accepted milestone implementation | Exact SHA-256 matches require an explicit cancel/retain-copy choice. Same filenames can coexist in separate UUID directories; existing destinations are never replaced. Semantic duplicate/revision recognition deferred. |
| 020 | Accepted milestone implementation | Evidence has exact, whitespace-normalized, unverified or missing state plus matched pages. Normalize whitespace only; never silently convert paraphrases into quotations. Recompute matches from checksummed page text on recovery. Evidence failures warn and permit human approval; no automatic factual verification. |
