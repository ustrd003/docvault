# DocVault development instructions

Authoritative product record: docs/Requirements.md, docs/ArchitectureDecisions.md and docs/Roadmap.md. Consult relevant sections before changing scope; do not repeatedly read unrelated sources. The efficiency guidelines below supersede previous extensive testing, documentation and validation requirements, including the Increment 3 prompt. Apply them immediately to the current increment and all future work. Preserve completed implementation and valid evidence; do not restart completed work.

Current state: Packages 1/2 accepted for development (6ff34af / 4f45c7e). Package 3 prepares DocVault 1.0.0 release candidate with explicitly confirmed production migration and standalone installation. No personal migration is authorized or executed. Preserve the v1.0.0-rc.1 baseline; focused rc.2 corrects production analysis failure recovery and own-write polling, with the initiating live cloud/model error still unconfirmed. A subsequent focused read-only investigation adds strictly verified, explicitly confirmed ancestor-version recovery; never execute it on production without explicit user approval. reserve v1.0.0 for Bill's manual production acceptance. Stop after Package 3; do not begin Version 2. Debug builds use isolated development libraries/preferences and cannot open production libraries. Actual iCloud/separate Apple IDs/NAS and routine UI acceptance remain manual; previous incomplete UI/accessibility findings remain unchanged. Release procedures: docs/Version1Setup.md.

Permanent future remote access is documentation/planning only: see docs/RemoteAccess.md, Requirements FR-REMOTE-001–012 and ADRs 044–049. Preserve planned iCloud-primary portable authority, independent/offline Mac operation and future authenticated/authorized NAS/web/iOS compatibility. No remote implementation, speculative abstractions/dependencies, NAS/Docker/iCloud configuration or internet exposure is authorized in V0.2. Existing development/visual-review approval gates remain unchanged.

Default storage remains sandbox Application Support/DocVault/LocalTestLibrary, outside Git and iCloud. Native UI tests use UUID-named test roots. Use synthetic fixtures only for tests/benchmarks; never commit personal documents or personal AI results. No software/dependency installation. Production storage beyond authorized Package 2, production migration beyond explicitly confirmed Package 3 wizard operations, capture beyond authorized V0.5.3, full-text search beyond authorized Package 1, searchable PDF generation, organization beyond accepted V0.3.2 and confirmed migration plans, rich-note features beyond Package 1 and mobile features beyond accepted capture remain out of scope.

Approved: SwiftUI/AppKit, one Xcode project, one local Swift package (DocVaultCore and DocVaultServices), macOS 26 minimum subject to compilation, no external dependencies, SystemLanguageModel on-device only, portable versioned JSON, UUID identities, SHA-256, local rebuildable FTS5, separate suggested/approved metadata, private staging and persistent import lifecycle.

Obtain approval before major architecture changes, software/dependency installation, production storage/scanner changes, destructive production operations or remote pushes. Do not install Ollama. Never submit personal or sensitive documents to external development services. Use synthetic/redacted fixtures only; supplied documents may still contain visible personal information, so keep actual content and derived results local and uncommitted. No production content, credentials, local libraries or caches in Git.

Inspect relevant code before editing and preserve unrelated changes. Use the focused implementation, validation and reporting approach below. No remote push is authorized. AI unavailability must not prevent navigation or manual workflows. Never silently discard/overwrite documents. Preserve original bytes and filenames in provenance.

Production filesystem layout, rich-note format and shared iCloud architecture remain provisional. Notebook hierarchy is a fixture, never application configuration. Unknown stack contents are not empty stacks.

## Development efficiency and credit conservation

- Focus on the requested functionality. Reuse existing components and tests wherever practical.
- Avoid unnecessary refactoring, abstractions, exploratory work and repeated inspection of unrelated source or documentation.
- Keep reasoning, progress updates and completion reports concise.

## Focused testing

- For Package 3 perform one successful Release build instead of Debug. Otherwise perform one successful Debug build after implementation; documentation-only edits do not require an application build.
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

## Accelerated Version 1 — strict credit conservation

Prioritize implementation over planning/reporting. Reuse accepted manual evidence; do not repeat successful capture, OCR, AI, filing, camera or migration tests. No full regressions, routine screenshots, benchmarks, accessibility audits, AI comparisons, unrelated refactoring or UI polishing. Consolidate build/test invocations and run only essential directly affected new-functionality tests. Bill performs routine manual UI acceptance. Preserve original/document integrity, immutable source provenance, manual metadata, migration/synchronization/recovery safeguards and privacy. Report unverified functionality honestly; keep documentation and completion reports brief.
