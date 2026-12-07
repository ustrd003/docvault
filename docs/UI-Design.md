# UI design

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
