# V0.2 Increment 1 — visual and usability refinement

Historical closeout status: engineering milestone accepted by Bill at `719c077`. All recorded accessibility findings and unverified interactive checks below remain retained. Current authorized notebook work is recorded in [V02Increment2.md](V02Increment2.md). Engineering baseline `f7c3bd4` and completion documentation `414b195` were accepted by Bill. Later permanent remote-access planning remains intact. This pass stops for visual review before Increment 2.

## Scope and resulting behavior

The existing native three-column workspace and services remain in place. Descriptive filename, notebook, editable tags and summary now lead the inspector. Remaining information uses Document Information, Additional Metadata, AI Suggestions, Evidence & Warnings, Extraction & Analysis, and Provenance & Diagnostics disclosures. Document Information contains type, organization, ISO date, billing period and amount; precision, title and currency code are secondary. Existing suggestions can still be applied explicitly in AI Suggestions. Warnings retain a visible disclosure reminder. Approval and cancellation remain fixed below the scroll area. Saved documents retain a read-only presentation with original-preservation status.

A single wrapping chip control replaces duplicate chips and comma-separated editing. Return or the Add button adds a tag; each remove button removes its tag; Backspace in the empty entry removes the last tag. Existing values, spelling, order and duplicate values are preserved until explicitly edited. A partially typed new tag is committed only by Return/Add; selecting another document clears that unfinished entry. Committed edits use the existing draft persistence and manual approval path. There is no catalog or advanced tag management.

Detailed list mode retains lazy PDF thumbnails, notebook and status. Compact mode uses smaller thumbnails, filename and meaningful date, with processing status when relevant. A list menu and native General Settings persist the display choice and optional hiding of terminal PDF extensions. These preferences change presentation only: full filenames remain in the review/saved inspector, provenance and storage. Titles already contained in descriptive filenames are omitted; additional titles remain in Detailed mode. A Finder-style table is deferred.

List dates and read-only date metadata use the current locale. Month-only values display a month and year, day values display a localized abbreviated date, and years remain years. Stored ISO values and precision are unchanged. Editable dates retain explicit ISO format labels; invalid existing values fall back to their original text rather than being silently repaired.

The sidebar destination is now Cancelled, with preserved/recoverable help. Import PDF, Analyze and Inspector use native text/icon labels, help and accessibility labels. System semantic label colors strengthen inspector captions and sidebar headings across appearances without fixing colors to light/dark RGB values. Row text inherits the native selected/unselected foreground rather than resolving a label color independently of selection. Chip outlines remain visible in light mode. The native tag field explicitly receives the disabled state while its document is processing; saved tags have no editing controls.

## Preservation boundaries

A final diff against `f7c3bd4` confirmed no changes to package sources, LibraryViewModel, PDFWorkspace, ExtractionViews or DemonstrationLibrary. AI naming instructions, analysis schemas, OCR, context budgeting, evidence validation, duplicates, storage services, approval logic and PDF processing remain unchanged. No new metadata fields or dependencies, notebook creation/renaming, editable AI instructions, network services, NAS/iCloud configuration or production-library changes are included. Tests use isolated UUID library roots and fictional PDFs. Remote access remains future planning only.

## Validation

### Full package suite

`swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild` passed **101 tests**: 36 Core and 65 Services. Log: `.local/refinement-package-tests.log`. Package sources are unchanged from the accepted engineering baseline.

### Targeted presentation checks

**13 checks passed** against the actual app presentation sources compiled with DocVaultCore. Log: `.local/refinement-presentation-checks.log`. Coverage includes English/French day/month/year formatting, invalid-value fallback, preserving source values/precision, terminal-extension visibility and informative versus redundant titles. Reproduce with:

```sh
xcrun swiftc -parse-as-library -I .local/SwiftBuild/out/Products/Debug -L .local/SwiftBuild/out/Products/Debug -lDocVaultCore DocVault/WorkspaceSupport.swift DocVault/ReviewPresentation.swift Tools/WorkspacePresentationChecks.swift -o .local/workspace-presentation-checks
.local/workspace-presentation-checks
```

### Full native regression suite

The full native suite passed **9 test methods with zero failures**: eight functional regressions and one observational accessibility method covering six states. Log: `.local/refinement-validated-ui-tests.log`; result bundle: `.local/DerivedData/Logs/Test/Test-DocVault-2026.12.07_17-51-34--0600.xcresult`. Execution took 562.44 seconds. The application and UI test target compiled successfully in this run.

Coverage includes import/manual approval/relaunch with unchanged source bytes, OCR modes and Deep Analysis preserving manual drafts, cancellation/recovery, processing cancellation while browsing another document, tag input disabled during processing, injected draft-write failure, filtering/list keyboard navigation, PDF controls, inspector visibility/restoration, native Settings appearance and actual window sizes. New refinement coverage exercises Return/Add-button insertion, ordinary text Backspace, empty-entry Backspace removal, per-chip mouse removal, preservation of existing tags, draft switching/relaunch, manual approval and saved read-only tags, primary versus secondary inspector fields, locale-readable dates, Detailed/Compact and extension preferences.

