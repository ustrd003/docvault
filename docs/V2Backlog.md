# DocVault V2 roadmap and consolidated backlog

V1 UAT accepted by Bill on December 12, 2026. Baseline `5141d4c`, local tag `v1-uat-complete`; V2 branch `codex/v2-package1`. Preserve V1 production libraries, installed app, preferences and AI configurations. Historical incomplete native UI/accessibility, multi-device/iCloud and NAS verification are retained limitations, not retroactively passed tests. Packages 1 and 2 are provisionally accepted. Package 3 is accepted by Bill at e083aa0 after quick UAT; Bill authorized Package 5 and the note-control visibility fix directly in this thread. Packages 6–7 are deferred to V3; prepare an isolated V2 release candidate for manual review. Retain real-world iCloud, production compatibility and native performance checks for final release.

## Package 1 — Performance and Reliability (provisionally accepted)

- Persistent device-local library projection reusing SQLite/FTS; immediate cached notes, notebooks and counts, no complete startup metadata scan.
- Cooperative incremental background reconciliation and changed-content indexing; automatic workspace refresh after own imports/changes.
- Offline access to locally available verified originals; retain cached records during unavailable iCloud files, request downloads/retry automatically, meaningful sync/reload status.
- Preserve tombstones, revision/conflict checks, originals, drafts and portable authoritative format. Cached state does not authorize writes until reconciliation validates catalogs/lifecycle/conflicts.
- Synthetic 10,000+ note validation. Proposed targets: application display 1 s, indexed library 2 s, notebook switching 250 ms, typical search 500 ms. Separate measured library/API times from unmeasured native launch/render times; first population and reconciliation are background work.

## Package 2 — Simplified Library and Import (implemented for UAT)

- One library shared in its entirety; remove user-facing private/shared production distinction, simplify settings, recommend Keep Downloaded.
- Replace the Evernote wizard with file selection, destination notebook and Import. Hide plans/reconciliation while retaining durable internal recovery.
- Advisory duplicate detection, intentional duplicates/deleted-note reimports, bulk Import Anyway. Preserve original creation/modification dates.
- Processed/total progress; 100% only after all work completes. Completion summary with Done and Import Another File. Automatically refresh/select the destination notebook.

## Package 3 — Workspace Redesign (accepted by Bill)

- Approved Preview-inspired icon; Evernote is the primary visual reference. The supplied `DocVault-V2-Icon.png` now supplies all macOS AppIcon sizes with proportion-preserving transparent padding; installed V1 remains unchanged.
- Responsive preview cards with text excerpts/images/PDF thumbnails/dates; retain compact list; omit notebook names on cards.
- Clickable toolbar notebook breadcrumbs, edited date below toolbar, prominent title, collapsible panes and expanded-note mode.
- Rename Notebook Groups to Notebooks; remove permanent Root drop target; top-level-area notebook dragging and context Move to Top Level; consolidate creation into a plus menu.
- Remove redundant production labels and global three-dot toolbar menu while retaining native menu commands. Fix overlapping sidebar/tag controls; improve Inspector, dark mode/accessibility; standardize progress.
- Evernote-inspired context menu: New Note; Open in New Tab or Window; Share; Rename; Move to; Copy to; Duplicate; Edit Tags; Add to Shortcuts; Pin to Notebook; Save as Template; Copy Note Link; Ask AI; Analyze Document; Make Searchable (OCR); Note Info; Export; Export as PDF; Print; Move to Trash. Multi-selection where appropriate; enable commands only when implemented.
- Investigate the V1 document-drag session/activation defect before re-enabling document dragging. Preserve notebook/group dragging meanwhile.

## Package 4 — Unified Note Viewer and Editor (implemented; manual acceptance pending)

Continuous inline text/images/PDFs; automatic PDF-only viewing, multiple attachments, source placement/formatting/tables/aspect ratios, fewer mode switches. Rich-text editing with inserted images/attachments; better print/export/attachment actions. Existing notes benefit without reimport; immutable originals and revisions remain preserved.

