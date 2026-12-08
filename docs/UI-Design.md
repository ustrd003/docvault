# UI design

## V0.2 Increment 2 — Basic Notebook Management

The approved workspace is retained. The sidebar now displays the actual persistent catalog alphabetically with counts of saved plus pending assignments, excluding cancelled imports; counts never load PDFs. Destination selection is remembered by library UUID. Empty notebooks show an explicit empty state and no unrelated selected document when navigated to.

New Notebook is available in the File menu (Shift-Command-N), at the sidebar foot and next to the review notebook picker. Native sheets support name entry, Return to save, Escape to cancel, visible empty/invalid/duplicate errors and retention of the previous name on failure. Unicode, spaces, apostrophes and display punctuation are allowed; names are not filesystem paths. Right-click a notebook for Rename. Legacy duplicate names retain separate UUIDs and display full UUID suffixes; unavailable references remain visibly unresolved.

The review picker uses actual available UUID notebooks, including newly created choices. Creating from a review assigns that new notebook explicitly to the draft. Saved documents remain read-only and gain a Move to Notebook button opening an explicit single-document destination/confirmation sheet; no bulk move or filename edit is implied. All other inspector sections, editable tags, display preferences and narrow-window inspector behavior remain. Nested notebook sheets are hosted from the compact inspector when it is open.

No stacks, deletion, order/archive controls, annual rollover, advanced tag catalog or editable AI instructions are presented as functional features. Screenshots, measured validation and remaining interactive checks: [V02Increment2.md](V02Increment2.md).

## V0.2 Increment 1 focused refinement

Accepted engineering baseline: `f7c3bd4` / documentation `414b195`. Keep the existing workspace. Review priority is descriptive filename, notebook, one editable tag-chip control and summary. Secondary disclosures are Document Information, Additional Metadata, AI Suggestions, Evidence & Warnings, Extraction & Analysis and Provenance & Diagnostics. Keep approval/cancellation fixed and saved metadata read-only. ISO edit fields retain precision; read-only dates use locale-aware partial-date presentation. General Settings and the list display menu offer persisted Detailed/Compact and display-only hiding of PDF extensions. Cancelled retains recovery help. No notebook or AI instruction editing is included. See [refinement evidence and the visual review gate](V02Increment1Refinement.md).

## V0.2 Increment 1 implementation

The current interface supersedes the historical prototype descriptions below. Native NavigationSplitView provides sidebar, document list and PDF detail; a native resizable inspector sits beside the PDF. Functional destinations are Inbox, All Documents, Needs Review, Saved, Cancelled (preserved/recoverable) and existing notebooks. Counts, metadata-only filename/title filtering and import/document-date/name sorting are implemented. Filenames lead the rows; matching titles are suppressed. First-page thumbnails are requested by visible List rows and rendered serially with a bounded disposable cache.

PDFKit provides read-only preview, page navigation/count, zoom, fit width/page and external opening. Inspector metadata scrolls independently; approval/cancel/restore actions stay at its foot. Saved items use readable metadata instead of disabled approval forms. Extraction controls, coverage, evidence, warnings, provenance and cleanup preview remain available; standalone PDF Diagnostic is a secondary window. Toolbar actions and native menus carry labels/tooltips; Option-Command-I toggles the inspector. Native window restoration, split autosave and inspector preferences retain layout where supported.

Settings contains functional General, Appearance (System/Light/Dark), Library and Advanced pages. AI Configuration, OCR/scanning settings, import/export and backup/recovery pages explicitly describe planned scope; existing per-document OCR controls remain functional. Notebook creation/renaming is added by Increment 2 above; AI instruction editing remains deferred. Fictional demo metadata is prepared manually and clearly identified; it is not presented as actual AI output. Actual screenshots and verification are recorded in V02Increment1.md.


Initial bootstrap (historical): native SwiftUI window, clear synthetic-data notice, local model status with reason, refresh action, synthetic bill text, Run Synthetic AI Test, elapsed duration, validated editable diagnostic fields and failure state. No durable filing or approval action exists yet. Model unavailability disables inference while allowing viewing and editing. Authorized follow-up adds Choose PDF and Analyze Selected PDF actions for read-only local testing. Page/text counts, missing-text errors, extracted-text disclosure and editable suggestions are displayed; no persistent import/filing.

Later: three resizable columns for sidebar, document list and detail. Sidebar: All Documents, Inbox, AI Review Queue, Favorites, Recent Documents, nested notebooks/stacks, Tags, Smart Collections, Archives and Trash. List: thumbnails, title/date/tags/summary, sort/filter and list/grid. Detail: PDF/rich note/image/attachments, editable metadata, AI evidence and actions. Add native menus, shortcuts, multiple selection, drag/drop, context menus, settings and export incrementally.