The follow-up tag/preferences test also passed with explicit post-relaunch Compact-mode verification and the saved inspector's month-only date/billing period assertion: `.local/refinement-saved-date-ui.log`, bundle `Test-DocVault-2026.12.07_18-01-26--0600.xcresult` (39.22 seconds). The application source was unchanged after the full successful run. The final visual-test-only follow-up also passed: `.local/refinement-settled-visual-ui.log`, bundle `Test-DocVault-2026.12.07_18-03-31--0600.xcresult`. It asserts that the wide inspector disappears after narrowing, then captures the settled workspace and verifies the compact inspector sheet. Both follow-ups changed test assertions/capture synchronization only; application source remained the exact version validated by the full suite. Earlier unsuccessful attempts are retained locally: an offscreen OCR mode interaction, missing test-window initialization and tag-input identifier propagation were corrected; a real empty-field Backspace handling issue was resolved with the native text delegate. A subsequent in-progress run was deliberately stopped to add disabled-state propagation and its processing regression assertion. These attempts are not counted as successful full-suite validation.

### Visual evidence

Actual native window captures use fictional PDFs and isolated test libraries. Light/dark, awaiting-review, saved, expanded metadata, Detailed/Compact and native Settings captures were inspected for wrapping, contrast, footer visibility and overlap. Standard workspace captures are 1320 × 860 points; narrow captures are 940 × 680, with a 380 × 600 inspector sheet. PNGs retain the original XCTest screenshot pixels (2× backing scale); no mockups or image edits. The initial narrow screenshot caught an in-progress inspector transition, so its replacement waits for inspector closure rather than presenting a clipped intermediate frame as final behavior.

Automated checks and screenshot inspection are not Bill's interactive acceptance. The native accessibility test records findings rather than asserting an accessibility pass.

## Accessibility investigation

The earlier eleven flags are the investigation baseline in [the original audit](screenshots/V02Increment1/accessibility-audit.txt). The previous broad disabled-element exclusion has been replaced by raw retention with provisional categories for PDF-area content, structural framework containers and application/undetermined elements. PDF-area classification alone does not establish that a finding belongs to the PDF rather than a PDFKit control. Every observation remains available for review.

Read-only pixel inspection found genuine weak native sidebar section headings in the old dark capture: representative solid text `(85,89,101)` against `(34,38,50)` gives approximately **2.16:1**. Explicit semantic label colors produce `(232,233,234)` on the same background, approximately **12.42:1**. An intermediate refinement exposed another genuine issue: independently resolved row label colors stayed dark on blue selection (approximately **3.50:1**). Inheriting native selection foreground produces white on `(41,98,217)`, approximately **5.46:1**, verified in actual Detailed/Compact captures. Measurements describe sampled solid foreground/background pixels; antialiasing, alternate accents, inactive selection and system accessibility settings require broader human testing.

The prior eleven application findings are tracked individually:

| Earlier flag | Investigation / disposition |
|---|---|
| Inbox count 2 | Native count retained. Sampled black on near-white `(236,237,238)` is approximately 17.91:1; raw audit disagreement remains recorded, not waived. |
| Needs Review count 2 (nearly passed) | Same native count styling retained; inspect fresh audit and both appearances. No finding suppressed. |
| List year 2026 | Year remains year-only. Native foreground now inherits selection state. Fresh observation retained. |
| Home insurance coverage | Redundant title omitted because its words are already in the descriptive filename. This is information hierarchy, not a claimed contrast correction. |
| Desk lamp receipt | Retained in Detailed mode because “receipt” adds information beyond the purchase filename. Native row foreground inherits selection. |
| 2026-12-02 | Read-only display is now locale-aware (Dec 2, 2026 in the test locale), with native row foreground; stored value is unchanged. |
| Bills 2026 in selected row | Corrected selected-row foreground inheritance; actual selected caption is white on blue. |
| Filename caption | Now Descriptive filename with explicit semantic label color. Representative light pixels `(77,77,77)` on white give approximately 8.45:1; fresh raw findings remain recorded. |
| Title caption | Preserved under Additional Metadata; audit it expanded and scrolled into view. Disclosure placement alone does not resolve contrast. |
| Merchant / organization caption | Now Organization under Document Information; audit expanded and scrolled into view, using semantic label color. |
| Amount caption | Preserved as Amount (decimal) under Document Information; audit expanded/scrolled, using semantic label color. |

Final raw findings remain recorded without exclusions. All **54 application/undetermined observations are contrast flags** (including “nearly passed”); there are no application-control description flags in these states. These are repeated observations across six states, not 54 unique defects or a passing contrast result.

