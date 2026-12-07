# UI design

Initial bootstrap (historical): native SwiftUI window, clear synthetic-data notice, local model status with reason, refresh action, synthetic bill text, Run Synthetic AI Test, elapsed duration, validated editable diagnostic fields and failure state. No durable filing or approval action exists yet. Model unavailability disables inference while allowing viewing and editing. Authorized follow-up adds Choose PDF and Analyze Selected PDF actions for read-only local testing. Page/text counts, missing-text errors, extracted-text disclosure and editable suggestions are displayed; no persistent import/filing.

Later: three resizable columns for sidebar, document list and detail. Sidebar: All Documents, Inbox, AI Review Queue, Favorites, Recent Documents, nested notebooks/stacks, Tags, Smart Collections, Archives and Trash. List: thumbnails, title/date/tags/summary, sort/filter and list/grid. Detail: PDF/rich note/image/attachments, editable metadata, AI evidence and actions. Add native menus, shortcuts, multiple selection, drag/drop, context menus, settings and export incrementally.

Use semantic colors, native controls, accessible labels, selectable text, keyboard focus and light/dark support. Validate VoiceOver and keyboard navigation in a graphical session; do not claim accessibility solely from native controls.

## Persistent test workflow

Test Library is a minimal two-pane list/detail tab, not the full production three-column UI. List sections: Inbox, Saved Documents, Cancelled — retained. Detail: processing status, original name, read-only PDF preview, editable filing fields, sanitized destination name, warnings/evidence and extracted-text disclosure. Analyze/Reanalyze, Approve & Save, Cancel Import with confirmation, Restore and Use Latest AI Suggestions are explicit actions. Reanalysis keeps human edits until the latter action is chosen. Review drafts persist asynchronously as edits are committed; a Saving draft indicator remains while a write is pending. Saved fields are read-only in this milestone. The PDF Diagnostic tab preserves existing behavior.

Test-root path and LOCAL TEST LIBRARY label are always visible; Show in Finder opens the exact location. Duplicate prompts identify the existing item/title/status/UUID and offer cancel or keep separate copy. There is no automatic filing, production sharing, notebook editor or permanent deletion action.