## Package 5 — Search and Background OCR (implemented for UAT)

Extract/index existing PDF text; reuse supported hash-matched Evernote recognition; background OCR of scanned PDFs/images and existing imported notes without reimport. Tools → Background OCR provides progress, pause/resume and explicit incomplete-file retry. Initially paused; a resumed worker continues after restart while the app is open. Derived per-page text/checksums live in the existing device-local SQLite index; completed identical sources are reused, including across notes and FTS rebuilds. Library/root, source bytes, recognition and engine/configuration bind checkpoints. Unavailable files wait; completed/blank pages survive interruption. Originals, metadata, drafts and AI checkpoints remain unchanged.

Sort by original created/modified, imported, document date and title; cards/compact and sort choices persist independently per notebook/library. Explicit solid note-control labels replace the unreadable automatic presentation. OCR remains bounded to 50 MB files, 256 PDF/image frames, existing automatic 200-DPI/2400-pixel settings; larger native PDF text is bounded to 8 MB. Failed/partial files require Retry; unsupported recognition falls back to OCR, never external services. No scheduling/daemon, searchable-PDF creation, OCR engine or AI prompt change.

## V3 — Former Package 6: Interactive AI Document Analysis (deferred)

Ask AI panel for attachment/note questions, conversational follow-ups, summaries/tables/checklists, verifiable passages and clickable page references. Explicit not-found responses; copy answers/save as notes. Reuse on-device Apple Foundation Models, OCR/page-aware retrieval; no external AI submission or original attachment changes.

## V3 — Former Package 7: Backup and Expanded Shared Access (deferred)

Automated Synology backups with scheduling/retention/history; detailed backup/verify/restore progress. Validate authorized multi-user/device access, synchronization/conflicts/recovery and complete V2 release acceptance.

## Future releases (retained, not authorized now)

- AI naming/classification/tagging/summary quality; notebook-specific instructions/personal terminology; alternative local models.
- Advanced search/smart notebooks; shortcuts, pinned notes, templates, internal links; multiple windows/tabs; native sharing.
- Annual notebook rollover/archiving; scanner/camera improvements; automatic/barcode document separation; optional Touch ID.
- Multi-document/library-wide AI analysis.
- Synology replica/index/secure API; browser application with Tailscale; native iPhone/iPad clients, mobile capture/Share Sheet/Face ID/offline access; remote editing. Preserve the feasibility/security requirements in RemoteAccess.md.

Use strict credit conservation: focused affected tests, one successful app build where practical, one representative large-library scenario with honest before/after measurements; no repeated V1 regressions, OCR/AI, routine screenshots or unrelated polish. One logical local commit, no push. Production documents are never development fixtures.

## Package 1 validation and UAT

Single-run comparison on this Mac, same valid synthetic 10,000-native-note scenario. V1 source was archived from 5141d4c and measured separately; no production content. Failed preliminary invalid-fixture timings were discarded.

| Measurement | V1 baseline | V2 |
|---|---:|---:|
| Library open (V1 scan / V2 populated local cache) | 55.72 s | 0.73 s |
| Snapshot available after open | 138 ms | 1.6 ms |
| Warm indexed search, matching all 10,000 notes | 78 ms | 46 ms |
| In-memory notebook filter | 13 ms | 11 ms |
| Unchanged sync pass | 10.93 s | 6.79 s |

V2 cold open returned in 16 ms, then initial verification/cache/search population took 69.66 s in background. The unchanged pass read zero document metadata payloads; it still checks shallow filesystem signatures and receipt/catalog state. Batches yield for interleaved navigation/read requests. These are service/API measurements, not native launch, pane rendering or actual iCloud latency. The proposed native-display/switching targets remain unverified; cold population is not complete within two seconds.