| State / screenshot | App or undetermined contrast | PDF area observations | Framework structural descriptions | Raw record |
|---|---:|---:|---:|---|
| [Light primary](screenshots/V02Increment1Refinement/audit-Light-primary.png) | 8 | 12 | 8 | [All 28](screenshots/V02Increment1Refinement/accessibility-Light-primary.txt) |
| [Light Document Information](screenshots/V02Increment1Refinement/audit-Light-information.png) | 9 | 12 | 8 | [All 29](screenshots/V02Increment1Refinement/accessibility-Light-information.txt) |
| [Light Additional Metadata](screenshots/V02Increment1Refinement/audit-Light-secondary.png) | 8 | 12 | 8 | [All 28](screenshots/V02Increment1Refinement/accessibility-Light-secondary.txt) |
| [Dark primary](screenshots/V02Increment1Refinement/audit-Dark-primary.png) | 9 | 12 | 8 | [All 29](screenshots/V02Increment1Refinement/accessibility-Dark-primary.txt) |
| [Dark Document Information](screenshots/V02Increment1Refinement/audit-Dark-information.png) | 11 | 12 | 8 | [All 31](screenshots/V02Increment1Refinement/accessibility-Dark-information.txt) |
| [Dark Additional Metadata](screenshots/V02Increment1Refinement/audit-Dark-secondary.png) | 9 | 12 | 8 | [All 29](screenshots/V02Increment1Refinement/accessibility-Dark-secondary.txt) |

Remaining flags concern native sidebar values, year/day labels, selected filename/notebook text, some Document Information labels and native dark window title/subtitle text. Inspected screenshots and representative pixel measurements disagree with several audit classifications, including white selected captions. Those disagreements remain unresolved observations; they are not blanket false-positive declarations. Expanded/scrolled Organization, Amount, Title and currency controls are visible in the retained audit screenshots. Their absence from a particular result is not a human accessibility signoff.

Framework findings refer to disabled, noninteractive groups containing separately exposed children. PDF-area records include authored fictional PDF text and unnamed PDFKit/source containers; they remain provisional until individually inspected with assistive technology. PDF content remains byte-preserved; neither PDF colors nor audit results were modified to manufacture a pass.

## Screenshot gallery

| Actual view | Evidence |
|---|---|
| Refined light workspace / everyday review fields | [Light workspace](screenshots/V02Increment1Refinement/01-light-workspace.png) |
| Inbox awaiting manual review / fixed approval controls | [Awaiting review](screenshots/V02Increment1Refinement/02-awaiting-review.png) |
| Refined dark workspace / distinct saved inspector | [Dark workspace](screenshots/V02Increment1Refinement/03-dark-workspace.png) |
| Saved receipt / read-only tags and summary | [Saved document](screenshots/V02Increment1Refinement/04-saved-document.png) |
| Detailed rows / full PDF extensions | [Detailed list](screenshots/V02Increment1Refinement/05-detailed-list.png) |
| Compact rows / display-only hidden extensions | [Compact list](screenshots/V02Increment1Refinement/06-compact-list.png) |
| Narrow workspace after native inspector closure | [Narrow workspace](screenshots/V02Increment1Refinement/07-narrow-workspace.png) |
| Narrow native inspector sheet / saved presentation | [Narrow inspector](screenshots/V02Increment1Refinement/08-narrow-inspector.png) |
| Saved month-only dates / full actual filename | [Saved Document Information](screenshots/V02Increment1Refinement/09-saved-document-information.png) |
| Native General Settings / real display preferences | [General Settings](screenshots/V02Increment1Refinement/10-native-settings.png) |

![Refined light workspace](screenshots/V02Increment1Refinement/01-light-workspace.png)

![Refined dark workspace](screenshots/V02Increment1Refinement/03-dark-workspace.png)

![Compact list and editable chips](screenshots/V02Increment1Refinement/06-compact-list.png)

![Saved inspector with month-only dates](screenshots/V02Increment1Refinement/09-saved-document-information.png)

## Known limitations and unverified checks

Compact mode limits names to two lines; Detailed uses three. Full names remain available in help and the inspector. Secondary sections may require scrolling in shorter windows. New tag entry text requires Return/Add to become a persisted tag; unfinished entry text is cleared when changing documents. No full table, tag catalog, notebook editor or AI instruction editor is included.

Keyboard checks actually performed include list Up/Down selection, ordinary text editing, tag Return/Backspace, native menu shortcuts and Option-Command-I inspector toggling. This is not exhaustive focus-order or VoiceOver testing. VoiceOver, comprehensive Full Keyboard Access traversal, Increase Contrast/Reduce Motion, physical external monitors, full-screen transitions and macOS 26 runtime remain unverified. Runtime validation used macOS 27.2.1 / Xcode 27.2 on this Mac; minimum-target compilation does not establish macOS 26 runtime acceptance. No unperformed interactive acceptance is marked passed.

## Review gate

Validated changes and reviewed fictional screenshot/audit evidence are committed locally with this report. No push or production-library operation was performed.

At this historical closeout, Increment 2 had not begun. Bill subsequently accepted the engineering milestone at 719c077 and authorized Increment 2 only; see V02Increment2.md. That authorization does not convert any unperformed interactive/accessibility check into a pass.
