# V0.2 native interface and Settings — approval proposal

Approval update: the user approves this design and V0.1 closeout, but authorizes **Increment 1 only**. Notebook creation/rename, AI instruction editing and all later increments require separate approval after the workspace visual review. See V02Increment1.md.

Date: December 7, 2026. Application baseline: 367cc1d. **Discovery/design only; implementation approval pending.** User choices recorded: PDF preview with a collapsible metadata inspector; include basic notebook creation and renaming. Built-in naming is accepted for V0.1 and will not be tuned during this work.

## Discovery findings

The original project brief defines three resizable columns, native navigation/document list/PDF viewer and application Settings for V0.2. The current app is a two-pane local test-library prototype plus PDF Diagnostic. Its import/review/save/reopen, OCR, coverage, cancellation, manual filing and recovery mechanisms should be adapted, not replaced. Current AI notebook choices are still supplied directly from DemoNotebooks; the manifest has notebook entries but the runtime is not yet a live editable catalog. Prompt guidance remains in Swift, so AI Configuration needs a portable data/composition boundary before settings edits can affect real analyses safely.

V0.2 is a native interface over the existing local backend. It does not settle production iCloud layout, enable sharing, import Evernote data, add scanners/watch folders, full-text/vector search, rich notes, searchable PDF generation or mobile applications. Basic notebook creation/rename is a specific addition to the original V0.2 scope; stacks, deletion/archive, advanced tags and complete organization remain later work.

## Workspace proposal

See design/V02Workspace.svg. It is an illustrative wireframe, not a screenshot or accessibility-tested implementation.

| Area | Proposed behavior |
|---|---|
| Sidebar | All Documents (active Inbox + saved), Inbox, Needs Review, Saved, Cancelled — Retained; notebooks from the actual library catalog. Counts/status are derived collections, not duplicate files |
| Document list | Title, secondary filename, status, document date/period when known, notebook/tags, optional short summary/thumbnail. Sort by meaningful document/import date or title. Maintain selection and scroll position |
| Detail | PDF gets primary space; show original name, current status and concise extraction/analysis coverage. Collapsible metadata inspector contains edits, notebook/tags, AI suggestions, evidence/warnings and explicit actions |
| Toolbar | Import PDF, Analyze with Quick/Deep selection, Cancel while active, inspector toggle. Approve & Save belongs to the review context; never suggest it auto-files |
| Settings | Native Settings… / ⌘, with General and AI Configuration initially. General shows current local library identity and AI availability; it does not add production root migration |
| Diagnostics | Preserve PDF Diagnostic and extraction/provenance/cleanup preview in a secondary Diagnostics destination, not as the main workspace |

Only show functional destinations/actions in the first implementation. Do not populate a sidebar with dead Favorites/Smart Collections/Trash controls or imply full-text search exists. Metadata filtering, list/grid variants, multiselection and richer context menus can follow as separately scoped increments; no bulk rename, approve, delete or reanalysis merely because selection is multiple.

Use native SwiftUI/AppKit controls, semantic colors, resize/collapse behavior, keyboard focus restoration and accessible names. Plan light/dark, keyboard and VoiceOver validation; none is claimed passed by these drawings. On narrow windows, preserve PDF and selected-document identity while collapsing inspector/sidebar as needed. No arbitrary minimum widths are final until tested interactively.

## Review and processing states

- Selecting a document restores its persisted draft and preview. Distinguish original filename, AI proposal, human draft and approved metadata. Do not make a generic title hide the descriptive filename in the list.
- Quick is the routine default; Deep is explicit. Extraction status and analysis coverage are distinct. Unknown dates remain empty. Evidence opens original source pages where possible; quotation matches do not imply factual correctness.
- Analyze/re-extract/cancel show current work and retain recoverable files. Selection changes cannot discard queued draft writes. Failed or unavailable AI keeps manual review usable.
- Use Latest AI Suggestions remains an explicit replacement of a draft; reanalysis and settings edits never silently replace it. Approval is explicit. Saved names stay unchanged; notebook rename changes a display label/reference catalog, not the PDF filename.
- Duplicate detection retains the cancel/keep-separate choice. Cancelled imports remain restorable. Cleanup stays preview-only.

## Basic notebooks — selected scope

Provide New Notebook… and Rename Notebook… through the sidebar/context menu and native sheets. Create/rename is an explicit user action, never an AI action. Validate a nonempty readable name and a clear duplicate-name policy (proposed case/Unicode-normalized uniqueness in the initial flat catalog). Show errors without changing existing entries.

Use stable UUIDs. Rename updates a catalog entry atomically; documents retain notebook IDs, filenames, original bytes and approved fields. Existing selections resolve the new display label. Preserve the baseline demo IDs during any catalog adoption; do not replace a user's library with seed fixtures. Unknown references remain visible/unresolved, not silently reassigned. No notebook deletion or stack restructuring in this increment.

