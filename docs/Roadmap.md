# Roadmap and backlog

Current authorized milestone: persistent metadata, recoverable Inbox and isolated local test storage, preserving the working local AI diagnostic and free AI naming. Implemented and validated locally; see PersistentInboxMilestone.md. Stop for review after this milestone. OCR, production iCloud/sharing, migration, scanner/watch folders, search, full notebook management, rich notes and mobile remain excluded.

| Priority | Item | Status / gate |
|---|---|---|
| P0 | Project record, requirement IDs, ADRs and initial commit | Completed; see Validation.md |
| P0 | Native app + package + unit/service/UI test infrastructure | Completed; see Validation.md |
| P0 | Runtime availability and synthetic structured AI diagnostic | Completed; see Validation.md |
| P1 | Persistent Inbox model, versioned metadata and safe storage | Implemented locally; see PersistentInboxMilestone.md |
| P1 | PDF text diagnostic / full import and OCR | Persistent PDF picker/extraction implemented; OCR remains planned |
| P1 | Editable review, approval, save, hashes and reopen | Implemented for local PDF test library; production use remains gated |
| P1 | Representative ENEX validation | Early risk experiment; sample authorization needed |
| P1 | Two-account iCloud experiment | Early risk experiment; setup authorization needed |
| P2 | Human-readable storage/export comparison | Before production layout decision |
| P2 | Reproducible demo-library create/reset tooling | Before persistence demo; synthetic-only paths with safeguards |

Provisional releases: V0.1 foundation/AI; V0.2 native three-column interface; V0.3 organization; V0.4 migration; V0.5 capture; V0.6 search/batch; V0.7 rich notes; V0.8 sharing; V0.9 security/backup/performance; V1.0 validated migration and replacement; V1.1 mobile. Migration and sharing experiments must happen early rather than waiting for their implementation releases.

Outstanding: production layout, shared/private permission model, note format/editor, staging/cancel retention policy, evidence UX, conflict resolution/revision format, backup target, signing/distribution. No paid membership or external dependencies authorized.
