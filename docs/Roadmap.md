# Roadmap and backlog

Current state: V0.2 Increment 2 — Basic Notebook Management implemented and automatically validated after acceptance of `719c077`; engineering commit `69a48f0`, awaiting Bill’s review. Implement portable UUID catalog/create/rename/navigation/review assignment/explicit single approved moves and actual-catalog AI/checkpoint integration; preserve workspace, original bytes, filenames, drafts and all accessibility findings. Validate complete suites, targeted tests and actual 5,000-document/100-notebook measurements/captures; commit locally without push and stop before Increment 3. Evidence: [V02Increment2.md](V02Increment2.md). Future remote-access planning stays unchanged.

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

The user accepted Increment 1 engineering at 719c077 and authorized Increment 2 basic notebook management only. Increment 3 (editable AI instructions) remains separately gated. Detailed requirements: AIConfiguration.md; design/wireframes/approval decisions: V02DesignPlan.md. Keep flexible AI naming without mandatory templates. Settings edits never automatically rename approved files, overwrite manual drafts or trigger bulk reanalysis. Personal prompt configurations/history stay outside Git.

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
