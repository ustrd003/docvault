# DocVault development instructions

Authoritative record: docs/Requirements.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. Read these before changing scope. Update documentation and CHANGELOG.md with implementation milestones.

Current authorized milestone: persistent versioned metadata, recoverable Inbox, isolated local test storage, SHA-256 duplicates/integrity, approval/save/reopen and evidence validation. Preserve the working PDF diagnostic. AI independently proposes descriptive filenames; examples are illustrative, no mandatory naming convention. Keep original filename and original bytes; approved names are editable, extension-preserving and sanitized. Do not automatically file or discard documents. Stop after this milestone for review.

Default storage is the sandbox Application Support/DocVault/LocalTestLibrary, outside Git and iCloud. Native UI tests use separate UUID-named test roots. Use synthetic fixtures for tests; never commit supplied bills, extracted text or generated personal metadata. OCR, production iCloud/sharing, ENEX migration, scanners/watch folders, search, full notebook management, rich editing and mobile apps remain out of scope.

Approved: SwiftUI/AppKit, one Xcode project, one local Swift package (DocVaultCore and DocVaultServices), macOS 26 minimum subject to compilation, no external dependencies, SystemLanguageModel on-device only, portable versioned JSON, UUID identities, SHA-256, local rebuildable FTS5, separate suggested/approved metadata, private staging and persistent import lifecycle.

Obtain approval before major architecture changes, software/dependency installation, production storage/scanner changes, destructive production operations or remote pushes. Do not install Ollama. Never submit personal or sensitive documents to external development services. Use synthetic/redacted fixtures only; supplied documents may still contain visible personal information, so keep actual content and derived results local and uncommitted. No production content, credentials, local libraries or caches in Git.

Inspect before editing; preserve unrelated changes. Build/test meaningful changes, report actual results, update the backlog, and create meaningful local commits at validated milestones. No remote push is authorized. AI unavailability must not prevent navigation or manual workflows. Never silently discard/overwrite documents. Preserve original bytes and filenames in provenance.

Production filesystem layout, rich-note format and shared iCloud architecture remain provisional. Notebook hierarchy is a fixture, never application configuration. Unknown stack contents are not empty stacks.