Three focused V2 synthetic safety tests passed for offline/delayed packages, incremental zero-read reconciliation, tombstone high-water overlays, library/path cache binding, corrupt-index rebuild and genuine branch/stale-writer protection. The corrected large scenario passed all 10,000-note assertions. Final progress wording does not claim completion while search is still running. No V1 regression suite, AI/OCR, routine screenshots or production reads/writes.

UAT with isolated synthetic/test libraries: launch the V2 Debug app; confirm first-run indexing status and responsive preview/navigation; restart to confirm cached notes/counts appear immediately; edit/import and verify automatic counts/search refresh; temporarily make a test package unavailable and restore it, checking retained cached rows and automatic retries; use Reload for explicit baseline adoption and confirm conflict warnings remain. Leave installed V1 and production data alone.

Limits: first-time index population is substantial; each sweep still performs O(n) shallow signature checks; large legacy local-test/retained-transaction recovery retains existing routines. The small library descriptor must be accessible to establish identity/access before cache startup. Actual provider placeholders, multi-device iCloud, native rendering/accessibility and wall-clock application launch remain manual acceptance. Packages 3–7 have not begun.

## Package 2 validation and UAT

One active library UI: generic location/sync/backup controls and Keep Downloaded guidance; old private/shared markers, identity, paths, permissions and sharing remain unchanged. The ENEX dialog uses the active store, file/notebook/Import controls, optional bulk duplicate decisions, stage/count/title/elapsed progress and a short Done/Import Another File summary. Internal plans are not exposed. Confirmed interrupted jobs, including legacy jobs, can resume using their original namespace and IDs.

Each new intentional import has a UUID session under its original export archive. New copies are independent; retries/deleted session IDs cannot resurrect themselves. Choices apply to all candidate notes in the file: Import Anyway, Skip, or restore the most recent recoverable matching trashed note (preserving its original assignments) while importing others as new. PDF/prepare duplicates retain Import Anyway, and monitored capture permits separate input copies while preserving event/capture-ID idempotency. Native notes and filenames may repeat.

Valid source creation/modification dates populate new imports; legacy source dates display through read-time accessors without rewriting old metadata. Notebook moves and Restore preserve these dates; content edits can update modification time. Search/index failures keep published notes, report unfinished indexing and resume without new copies; 100% is withheld until finalization and workspace refresh finish.

Focused synthetic checks cover independent copies in same/different notebooks, Trash/Restore/permanent-deletion copies and tombstone retention, interrupted and indexing-failed recovery, legacy-plan adoption, original dates/tags/formatting, new notebook/count/search refresh, identical PDF/title/filename creation and capture retry identity. Five focused cases passed, including the actual UAT fixture; only changed cancellation/legacy-recovery paths were repeated. The final Debug build/signature check passed; the installed V1 app was not replaced. The new two-note fixture is `Tests/Fixtures/ENEX/v2-import-uat.enex`; existing 10,001-note synthetic UAT profile remains unchanged. No Package 1 benchmark, V1 suite, AI/OCR or production access was run.

UAT: quit the old Debug instance; run `/Users/bill/Developer/DocVault/.local/launch-v2-uat.sh`. In File → Import from Evernote, choose the fixture and create “Package 2 Imports”; import and wait for indexing/finalization. Check two imported notes, two attachments, original 2019/2020 creation dates and tags. Import again into the same or a different notebook using Import Anyway; check independent IDs/counts. Try Skip, Trash → Restore or Import as New, permanent deletion → Import Anyway, cancellation/reopening, and repeated note titles/PDF filenames. Done should leave the destination notebook selected, without reload/restart.

Limits: one ENEX selection per new import; bulk policy applies to duplicate candidates in that file. Restore picks the most recent matched Trash copy. Preparation, indexing and final verification use indeterminate progress where totals are not reliable; estimates cover remaining notes only. Creating/renaming notebooks can invalidate existing search keys, so larger libraries may spend time indexing. Native click-through/real iCloud/provider sharing still need manual acceptance. Debug production-opening restrictions remain; use the isolated synthetic profile. No new rich viewer/editor, icon or Package 3 work.

