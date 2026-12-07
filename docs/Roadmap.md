# Roadmap and backlog

Current authorized work: V0.1 filename acceptance correction; baseline 6d88df2. V0.2 remains blocked pending user review and actual-document retesting. See LongDocumentMilestone.md for validation. Stop after this local milestone for review. V0.1 acceptance and production UI are subsequent gates. Production iCloud/sharing, migration, scanner/watch-folder integration, search/searchable derivatives, full notebooks/rich notes/mobile remain excluded.

| Priority | Item | Status / gate |
|---|---|---|
| P0 | Project record, requirement IDs, ADRs and initial commit | Completed; see Validation.md |
| P0 | Native app + package + unit/service/UI test infrastructure | Completed; see Validation.md |
| P0 | Runtime availability and synthetic structured AI diagnostic | Completed; see Validation.md |
| P1 | Persistent Inbox model, versioned metadata and safe storage | Implemented locally; see PersistentInboxMilestone.md |
| P1 | PDF text diagnostic / full import and OCR | Persistent PDF picker and page-level OCR implemented; see OCRMilestone.md |
| P1 | Editable review, approval, save, hashes and reopen | Implemented for local PDF test library; production use remains gated |
| P1 | Representative ENEX validation | Early risk experiment; sample authorization needed |
| P1 | Two-account iCloud experiment | Early risk experiment; setup authorization needed |
| P2 | Human-readable storage/export comparison | Before production layout decision |
| P2 | Reproducible demo-library create/reset tooling | Before persistence demo; synthetic-only paths with safeguards |

Provisional releases: V0.1 foundation/AI; V0.2 native three-column interface; V0.3 organization; V0.4 migration; V0.5 capture; V0.6 search/batch; V0.7 rich notes; V0.8 sharing; V0.9 security/backup/performance; V1.0 validated migration and replacement; V1.1 mobile. Migration and sharing experiments must happen early rather than waiting for their implementation releases.

Outstanding: production layout, shared/private permission model, note format/editor, staging/cancel retention policy, evidence UX, conflict resolution/revision format, backup target, signing/distribution. No paid membership or external dependencies authorized.

## Next decisions after long-document review

- V0.1 acceptance: user-run short/long native/OCR workflows; Quick/Deep coverage and evidence quality; unavailable AI/manual path; cancel/restart/retry; original integrity, duplicates and approved reopening; light/dark usability.
- Review conservative retention preview and measured performance; no deletion or automatic retention is authorized. Production corpus quality, table/layout fidelity and older macOS fallback budgeting remain unverified.
- Approve production interface work separately after V0.1 acceptance. Signing/distribution, production storage and backup decisions remain open.
- Keep early ENEX and two-Apple-ID shared-folder experiments on the risk backlog; do not import personal exports or modify storage/account configuration without authorization.
- Searchable PDF derivatives remain future work and must preserve originals. No production migration, scanner configuration or mobile implementation is authorized by this milestone.


V0.1 naming acceptance: specific source-grounded filenames and correct period/date roles, evaluated across 21 fictional documents. See FilenameAcceptance.md. User retests the actual Navimow/Rhythm PDFs locally; no personal files are imported into development fixtures. No V0.2 interface work is included.
