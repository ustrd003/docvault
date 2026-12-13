# Current track — Version 2

V2 2.0.0/build3 installed under Bill’s explicit approval with normal-start isolation. New empty iCloud library is created/selected and normal restart with zero notes verified; no existing-library transfer or Evernote import is performed by Codex. Details: V2ReleaseCandidate.md.

Local Release candidate 2.0.0/build2 is staged outside Applications with the refined icon. Installation/production access remain gated; see [V2ReleaseCandidate.md](V2ReleaseCandidate.md) for exact evidence, limitations, cutover and rollback plan.

V1 UAT accepted December 12, 2026 at `5141d4c`; preserved by local tag `v1-uat-complete`. V2 development branch: `codex/v2-package1`. [V2Backlog.md](V2Backlog.md) is the consolidated package order and backlog; Packages 1 and 2 are provisionally accepted; Bill accepted Package 3 at e083aa0. Package 5 is committed at 830f603. Complete the authorized same-appearance inline editor/controls and isolated V2 candidate; former Packages 6 (Ask AI) and 7 (backup scheduling/expanded sharing validation) are deferred to V3. Real iCloud, accessibility and measured smoothness remain unverified. Historical entries below retain prior evidence, not current scope restrictions.

# Roadmap and backlog

Current state: Accelerated Version 1 Package 1 implemented and awaiting review. V0.5.3 is committed at `1756732`, with user-accepted capture/camera evidence. Package 1 provides local rebuildable FTS5 search, safe migrated-note viewing, basic note creation/editing and original attachment access; Files/iCloud capture was already complete. Routine Package 1 UI acceptance is Bill’s manual check. Stop here. Package 2: production iCloud/shared storage, safe sync/conflicts/placeholders and independent backup/restore. Package 3: production Evernote migration, Applications installation, essential instructions and 1.0.0 release. No Packages 2/3 or personal-library modification/migration without explicit approval. Nonessential features/UI refinements defer to Version 2; reuse accepted tests and run only essential affected checks.

| Priority | Item | Status / gate |
|---|---|---|
| P0 | Project record, requirement IDs, ADRs and initial commit | Completed; see Validation.md |
| P0 | Native app + package + unit/service/UI test infrastructure | Completed; see Validation.md |
| P0 | Runtime availability and synthetic structured AI diagnostic | Completed; see Validation.md |
| P1 | Persistent Inbox model, versioned metadata and safe storage | Implemented locally; see PersistentInboxMilestone.md |
| P1 | PDF text diagnostic / full import and OCR | Persistent PDF picker and page-level OCR implemented; see OCRMilestone.md |
| P1 | Editable review, approval, save, hashes and reopen | Implemented for local PDF test library; production use remains gated |
| P1 | ENEX discovery and inspection | V0.4.1 synthetic read-only inspection implemented; read-only real-export investigation accepted; isolated engine implemented under V0.4.2, production/wizard remain gated |
| P1 | Two-account iCloud experiment | Early risk experiment; setup authorization needed |
| P2 | Human-readable storage/export comparison | Before production layout decision |
| P2 | Reproducible demo-library create/reset tooling | Initial isolated five-PDF creation implemented; reset deferred |

Provisional releases: V0.1 foundation/AI; V0.2 native three-column interface; V0.3 organization; V0.4 migration; V0.5 capture; V0.6 search/batch; V0.7 rich notes; V0.8 sharing; V0.9 security/backup/performance; V1.0 validated migration and replacement; V1.1 mobile. Migration and sharing experiments must happen early rather than waiting for their implementation releases.

Outstanding: production layout, shared/private permission model, note format/editor, staging/cancel retention policy, evidence UX, conflict resolution/revision format, backup target, signing/distribution. No paid membership or external dependencies authorized.

## V0.1 closeout

See V01Closeout.md. Record accepted naming and existing automated evidence without inventing actual-document, accessibility, light/dark or macOS 26 runtime signoffs. No public distribution package/tag, production migration or new naming experiments are included in this documentation session.

## V0.2 staged increments

1. Native workspace/navigation/list/PDF and collapsible metadata inspector; preserve existing local processing/review behavior and diagnostics.
2. Basic notebook management (currently authorized): persistent versioned UUID catalog, native create/rename, navigation/counts, review assignments, explicit single approved moves without file renames, actual AI vocabulary and checkpoint compatibility.
3. Native AI Configuration: all eight editors, portable versioned data, factory defaults/restore, protected policy, budget validation, provenance/hash and checkpoint invalidation. Basic editing/default restore first; preserve immutable revisions immediately.
4. Non-destructive on-device selected-document testing and current/modified side-by-side comparison.
5. History/rollback and import/export previews; later optional per-notebook instructions and personal terminology/naming preferences.

The user accepted Increment 2 engineering at 69a48f0 / cc18411 and authorized Increment 3 basic AI instruction editing. Increment 4 is accepted; Increment 5 history/portability is explicitly authorized. V0.2 is accepted and closed; V0.3.1 is accepted and V0.3.2 Advanced Tag Management is authorized beyond it. Later work remains gated. Detailed requirements: AIConfiguration.md; design/wireframes/approval decisions: V02DesignPlan.md. Keep flexible AI naming without mandatory templates. Settings edits never automatically rename approved files, overwrite manual drafts or trigger bulk reanalysis. Personal prompt configurations/history stay outside Git.

