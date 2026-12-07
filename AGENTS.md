# DocVault development instructions

Authoritative record: docs/Requirements.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. Read these before changing scope. Update documentation and CHANGELOG.md with implementation milestones.

Sprint 1 Steps 1–3 are complete. Current user-authorized follow-up: read-only local PDF selection, existing-text extraction and on-device AI testing with a supplied redacted bill. AI chooses appropriate descriptive filenames without a prescribed naming convention. Keep supplied PDFs, extracted text and AI results outside Git; use synthetic PDFs in automated tests. OCR, persistent storage/Inbox and approval/filing remain out of scope.

Approved: SwiftUI/AppKit, one Xcode project, one local Swift package (DocVaultCore and DocVaultServices), macOS 26 minimum subject to compilation, no external dependencies, SystemLanguageModel on-device only, portable versioned JSON, UUID identities, SHA-256, local rebuildable FTS5, separate suggested/approved metadata, private staging and persistent import lifecycle.

Obtain approval before major architecture changes, software/dependency installation, production storage/scanner changes, destructive production operations or remote pushes. Do not install Ollama. Never submit personal or sensitive documents to external development services. Use synthetic/redacted fixtures only; supplied documents may still contain visible personal information, so keep actual content and derived results local and uncommitted. No production content, credentials, local libraries or caches in Git.

Inspect before editing; preserve unrelated changes. Build/test meaningful changes, report actual results, update the backlog, and create meaningful local commits at validated milestones. No remote push is authorized. AI unavailability must not prevent navigation or manual workflows. Never silently discard/overwrite documents. Preserve original bytes and filenames in provenance.

Production filesystem layout, rich-note format and shared iCloud architecture remain provisional. Notebook hierarchy is a fixture, never application configuration. Unknown stack contents are not empty stacks.
