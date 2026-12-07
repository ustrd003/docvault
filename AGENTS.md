# DocVault development instructions

Authoritative record: docs/Requirements.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. Read these before changing scope. Update documentation and CHANGELOG.md with implementation milestones.

Current authorized work: V0.2 Increment 1 closeout and visual review only, approved against application baseline 367cc1d and documentation baseline 7c4c9fb. Increment 1 implements the native workspace, PDF controls, collapsible inspector, read-only existing notebooks, functional native Settings, isolated fictional demonstration library, regression/UI validation and actual screenshots. Preserve all processing, storage and diagnostic functionality. Freeze accepted built-in naming instructions. Do not implement notebook creation/rename, editable AI instructions, later increments or production storage. Preserve permanent AI Configuration requirements for Increment 3. Commit validated work locally, do not push, and stop for visual review after Increment 1. Unperformed interactive tests remain unverified.

Default storage remains sandbox Application Support/DocVault/LocalTestLibrary, outside Git and iCloud. Native UI tests use UUID-named test roots. Use synthetic fixtures only for tests/benchmarks; never commit personal documents or personal AI results. No software/dependency installation. Production iCloud/sharing, migration, scanners/watch folders, full-text search, searchable PDF generation, notebook management, rich notes and mobile remain out of scope.

Approved: SwiftUI/AppKit, one Xcode project, one local Swift package (DocVaultCore and DocVaultServices), macOS 26 minimum subject to compilation, no external dependencies, SystemLanguageModel on-device only, portable versioned JSON, UUID identities, SHA-256, local rebuildable FTS5, separate suggested/approved metadata, private staging and persistent import lifecycle.

Obtain approval before major architecture changes, software/dependency installation, production storage/scanner changes, destructive production operations or remote pushes. Do not install Ollama. Never submit personal or sensitive documents to external development services. Use synthetic/redacted fixtures only; supplied documents may still contain visible personal information, so keep actual content and derived results local and uncommitted. No production content, credentials, local libraries or caches in Git.

Inspect before editing; preserve unrelated changes. Build/test meaningful changes, report actual results, update the backlog, and create meaningful local commits at validated milestones. No remote push is authorized. AI unavailability must not prevent navigation or manual workflows. Never silently discard/overwrite documents. Preserve original bytes and filenames in provenance.

Production filesystem layout, rich-note format and shared iCloud architecture remain provisional. Notebook hierarchy is a fixture, never application configuration. Unknown stack contents are not empty stacks.
