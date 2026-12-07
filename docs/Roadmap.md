# Roadmap and backlog

Sprint 1 Steps 1–3 completed. User-authorized follow-up: read-only PDF testing and AI-selected descriptive filenames without a fixed convention. PDF picker, existing-text extraction and on-device analysis implemented. OCR, persistence and approval/filing still require a later milestone.

| Priority | Item | Status / gate |
|---|---|---|
| P0 | Project record, requirement IDs, ADRs and initial commit | Completed; see Validation.md |
| P0 | Native app + package + unit/service/UI test infrastructure | Completed; see Validation.md |
| P0 | Runtime availability and synthetic structured AI diagnostic | Completed; see Validation.md |
| P1 | Persistent Inbox model, versioned metadata and safe storage | Next proposed milestone; approval required |
| P1 | PDF text diagnostic / full import and OCR | Read-only picker and extraction complete; persistent import and OCR remain planned |
| P1 | Editable review, approval, save, hashes and reopen | Later Sprint 1 work; approval required |
| P1 | Representative ENEX validation | Early risk experiment; sample authorization needed |
| P1 | Two-account iCloud experiment | Early risk experiment; setup authorization needed |
| P2 | Human-readable storage/export comparison | Before production layout decision |
| P2 | Reproducible demo-library create/reset tooling | Before persistence demo; synthetic-only paths with safeguards |

Provisional releases: V0.1 foundation/AI; V0.2 native three-column interface; V0.3 organization; V0.4 migration; V0.5 capture; V0.6 search/batch; V0.7 rich notes; V0.8 sharing; V0.9 security/backup/performance; V1.0 validated migration and replacement; V1.1 mobile. Migration and sharing experiments must happen early rather than waiting for their implementation releases.

Outstanding: production layout, shared/private permission model, note format/editor, staging/cancel retention policy, evidence UX, conflict resolution/revision format, backup target, signing/distribution. No paid membership or external dependencies authorized.
