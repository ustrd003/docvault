# Requirements and traceability

Approved source: master initialization request and Sprint 1 Steps 1–3 approval. Status includes the authorized read-only PDF diagnostic follow-up; design/backlog is not implemented. IDs are stable and must not be renumbered.

| ID | Requirement | Status | Acceptance / evidence |
|---|---|---|---|
| FR-IMPORT-001 | File picker and drag-and-drop PDF import | partial | Read-only PDF picker/extraction implemented; drag/drop and durable import planned |
| FR-IMPORT-002 | Private staging; approved filing only after user review | planned | Cancel never creates an approved document |
| FR-IMPORT-003 | Persistent Inbox survives restart with pending, extracting, awaitingAI, processingAI, awaitingReview, approved, failed and cancelled states | design | Restart at every state; recover or retry safely |
| FR-IMPORT-004 | Preserve source bytes, original filename and import provenance | planned | Source/copy SHA-256 equality |
| FR-IMPORT-005 | Multiple watched folders, completed writes, deduplicated events, retries and PDF/JPEG/PNG/TIFF/HEIC | backlog | Partial-write and repeated-event integration tests |
| FR-IMPORT-006 | Universal manufacturer-independent capture; optional hardware-validated ImageCaptureCore | backlog | File capture works independently of scanner driver |
| FR-IMPORT-007 | iPhone Files/shared Inbox and optional Continuity Camera | backlog | Authorized capture reaches Inbox |
| FR-AI-001 | SystemLanguageModel on-device only, runtime readiness and manual fallback | implemented | Availability shown; no cloud client; app usable when unavailable |
| FR-AI-002 | Structured filename, type, billing period, notebook, tags and summary suggestions | implemented | Synthetic generation plus output validation |
| FR-AI-003 | All AI suggestions editable; approval before filing or creating notebooks | partial | Diagnostic output editable; filing review remains planned |
| FR-AI-004 | Track page, excerpt, explicit/inferred and missing/ambiguous values where practical; no invented evidence or confidence scores | design | Evidence references verified against source |
| FR-AI-005 | Distinguish document/import dates and billing period; unknown fields remain unknown | partial | Optional period and semantic synthetic validation |
| FR-AI-006 | Prefer existing notebook/tag IDs, bounded long-document context and untrusted-input isolation | partial | Synthetic allowed notebook check; long-document tests planned |
| FR-AI-007 | Optional future Ollama; individual features disableable; persistent resource-aware batch queue with pause/resume/progress | backlog | Restart/retry/concurrency tests; no installation authorized |
| FR-AI-008 | Migrated content AI enhancement is separate and opt-in | backlog | Migration retains original titles and metadata |
| FR-ORG-001 | Arbitrary UUID notebooks, nested stacks, tags, icons/colors, ordering, moves, rename, archive and annual creation | design | Rename preserves references; parent cycles rejected |
| FR-ORG-002 | Favorites, recent, Inbox, AI Review Queue, smart collections, archives and recoverable trash | backlog | Navigation and lifecycle acceptance tests |
| FR-ORG-003 | Preserve supplied hierarchy exactly; unknown stack contents remain unknown | fixture | Compare fixture names and unknown flags |
| FR-STORAGE-001 | Versioned portable JSON authoritative; UUID identities; originals and attachments recoverable in Finder | design | Metadata round-trip and independent recovery |
| FR-STORAGE-002 | SHA-256 exact duplicates; distinguish filename collisions, rescans and revisions; no silent discard/overwrite | design | Same bytes/different names and same names/different bytes tests |
| FR-STORAGE-003 | Local rebuildable SQLite FTS5; never sync a live database | design | Delete index and rebuild from files |
| FR-STORAGE-004 | User-selected iCloud production storage with separate Apple IDs and private/shared boundaries | provisional | Two-account permission/offline/conflict experiments |
| FR-STORAGE-005 | Safe updates, explicit conflicts, offline operation, placeholder download and observation/coordinated access | provisional | Concurrent revisions and interrupted writes recover |
| FR-STORAGE-006 | Evaluate human-readable notebook folders versus UUID layout; complete notebook-folder export | provisional | Rename/collision/Finder/backup comparison |
| FR-STORAGE-007 | Evaluate portable HTML rich notes, images, attachments and web clips; preserve unsupported sources | provisional | Rich-content round-trip and recovery |
| FR-MIGRATION-001 | ENEX notebook/bulk import preserves titles, dates, tags, rich content, resource names, URLs and supported metadata | backlog | Representative export comparison |
| FR-MIGRATION-002 | Preserve ENEX, separate stack mapping, disable external XML entities and unsafe HTML/extraction | backlog | Malicious fixture tests; no source mutation |
| FR-MIGRATION-003 | Resumable/idempotent dry run, progress, retry, count reconciliation and resource checksums | backlog | Interrupt/restart and source/destination reconciliation |
| FR-SEARCH-001 | Search titles, content, PDF/OCR, tags, notebook names, attachment names, summaries and metadata | backlog | Search fixture matrix |
| FR-SEARCH-002 | Filter notebook/stack/tag/type/date/merchant/archive/source and saved searches | backlog | Filter intersection tests |
| FR-UI-001 | Native SwiftUI/AppKit light/dark accessible interface, menus, keyboard, resizable three columns, context menus, multiselection and settings | partial | Bootstrap launch; complete UI acceptance later |
| FR-UI-002 | PDF viewing/manipulation, rich editor, images, attachments, metadata and editable review | backlog | Content-specific interaction tests |
| FR-SECURITY-001 | No document content sent to external AI; no sensitive log content; development uses synthetic/redacted fixtures | implemented | Provider/source review; no network client |
| FR-SECURITY-002 | Evaluate sandbox bookmarks, Keychain and optional Touch ID; Touch ID is not file encryption | design | Relaunch access and security review |
| FR-SECURITY-003 | Reject unsafe paths and extraction; production destructive operations need approval | design | Traversal and approval-boundary tests |
| FR-SECURITY-004 | Independent verified backups and restore; download placeholders; evaluate Synology | backlog | Restore offline and verify checksums |
| FR-QUALITY-001 | Maintainable native modular services reusable on future mobile platforms; no paid service/dependency requirement | implemented | Two library modules; dependency-free build |
| FR-QUALITY-002 | Support more than 5,000 notes and restartable resource-aware processing | backlog | Large synthetic library performance/recovery tests |
| FR-QUALITY-003 | Maintain authoritative docs, decisions, changelog, meaningful commits and actual test reports | implemented | Milestone record and clean Git status |
| FR-QUALITY-004 | No Evernote cancellation until validated migration and independent restore | backlog | Production readiness checklist |

