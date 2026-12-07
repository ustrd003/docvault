# Roadmap and backlog

Current authorized work: V0.1 closeout and V0.2 interface/Settings discovery/design. User accepts 367cc1d as the application baseline and built-in naming as sufficient. Stop naming refinement. Remaining naming limitations are accepted prototype limitations; unrecorded interactive cases remain unverified. V0.2 design may proceed, but application source implementation requires approval of V02DesignPlan.md.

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

## V0.1 closeout

See V01Closeout.md. Record accepted naming and existing automated evidence without inventing actual-document, accessibility, light/dark or macOS 26 runtime signoffs. No public distribution package/tag, production migration or new naming experiments are included in this documentation session.

## V0.2 proposed increments — approval required

1. Native workspace/navigation/list/PDF and collapsible metadata inspector; preserve existing local processing/review behavior and diagnostics.
2. Basic notebook creation/rename (user-selected scope): persistent UUID catalog, no file renames, consistent UI/provider context and compatibility.
3. Native AI Configuration: all eight editors, portable versioned data, factory defaults/restore, protected policy, budget validation, provenance/hash and checkpoint invalidation. Basic editing/default restore first; preserve immutable revisions immediately.
4. Non-destructive on-device selected-document testing and current/modified side-by-side comparison.
5. History/rollback and import/export previews; later optional per-notebook instructions and personal terminology/naming preferences.

Steps 1–3 are the proposed first implementation tranche, not authorized source work yet. Detailed requirements: AIConfiguration.md; design/wireframes/approval decisions: V02DesignPlan.md. Keep flexible AI naming without mandatory templates. Settings edits never automatically rename approved files, overwrite manual drafts or trigger bulk reanalysis. Personal prompt configurations/history stay outside Git.

Production iCloud/sharing, ENEX migration, scanners/watch folders, full-text/vector search, searchable derivatives, full organization/rich notes and mobile remain outside this scope. Retain early sharing/migration risk experiments as separately authorized backlog work. Signing/distribution and production backup/layout decisions remain open.