Use semantic colors, native controls, accessible labels, selectable text, keyboard focus and light/dark support. Validate VoiceOver and keyboard navigation in a graphical session; do not claim accessibility solely from native controls.

## Persistent test workflow

Test Library is a minimal two-pane list/detail tab, not the full production three-column UI. List sections: Inbox, Saved Documents, Cancelled — retained. Detail: processing status, original name, read-only PDF preview, editable filing fields, sanitized destination name, warnings/evidence and extracted-text disclosure. Analyze/Reanalyze, Approve & Save, Cancel Import with confirmation, Restore and Use Latest AI Suggestions are explicit actions. Reanalysis keeps human edits until the latter action is chosen. Review drafts persist asynchronously as edits are committed; a Saving draft indicator remains while a write is pending. Saved fields are read-only in this milestone. The PDF Diagnostic tab preserves existing behavior.

Test-root path and LOCAL TEST LIBRARY label are always visible; Show in Finder opens the exact location. Duplicate prompts identify the existing item/title/status/UUID and offer cancel or keep separate copy. There is no automatic filing, production sharing, notebook editor or permanent deletion action.

## OCR controls and diagnostics

The test-library and diagnostic tabs share Extraction mode, Language (English/French/both) and requested OCR DPI controls. Progress distinguishes text inspection, render/preparation and actual Vision request progress. Cancel is available during processing; counts and page-level warnings remain after completion. Source mode and text diagnostics are optional disclosures; an incomplete-extraction banner is visible near the preview. Analyze Available Text is an explicit confirmation, not an automatic fallback. Re-extraction preserves edited fields; saved-document re-extraction does not enable approved-field editing. The original two-pane prototype remains; no production three-column redesign was introduced.


## V0.2 discovery/design — user-selected direction

December 7, 2026: application baseline 367cc1d is accepted; no further built-in naming tuning. Proposed native workspace: three main resizable areas (navigation, document list, document detail) with PDF preview and an auxiliary collapsible metadata inspector inside the detail destination. The user chose this over a persistent form under the preview. Show filename as secondary list information so a generic title cannot obscure it. Keep explicit approval, manual editing, coverage, evidence, cancellation/recovery and secondary diagnostics.

The user also selected basic notebook creation and renaming. Plan native sheets/context actions backed by a persistent UUID catalog used consistently by navigation, review and AI classification. Renaming changes a label, never approved filenames or original bytes. Full stacks/organization remain later scope. Do not show nonfunctional sidebar destinations as if implemented.

Native Settings… (⌘,) must eventually include AI Configuration, usable without source edits, rebuilding or developer tools. Provide eight capability editors: filename generation, filename refinement, notebook classification, tags, summaries, metadata, Quick preferences and Deep preferences. Initial UI: factory/custom status, text editor, explicit Save/Revert, Restore This Capability / All Defaults and length/context validation. Protected safeguards are a read-only summary, not editable instructions. No mandatory naming template builder.

Design later panes/actions for revision history and rollback, import/export previews, non-destructive selected-document testing and side-by-side current/draft comparison with source/evidence/coverage/cost. Optional per-notebook instructions and terminology/preferences follow later. All inference remains on-device; edits do not automatically rename approved files, replace drafts or launch bulk reanalysis. Personal configurations remain outside Git.

See V02DesignPlan.md, AIConfiguration.md and the illustrative wireframes design/V02Workspace.svg / design/V02AISettings.svg. Wireframes are design artifacts, not tested UI. Keyboard, VoiceOver, resize and light/dark acceptance remains to be actually performed and recorded. Application source must not change until the user approves the implementation plan.

## V0.2 Increment 3 — implemented AI Configuration

Native Settings adds a capability picker, plain multiline instruction editor, real factory/custom text and description, unsaved indication and saved revision/time. Save validates and publishes all draft capabilities; Revert reloads them. Restore Capability Default changes one draft; Restore All confirms first, changes drafts, then requires Save. A read-only explanation keeps protected on-device processing, evidence, context, safe filenames and manual approval clear. Empty custom text intentionally omits optional advice. Save failures retain the open draft and display a safe message. The editor uses native scrolling, system appearance and a usable minimum detail size; the existing workspace is preserved.

Eight fields map to existing combined requests, not eight model calls. Quick/Deep emphasis cannot replace coverage selection; refinement only affects the existing optional retry. No prompt-testing/comparison/history/import/export controls are added. Actual screenshots, keyboard/native results and unverified accessibility checks belong in V02Increment3.md.

## V0.3.1 — Notebook Groups and Hierarchy