### Package 3 implementation and UAT

Preview cards retain multi-selection and compact mode, modified dates and optional extension hiding. Visible rows request one representative verified image or PDF first page, with excerpts and bounded device-local disk/memory caches (24 MB memory, 200 entries; pruning to 500 disk entries). Missing/download-pending assets are not permanently cached as absent. Notebooks has plus/sort menus, a top-level heading drop target, Move to Top Level and protected deletion explanations; no permanent Root/footer rows. Document dragging remains deferred.

Clickable complete hierarchy breadcrumbs, edited date/title, pane controls/preferences, a note-specific menu and tighter Inspector spacing preserve existing viewers. Native File/Edit/View/Note/Capture/Tools commands replace global Library Tools. Move, tags and Trash support multiple eligible notes. Analyze requires the selected unapproved native PDF. Export/Export as PDF/Print currently support the selected native PDF; other note/attachment formats await Package 4. Tabs/windows, Share, Rename, Copy/Duplicate, shortcuts, pinning, templates, note links, Ask AI and searchable-PDF OCR remain disabled/deferred, not placeholders that mutate records. Package 2 intentional copies remain available through import.

Focused scrolling investigation found unconditional full snapshot publication/list reprojection and repeated attributed-text construction during unchanged polling; guards now retain the unchanged projection and note view. Synchronization progress is throttled; capture timestamps alone no longer invalidate the workspace. Cached UUID lookup avoids scanning the whole library for each row menu. Native split-pane hiding handles macOS ignoring the middle-column visibility setting, retaining the existing view/selection. WebKit already loaded only by note revision and was retained. PDF preview rendering now retains its PDFDocument while drawing its first page. Shared operation progress never shows 100% during active finalization. No broad profiling or renderer rewrite.

Synthetic UAT retains 10,003 notes with eight samples, including two 800-section plain/formatted notes (`longscrolluat`), images, native/migrated PDFs and mixed attachments. Launch `/Users/bill/Developer/DocVault/.local/launch-v2-uat.sh` after quitting any prior Debug instance. Manually check cards/Compact preference, Cmd-click selection and bulk context actions; notebook plus/nesting/top-level drops and protected deletion; breadcrumbs/expanded note/Inspector/narrow windows; long-note/list/sidebar scrolling while background status changes. Continuous inline PDFs and advanced editing remain Package 4. No production content or fixtures are in Git.

Validation: three focused synthetic cases and final Debug build/signature passed; the single required Release build passed (`.local/v2-package3-release.log`). Brief native UAT confirmed pane collapse/restore, long plain/formatted notes and retained visible row/selection while All Documents reconciled. The earlier large-list stall did not recur after lookup caching. This is qualitative evidence, not measured smoothness or final performance acceptance. Lazy excerpts/images can settle card heights; real cloud/production compatibility, dark/narrow layouts and comprehensive keyboard/accessibility remain manual acceptance. No new regression suites, AI/OCR or benchmarks were run.

## Package 4 validation, limitations and UAT

Continuous mixed-content viewing retains ENML placement, supported CSS/tables, verified images and lazy PDF page images. PDF-only/image-only notes keep native viewing; multiple attachments have a selector plus original/added file controls. Six focused synthetic cases passed across `.local/v2-package4-tests.log`, `-focused-fixes.log`, `-pdf-integrity.log` and `-image-export.log`: rich style/table/attachment and image-aspect round trips; imported-note save/reopen/source/history/stale-save protection; genuine concurrent writer rejection; rich approval/publication/backup/restore and invalid-asset rejection; lazy PDF order/checksum rejection; and complete portable export. Only affected failed/changed tests were repeated. Final Debug build/signature passed after SDK compile corrections and the confirmed Command-N conflict fix. No broad regression, AI/OCR, benchmark or accessibility reruns.