Proposed authority: evolve the existing library manifest's notebook catalog, with an additive catalog revision/hash, rather than introduce a second competing source. LocalLibraryStore exposes a snapshot and atomic create/rename operations. Replace DemoNotebooks dependencies in the app/provider/validation with the library snapshot, retaining explicit synthetic fixture seeding for tests. AI receives allowed UUID/name pairs and returns validated existing IDs. An in-flight request uses its pinned catalog snapshot; renamed labels resolve by stable IDs afterward. Catalog identity/vocabulary participates in analysis compatibility/context accounting, so old names are not incorrectly interpreted against a different catalog. Final migration/data details need review in the first implementation plan.

## AI Configuration design

See AIConfiguration.md (permanent requirement) and design/V02AISettings.svg (illustrative). Provide eight independent text editors: filename generation/refinement, notebook classification, tags, summaries, metadata, Quick preferences and Deep preferences. Users do not edit source or rebuild. Factory advisory defaults are portable versioned data seeded from accepted behavior; protected policy and code guards cannot be edited or bypassed.

Basic flow: choose capability → edit draft → validate length/capacity → Save Changes. Restore This Capability / Restore All Defaults creates a new revision on explicit save. Cancel/revert preserves the active revision. Invalid drafts cannot become active; no silent truncation. Existing running analyses stay pinned to their old snapshot. No setting action automatically renames saved files, overwrites drafts, or starts bulk analysis.

Plan Test on Selected Documents / Compare With Active Instructions next: isolated on-device trial results, source snapshots/coverage on both sides, explicit Apply only through existing human review. Then add history/rollback and import/export previews. Future per-notebook overrides and terminology remain optional later increments. No implicit prompt/document sharing or Git storage for personal preferences.

## Incremental implementation proposal

| Increment | Deliverable | Required verification / stop point |
|---|---|---|
| 0 — this session | Permanent requirements, V0.1 closeout, wireframes, scope and architecture proposal | Documentation/source-diff review; user approves implementation before any app source changes |
| 1 — workspace shell | Native three-column navigation/list/PDF + collapsible inspector; preserve existing lifecycle/diagnostics | Existing full regressions plus import/edit/cancel/save/relaunch and manual-AI-unavailable UI paths; keyboard/resize/light-dark checks reported as actually performed |
| 2 — basic notebooks | Persistent UUID catalog, New/Rename sheets, consistent provider/review choices, pinned vocabulary | Legacy IDs/unknown references preserved, rename/restart/in-flight response tests; no PDF renames or automatic filing |
| 3 — basic AI Settings | All eight editors, factory defaults/restore, versioned portable local revisions, audit of advisory guides versus protected schemas, protected composition, budget validation and provenance/hash compatibility | Round-trip/atomic failure/oversize/legacy/incompatible-checkpoint tests; protected guards cannot be disabled; manual drafts/saved names unchanged; same accepted default behavior without tuning |
| 4 — local testing/comparison | Selected-source trial isolation, active-vs-draft comparison, coverage/evidence/cost display | Identical source snapshot where possible, visible unequal budgets/coverage, no authoritative metadata or originals changed |
| 5 — history/portability | History UI, rollback as new revision, import/export previews | Unknown schema/corruption/recovery/privacy tests, no automatic reanalysis on activation/import/rollback |
| Later | Per-notebook instructions, terminology/preferences, richer organization and UI capabilities | Separate scope/precedence/security review; not implied by this approval |

Each increment gets a concrete reviewable result and validation report. Steps 1–3 are the proposed first V0.2 implementation tranche; steps 4–5 follow incrementally. Designing all of them now does not authorize their immediate implementation. No new libraries, cloud AI, production migration or dependency installation is proposed.

## Proposed architecture and compatibility

Keep one native app and the existing Core/Services package. Core owns configuration/catalog value types, codecs, hashes, validations and effective prompt identities. Services owns atomic local persistence, immutable revisions and protected prompt composition/provider requests. The app owns Settings/editor state, document selection and inspector/navigation. Freeze current analysis/extraction APIs as much as possible; no backend rewrite or general agent/RAG system.

Profile text lives outside Git and is resolved per capability. At run start pin effective instructions plus protected/default/schema/composer/selection versions and notebook context. Hash them and include identity in provenance/checkpoint compatibility. A different configuration must start a new run or explicitly use a recorded old snapshot; never mix incompatible completed chunks. Legacy data remains readable and retained. No version label alone is trusted in place of content identity.

## Decisions and approval boundary

Already selected by the user: collapsible metadata inspector; basic notebook create/rename. Proposed defaults for approval: keep the local test-storage boundary; flat notebook catalog with stable IDs; per-user active instruction profile initially; explicit save/activation; first tranche steps 1–3, followed by testing/comparison and history/portability. Exact catalog duplicate policy, preference scope across future libraries and minimum window sizes are proposals, not implemented facts.

Approval requested for the design and staged implementation direction. **Do not modify application source until the user approves.** V0.1 naming limitations are accepted, not an invitation for another naming-refinement development cycle. Unrecorded interactive acceptance checks remain unverified; this design does not mark them passed.


## Documentation-session verification

Application/project/package/test/fixture source has no diff from 367cc1d. No naming runs, application builds or package/UI tests were performed in this design session; baseline results are cited as historical evidence only. Markdown whitespace and SVG XML were checked, and both wireframes were rendered locally and visually inspected for legibility. This is not interactive, accessibility or light/dark acceptance testing. No personal prompt configuration or trial document was created or committed.