The approved workspace remains intact. The sidebar uses folder icons for Notebook Groups and book icons for notebooks. New Notebook Group creates at the root; group context menus create nested groups/notebooks and expose Rename, Move, Move to Root, manual Move Up/Down and confirmed Delete Empty Group. Move pickers show full parent paths and exclude self/descendant destinations. Alphabetical/Manual is selected from the Notebook Groups ordering menu. A group is structurally empty only when it has no child groups or notebooks, regardless of its document count.

Drag a local notebook/group onto a group to nest it, onto a notebook to place before that item in manual order, or onto Root · drop here to return to the root. Payloads are scoped to the current library; source/target IDs and hierarchy are validated by the catalog. Context actions provide alternatives. Expand/collapse state is remembered in local preferences keyed by library/group UUID. Group selection filters documents by descendant notebook IDs; counts reuse saved/pending assignment rules and exclude cancelled imports. Manual review/saved notebook pickers show hierarchy-qualified notebook labels.

Validation: one successful Debug build (`.local/v031-debug-build.log`); four targeted hierarchy tests passed across the focused run and corrected ordering-test rerun (`.local/v031-targeted.log`, `.local/v031-ordering-targeted.log`). Coverage includes flat-catalog migration with injected write failure/retry, hierarchy persistence, cycles/orphans/nonempty-deletion rejection, notebook/group moves, ordering, path-based UUID classification, aggregate counts, unchanged approved metadata/PDF bytes and unchanged manifest. Existing tests were not broadly rerun. No inference comparisons, OCR, audits or benchmarks were run.

Brief native check in an isolated empty app library: created Household and nested Finance, created Utilities at root, moved it through the context menu to Household / Finance, collapsed/expanded the parent and selected Finance. The screenshot shows the nested result; the actual personal library was not opened by this check. Drag-and-drop, manual-order controls, deletion confirmation, relaunch expansion restoration and populated-group filtering were not exercised natively; model-level behavior is covered where noted above. Prior incomplete UI and accessibility findings remain unchanged. No broad accessibility or UI acceptance claim is made.

![Native Notebook Groups sidebar in the isolated test library](screenshots/V031/notebook-groups.png)

## V0.3.2 — Advanced Tag Management

The sidebar adds remembered collapsible Tags, search, counts and Any/All selection. Existing chips gain catalog autocomplete and existing/proposed indicators. Command/Shift document selection supports explicit bulk assignment/removal in Manage Tags. The native sheet includes creation, rename, merge and deletion with affected-count confirmations, partial-operation reports and interrupted-operation Resume. Retired tags disappear from active filters; document files are never deleted by these controls.

Validation: final Debug build succeeded (`.local/v032-debug-build.log`); five targeted deterministic tests passed (`.local/v032-targeted.log`, `.local/v032-context-targeted.log`). Coverage: exact/ambiguous legacy migration, persistence, rename/merge/delete, original bytes and unrelated metadata, filtering/counts, partial bulk failure and idempotent interrupted recovery, proposal isolation, bounded vocabulary and checkpoint invalidation. No full suites, inference comparisons, OCR, accessibility audits or benchmarks were run.

Brief native check used a separately identified app and empty isolated library: created Utilities and confirmed its rename to Household Utilities; the same UUID remained visible. One screenshot below. Populated-library bulk selection, autocomplete, filtering, merge/delete and relaunch behavior were not checked interactively. Prior incomplete UI/accessibility findings remain unchanged. Recovery is roll-forward with no undo interface; integrity/revision conflicts require resolution before retry.

![Manage Tags after confirmed rename in an isolated empty library](screenshots/V032/advanced-tags.png)

## V0.4.3 — native migration wizard

File → Import from Evernote opens Select exports, Map destinations, Review plan, Migrate and Reconcile. The isolated destination path remains visible, proposed notebook/group names require explicit confirmation, and source tag choices are independent of AI. Save/Resume Plan, safe-boundary Cancel, per-note retry/skip/retain and native report save dialogs use existing services. Preparation reports can also be exported before execution. See MigrationStrategy.md for the focused evidence and limitations; native progress/cancellation/restart, directory discovery and tag mapping were not separately exercised.

![Synthetic migration wizard reconciliation and report export](screenshots/V043/migration-wizard.png)

## V0.5.1 — Scanner & Capture Settings

Native Settings now provides named folder selection, Enable/Pause/Resume/Remove, Scan Now, optional OCR/AI and verified Processed moves, plus the latest 100 persistent capture events with Inbox review/retry. Settings scrolls in the existing native window; the screenshot shows options and captured history after relaunch. The separate-profile check verified automatic capture, scoped access restoration and no repeat import, with all optional processing/source moves off. Service tests cover only the additional cases stated in FolderCapture.md; no accessibility or unrelated UI checks were repeated.

![Scanner capture options and retained synthetic capture history](screenshots/V051/scanner-capture.png)
