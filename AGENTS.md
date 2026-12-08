# DocVault development instructions

Authoritative product record: docs/Requirements.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. Consult relevant sections before changing scope; do not repeatedly read unrelated sources. The efficiency guidelines below supersede previous extensive testing, documentation and validation requirements, including the Increment 3 prompt. Apply them immediately to the current increment and all future work. Preserve completed implementation and valid evidence; do not restart completed work.

Current state: Increment 4 accepted at 39be48e. Increment 5 — AI Instruction History and Portability is implemented and awaiting review. Native Settings browses archived revisions, compares categories with active text, confirms restores, exports active/optional history JSON, and previews/confirms imports. Reuse immutable archives and atomic publication; import/restore creates fresh local revisions and preserves existing archives and unsaved drafts. Four focused persistence tests, one successful Debug build and one isolated native screenshot are complete; no AI inference, OCR, full suites, audits or benchmarks were run. Previous incomplete UI validation/accessibility findings remain retained. No V0.3 Notebook Groups/Advanced Tags, per-notebook instructions, migration, synchronization, remote features or dependencies. Commit locally without push; stop for review.

Permanent future remote access is documentation/planning only: see docs/RemoteAccess.md, Requirements FR-REMOTE-001–012 and ADRs 044–049. Preserve planned iCloud-primary portable authority, independent/offline Mac operation and future authenticated/authorized NAS/web/iOS compatibility. No remote implementation, speculative abstractions/dependencies, NAS/Docker/iCloud configuration or internet exposure is authorized in V0.2. Existing development/visual-review approval gates remain unchanged.

Default storage remains sandbox Application Support/DocVault/LocalTestLibrary, outside Git and iCloud. Native UI tests use UUID-named test roots. Use synthetic fixtures only for tests/benchmarks; never commit personal documents or personal AI results. No software/dependency installation. Production iCloud/sharing, migration, scanners/watch folders, full-text search, searchable PDF generation, advanced notebook organization, rich notes and mobile remain out of scope.

Approved: SwiftUI/AppKit, one Xcode project, one local Swift package (DocVaultCore and DocVaultServices), macOS 26 minimum subject to compilation, no external dependencies, SystemLanguageModel on-device only, portable versioned JSON, UUID identities, SHA-256, local rebuildable FTS5, separate suggested/approved metadata, private staging and persistent import lifecycle.

Obtain approval before major architecture changes, software/dependency installation, production storage/scanner changes, destructive production operations or remote pushes. Do not install Ollama. Never submit personal or sensitive documents to external development services. Use synthetic/redacted fixtures only; supplied documents may still contain visible personal information, so keep actual content and derived results local and uncommitted. No production content, credentials, local libraries or caches in Git.

Inspect relevant code before editing and preserve unrelated changes. Use the focused implementation, validation and reporting approach below. No remote push is authorized. AI unavailability must not prevent navigation or manual workflows. Never silently discard/overwrite documents. Preserve original bytes and filenames in provenance.

Production filesystem layout, rich-note format and shared iCloud architecture remain provisional. Notebook hierarchy is a fixture, never application configuration. Unknown stack contents are not empty stacks.

## Development efficiency and credit conservation

- Focus on the requested functionality. Reuse existing components and tests wherever practical.
- Avoid unnecessary refactoring, abstractions, exploratory work and repeated inspection of unrelated source or documentation.
- Keep reasoning, progress updates and completion reports concise.

## Focused testing

- Perform one successful Debug build after implementation; documentation-only edits do not require an application build.
- Run only tests relevant to modified functionality. Add focused tests for important new behavior and reuse existing coverage instead of duplicating it.
- Use targeted native UI tests only when necessary. Do not automatically run complete package or native UI regression suites.
- Do not repeat successful tests unless subsequent changes affect their results.
- Run performance benchmarks only when changes materially affect performance. Do not repeat accessibility audits for every increment.
- For AI changes, prefer deterministic tests and limit actual model validation to one or two representative documents. Avoid repeated expensive AI and OCR operations.
- Reserve comprehensive regression testing for major release milestones, significant architectural changes or high-risk functionality.
- Migration, synchronization, security, backup and recovery changes still require appropriate targeted safety validation.
- If unusually extensive testing or investigation appears necessary, explain why and request approval before proceeding.
- Reuse completed evidence. Never claim that unperformed tests passed; retain known limitations and incomplete checks honestly.

## Documentation and completion

- Update only documentation directly affected by the implementation; avoid duplicating information across documents.
- Capture no more than one to three representative screenshots for significant UI changes. Do not create extensive galleries or separate validation reports unless requested.
- Routine increments need no separate extensive completion report. Summarize functionality implemented, tests/results, known issues or limitations, important architectural decisions (if any), and the Git commit identifier.
- Use a single local Git commit for implementation and documentation when practical. Do not push.

## Essential safeguards

Continue protecting original documents, approved metadata, user privacy and existing library contents. Preserve original integrity, manual approval, draft retention, on-device processing and manual workflows when AI is unavailable. These efficiency guidelines do not relax product scope or authorize milestones beyond the explicit current scope, migration, synchronization or remote implementation.
