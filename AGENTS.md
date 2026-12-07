# DocVault development instructions

Authoritative record: docs/Requirements.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. Read these before changing scope. Update documentation and CHANGELOG.md with implementation milestones.

Current authorized work: V0.1 acceptance correction for overly generic AI filenames, baseline 6d88df2. Strengthen flexible, source-supported naming priorities; evaluate conditional bounded refinement and useful Quick expansion; compare actual on-device before/after synthetic results. Preserve Quick/Deep, all source/evidence/metadata safeguards, manual drafts, approved names, OCR/storage/cancel/recovery and existing tests. No mandatory naming templates or V0.2 interface development. Commit validated changes locally, do not push, then stop for user review.

Default storage remains sandbox Application Support/DocVault/LocalTestLibrary, outside Git and iCloud. Native UI tests use UUID-named test roots. Use synthetic fixtures only for tests/benchmarks; never commit personal documents or personal AI results. No software/dependency installation. Production iCloud/sharing, migration, scanners/watch folders, full-text search, searchable PDF generation, complete notebooks, rich notes, full production interface and mobile remain out of scope.

Approved: SwiftUI/AppKit, one Xcode project, one local Swift package (DocVaultCore and DocVaultServices), macOS 26 minimum subject to compilation, no external dependencies, SystemLanguageModel on-device only, portable versioned JSON, UUID identities, SHA-256, local rebuildable FTS5, separate suggested/approved metadata, private staging and persistent import lifecycle.

Obtain approval before major architecture changes, software/dependency installation, production storage/scanner changes, destructive production operations or remote pushes. Do not install Ollama. Never submit personal or sensitive documents to external development services. Use synthetic/redacted fixtures only; supplied documents may still contain visible personal information, so keep actual content and derived results local and uncommitted. No production content, credentials, local libraries or caches in Git.

Inspect before editing; preserve unrelated changes. Build/test meaningful changes, report actual results, update the backlog, and create meaningful local commits at validated milestones. No remote push is authorized. AI unavailability must not prevent navigation or manual workflows. Never silently discard/overwrite documents. Preserve original bytes and filenames in provenance.

Production filesystem layout, rich-note format and shared iCloud architecture remain provisional. Notebook hierarchy is a fixture, never application configuration. Unknown stack contents are not empty stacks.