## Nonfunctional requirements

| ID | Requirement | Verification |
|---|---|---|
| NFR-PRIVACY-001 | Local-only AI and synthetic development data | Provider review; no cloud fallback |
| NFR-INTEGRITY-001 | Original bytes preserved; never silently overwrite | SHA-256 and failure-injection tests, planned |
| NFR-PORTABILITY-001 | Recover without proprietary app/database | Files + JSON recovery/export, planned |
| NFR-RELIABILITY-001 | Recover imports, conflicts and failed saves | Restart and interruption matrix, planned |
| NFR-PERFORMANCE-001 | Scale beyond 5,000 notes without blocking UI | Establish measured baselines before setting budgets |
| NFR-ACCESSIBILITY-001 | Keyboard, VoiceOver, contrast and light/dark support | Native controls now; full audit planned |
| NFR-COMPATIBILITY-001 | macOS 26 minimum, validate API availability | Deployment-target build; macOS 26 runtime still needed |

## Current automated mapping

Core validation tests: FR-AI-002/005/006. Service tests: FR-AI-001/002, NFR-PRIVACY-001. UI launch test: FR-UI-001. Actual executions are recorded in Validation.md. Remaining acceptance tests are planned, not claimed as passing.

## Additional approved capture and demonstration requirements

| ID | Requirement | Status | Acceptance |
|---|---|---|---|
| FR-DEMO-001 | Separate synthetic demonstration/test libraries using fictional identities, accounts and amounts | Partial: fictional text fixture only | Never select production roots; inspect generated corpus |
| FR-DEMO-002 | Repeatable demo creation/reset including bills, receipts, statements and manuals | Planned after storage authorization | Deterministic manifest and guarded reset; production paths rejected |
| FR-CAPTURE-001 | Evaluate direct scanner discovery, USB/network, feeder/flatbed/duplex, resolution/color, multipage PDF and preview | Backlog | Actual hardware matrix |
| FR-CAPTURE-002 | Rotation, searchable PDF derivatives, blank-page detection, merge/split/reorder | Backlog | Page-order and original-byte preservation tests |
| FR-CAPTURE-003 | Future automatic/barcode separation and scanner buttons | Future | Hardware-specific acceptance |

## PDF diagnostic and naming refinement

| ID | Requirement | Status | Acceptance |
|---|---|---|---|
| FR-AI-009 | AI selects an appropriate descriptive filename; no mandated naming convention; user can edit | Implemented | Arbitrary safe descriptive filename passes; unsafe basename rejected |
| FR-PDF-001 | Read-only PDFKit text extraction preserves page association and source bytes | Implemented | Synthetic multipage extraction/byte tests; supplied PDF checksum before/after |
| FR-PDF-002 | Surface missing-text pages, locked/corrupt/oversized PDFs and context limits; no silent truncation | Implemented diagnostic limits | Missing-page/corrupt/page-count/input-size tests; OCR deferred |

PDF content is untrusted data, never user/developer instructions. Source excerpt matching is a basic check, not factual validation. Free naming supersedes the original exact expected filename example; it is not an acceptance constraint.