Production iCloud/sharing, ENEX migration, scanners/watch folders, full-text/vector search, searchable derivatives, full organization/rich notes and mobile remain outside this scope. Retain early sharing/migration risk experiments as separately authorized backlog work. Signing/distribution and production backup/layout decisions remain open.


## Permanent future remote-access track — no current implementation authorization

[RemoteAccess.md](RemoteAccess.md) is the permanent future architecture/feasibility record; Requirements FR-REMOTE-001–012 and ADRs 044–049 retain iCloud-primary portable files/metadata, local-first offline Mac operation and independent rebuildable indexes. Native iPhone/iPad and browser clients, secure remote access and separate-user/Apple-ID support are future requirements. The DS923+ Docker replica/API/index/web/backup deployment and preferred Tailscale access are evaluation candidates, not installed services or selected dependencies.

| Future gate/order | Planned work | Approval/evidence required |
|---|---|---|
| Early architecture feasibility | iCloud access/placeholder hydration and background Mac publisher; two Apple IDs; portable schemas and principal/grant authority | RA-F01/04/07/10; resolve policy freshness/revocation while Mac is offline; separate experiment authorization |
| Isolated NAS/connectivity feasibility | DS923+ Docker compatibility/resources, Tailscale versus authenticated HTTPS proxy/tunnel, FTS5 concurrency/rebuild and potential PostgreSQL justification | RA-F05/06; no public database ports; no NAS or network configuration under V0.2 |
| Replica and recovery validation | Incremental UUID/revision/hash publication, interruptions/idempotency, conflicts/tombstones/restore, status, independent versioned backups and index rebuilding | RA-F02/03/07/08; NAS serves committed authorized content with Mac offline; sync is not backup |
| Read-only remote clients | Authenticated REST resources and responsive web search/browse/metadata/summaries/view/download/print; native iOS search/notebooks/tags/view/download/share/cache/Face ID and feasible direct iCloud access | RA-F04/09/10; prove private/shared isolation across index/snippets/previews/caches and separate users |
| Later client capabilities | iOS scanning/Share Sheet import; only subsequently consider remote editing and end-user uploads | Separate approval after synchronization, conflicts, authorization and recovery validation |

All feasibility tests remain planned/unperformed. This track adds compatibility constraints to the provisional sharing/mobile/search roadmap, not a new commitment to a release date or acceleration into V0.2. Keep the current milestone review stop and later-increment approval gates unchanged. No source refactor, speculative abstraction, new package, remote service, deployment, iCloud configuration or internet exposure is authorized by this record.

## Accelerated Version 1 — Package 2 review

Package 1 is accepted for development. Package 2 implements production library selection, coordinated portable storage, local rebuildable indexes, independent verified backups and separate-library restore. See [ProductionStorage.md](ProductionStorage.md) for behavior and manual acceptance limits. Stop before Package 3; no personal-library migration, installation or release is authorized. Nonessential scheduling, NAS APIs, remote access and UI improvements defer to Version 2.

## Version 1 release candidate — Package 3

Packages 1 and 2 are accepted for development. Package 3 enables confirmed production migration and prepares standalone 1.0.0 installation. `v1.0.0-rc.1` preserves this baseline; final `v1.0.0` waits for manual acceptance. Stop here, with no personal migration. Setup and deferred Version 2 backlog: [Version1Setup.md](Version1Setup.md). Earlier milestone gates are historical; live iCloud/Apple-ID/NAS and prior incomplete UI/accessibility acceptance remain outstanding.

Version 1 release remains in manual acceptance with local-processing/approval-only iCloud publication correction. Pending cloud data is preserved, not automatically migrated. No Version 2 begins; current resume state is DevelopmentCheckpoint.md.

## V2 backlog — document drag-and-drop defect

Document dragging is disabled for V1. Manual acceptance found an initial failed notebook drop followed by failed drags/context-menu moves and loss of Command+Tab/Dock activation until app restart. Root cause remains uninvestigated. In V2 investigate native drag-session cancellation/completion and activation before re-enabling. Preserve notebook/group organization dragging; use right-click Move to Notebook for V1 single/multiple saved-document reassignment. No V2 work is authorized now.

Safe read-only rich migrated-note viewing is included in V1. Advanced rich editing remains V2; no other V2 work begins.

V1 Trash/deletion and empty notebook/group management implemented for manual acceptance before bulk Evernote migration. Use disposable data and updated clients; no production deletion/migration was performed. Native/shared-cloud checks remain manual; no V2 begins.

V1 imported-note attachment defaults/selector and safe inline attachment controls implemented for manual acceptance. Advanced rich editing remains V2.

V1 explicit Evernote Trash restore/permanently-deleted reimport implemented for manual acceptance; no automatic resurrection or V2 work.