Native UAT through the existing launcher confirmed mixed text/PDF order and scrolling, automatic native two-page PDF-only viewing, bold editing/PDF insertion, save/reopen/restart and verified added-PDF preview. Command-N now opens New Note rather than a competing default window. One new synthetic `09 P4 rich editing UAT` (`p4nativeuat`) remains in Needs Review/Inbox; the prior 10,003 records were not reset (10,004 total). A native image-picker automation stalled; selecting the system XPC helper as an app was an automation error, not a DocVault content failure. The isolated Debug process was stopped after the note had been saved/reopened, then relaunched successfully. Image insertion/proportions and portable export passed deterministically; the corresponding native file-dialog interactions, actual print/PDF output and full editing fidelity remain manual checks. Existing NSTableView reentrancy diagnostics still occur; no claim of measured smoothness, live iCloud or accessibility acceptance.

Limits: edited complex CSS/layout may simplify; imported images are attachment icons in the native editor while original viewing retains formatting. Paste inserts text; insert files explicitly. Rich editing is bounded to 2 MB source input, 5 MB serialized ENML/text, 128 assets, 25 MB per addition/64 MB total added bytes. Added bytes repeat in retained rich revisions. Inline PDFs are raster previews, at most 200 pages each/400 per note, with explicit coverage warnings; open the original native PDF for all pages, selectable text and full controls. Image decoding and PDF caches are bounded; pending or corrupt files never substitute arbitrary bytes. Mixed-PDF whole-note Print/Export as PDF remains disabled to avoid incomplete output; export individual originals or portable note JSON (100 MB limit). Portable note import is not implemented. Updated rich records require V2; older clients reject schema 3 rather than overwriting it. Production/multi-device cloud compatibility remains unverified.

Manual UAT: launch `.local/launch-v2-uat.sh`; review samples 02/04/05/06 and long notes without reimport; compare original formatting, image proportions, inline PDF placement and native attachment controls. Search `p4nativeuat` to edit/reopen the retained new note; add a synthetic image/file and verify save/restart, font/table/list fidelity, cancellation and print/export where enabled. Approval remains explicit. Stop before Package 5.


## V2 release candidate — final viewer follow-up

Bill requires identical displayed formatting when editing begins. Approved a small DocVault-owned isolated-world editor; imported scripts remain disabled by CSP/preferences, external resources/navigation remain blocked, and existing immutable revision/conflict saves remain authoritative. Normal clicks edit the same DOM; media previews remain protected. Text paste only; no image clipboard feature. Device-local atomic drafts retain uncommitted content without modifying originals; Save publishes a checked revision. Native Note/File commands provide keyboard focus/save access. Header ellipsis actions move to the header right-click menu, reusing the same enabled actions and native Note menu. Controls are hoisted above the inspector/hosted-scroller boundary to avoid the obscured row. Complex/unsupported active content stays read-only; no exact reconstruction of formatting already unsupported by the safe viewer is promised.

Candidate is the isolated Debug app launched by `.local/launch-v2-uat.sh`; do not install it over V1 or select production. Review checklist/evidence: DevelopmentCheckpoint.md. V3 AI/backups/sharing work is not authorized in this candidate.


Candidate limitations: the new inline path covers text editing and browser-supported keyboard formatting; existing-note file insertion is not yet wired into this path (new-note creation still has the native attachment editor). No image clipboard work. Local unsaved inline drafts are device-private and are not claimed as portable backup contents. Closing/crashing a window at the exact moment of a keystroke, exhaustive CSS round-trip, native print/export and real multi-device/iCloud/NAS behavior remain unverified. V2 candidate is for synthetic/staging review only; do not open its rich-edited records in V1 (older schema readers fail closed).

V2 production follow-up: ENEX import supports multiple-file selection with independently editable filename-derived notebook proposals or existing destinations, retaining confirmed batch resume mappings. Attachment materialization uses bounded writes/hashing rather than one disk write per decoded base64 quartet. Integrity, source archives, checkpoint durability and conflict protection remain required; actual iCloud import throughput remains manual acceptance.
