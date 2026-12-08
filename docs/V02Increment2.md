# V0.2 Increment 2 — Basic Notebook Management completion report

Status: implemented and automatically validated; awaiting Bill’s review. Actual screenshots and measured results are recorded below. Approved engineering baseline: `719c077`. Increment 1 accessibility observations and unverified interactive checks remain retained. Increment 3 is not authorized.

## Implemented functionality

- Persistent actual notebooks replace demonstration-only choices. Native File → New Notebook (Shift-Command-N), sidebar and review actions create notebooks; context Rename updates names without changing identity. Native sheets support Return/Escape and visible invalid/duplicate errors. Save failures retain existing names, drafts and files. A successful retry clears prior validation banners.
- Names support canonical Unicode, spaces, apostrophes and display punctuation, including `/` and `:`. Only outer whitespace, empty/control/newline values and names longer than 100 characters are constrained. Case-insensitive canonical duplicate names are rejected for new changes; diacritically distinct names remain distinct.
- Sidebar notebooks are alphabetically sorted with actual counts. Counts include non-cancelled saved assignments and pending visible assignments (human draft first, otherwise suggested metadata); cancelled imports are excluded consistently with All Documents. One metadata pass builds counts at refresh. No PDF is loaded for counting or filtering. Empty notebooks show an empty state; navigating away clears an unrelated selection after safely flushing its draft. The selected destination persists by stable library UUID.
- Review assignment uses the actual UUID catalog. New Notebook from review creates and assigns explicitly. Manual filing works without AI. Saved documents remain read-only and expose an explicit Move to Notebook sheet. Moving one saved document changes only its approved assignment and revision/provenance; it does not rename/move the PDF or overwrite other approved fields, suggestions or review drafts.
- Detailed/Compact list preferences, extension visibility, locale-aware dates, inspector sections, native appearance and narrow-window presentation remain intact. A nested notebook sheet is hosted from the compact review inspector; its targeted native validation is included in the final suite.

## Notebook schema and storage

Authority is `notebooks.json` relative to the library root, using portable UTF-8 JSON and UTC whole-second ISO timestamps. Catalog schema 1 contains a revision (UUID, parent UUID, number), current records and notebook history. Each NotebookRecord schema 1 has stable UUID, display name, createdAt, modifiedAt and revision ancestry. Creation/import stores an initial historical version; rename appends a version preserving UUID and creation timestamp. This preserves notebook name history without implementing a history/rollback UI.

LocalLibraryStore owns atomic whole-catalog publication under its existing single-writer lock. The new catalog is assigned to in-memory state only after a successful write. Invalid/unsupported existing catalog data is preserved and rejected rather than overwritten with defaults. Ordinary new libraries start empty. Only a newly opened, dedicated fictional demonstration library explicitly seeds the three sample notebooks. No notebook directory, absolute path, machine identifier, database or network dependency is added.

DocumentMetadata schema stays 1 with additive optional notebookAssignmentHistory entries (`from`, `to`, date, revisionID). Old JSON without this field still decodes. A move verifies original integrity and expected document revision before publishing canonical approved metadata atomically. Failed publication leaves prior canonical metadata and the original intact. The retained staging copy remains a recovery copy, not a second authority for saved assignments. Existing review drafts deliberately retain their prior contents.

## Existing-library compatibility and migration

Existing manifest schema 1 and its UUID/name pairs are inspected without replacing it. If notebooks.json is absent, one atomic catalog publication imports those identities and initial versions. The manifest remains byte-for-byte unchanged, and document metadata/originals are not rewritten by catalog migration. Subsequent opens read the authoritative catalog and do not repeat migration. Failed initial publication can be retried. Migration timestamps describe creation of the portable record at migration, not invented historical notebook creation dates.

Missing references are retained and displayed as unresolved; no name or identity is guessed. Duplicate legacy names keep separate UUIDs, display full UUID suffixes and cannot be resolved by AI without one unique match. Duplicate UUIDs or unsupported catalog schemas fail validation rather than silently merging records. Restore catalog, manifest and document metadata together: stale inline manifest names are a migration source, not an independent current backup. Older application binaries should not edit upgraded libraries because they do not understand the catalog.

A read-only aggregate inspection of the existing interactive LocalTestLibrary found a schema-1 manifest, three notebook identities and five canonical documents, all schema 1; its populated suggested/approved notebook references resolved to the legacy manifest IDs. No personal names, filenames, extracted text or PDF contents were output. **The development session did not open that library through LocalLibraryStore or execute its migration.** Migration and write tests use synthetic, temporary or UUID-isolated roots. The read-only integrity comparison after final validation matched all **87** checked existing library files (excluding the writer-lock file), with no new catalog created there. Personal paths/digests remain only in ignored local evidence; only this aggregate result is committed.

## AI classification integration

Inbox processing pins the actual catalog and revision. Apple page analysis uses the same choices for prompt construction, exact/conservative token counting and generation. Catalog names are encoded as JSON data, not instructions. Consolidation maps only a unique normalized existing name to its UUID. Unknown/ambiguous results remain unassigned with a review warning; AI cannot create notebooks. Manual review drafts are preserved during reanalysis, and users explicitly opt to apply suggestions.

AnalysisRun schema remains 1 with additive optional notebookCatalog (exact UUID/name choices) and notebookCatalogRevision. New checkpoints record both. Reuse requires identical catalog context and revision as well as all existing source/extraction/provider/policy/budget checks. Legacy checkpoints lacking catalog context are decoded/preserved but not reused. Rename/create does not itself trigger analysis or rewrite saved assignments. Catalog changes during a future caller's active run cannot change its pinned vocabulary; the next run evaluates current compatibility.

The accepted filename-generation/refinement instructions and schemas are unchanged. Extraction/OCR, evidence validation, filename safety/collisions, original integrity and manual approval remain protected. Large catalog prompts are counted in existing context capacity; if a vocabulary cannot fit, analysis fails within the existing budget/manual-fallback behavior rather than silently dropping choices. No editable AI instructions are implemented.

## Architecture decisions and future compatibility

ADRs 050–054 document catalog authority/history, conservative migration, explicit approved moves, catalog-aware AI and count/navigation rules. Stable library/notebook UUIDs, portable record revisions, original paths and platform-independent Core values support future iOS/web readers, ENEX mappings, shared roots and NAS replicas. No future functionality is implemented by these types.

Future parent-stack UUIDs, order/archive fields and external migration IDs require explicit versioned extensions and validation while retaining identity. Authorization-bearing schemas must fail closed on incompatible clients. The current local lock, atomic publication and linear revision ancestry are **not** cross-host synchronization, conflict resolution, authorization or a versioned backup system. Coherent replica publication and independent recovery remain future feasibility work in RemoteAccess.md.

## Full package regression

`swift test --package-path Packages/DocVaultKit --scratch-path .local/SwiftBuild` passed **114 tests**: 41 Core and 73 Services. Log: `.local/increment2-final-package.log`. Existing regressions remain, with targeted notebook tests for create/rename/relaunch, UUID/history preservation, duplicate/invalid/Unicode names, empty notebooks, count rules, legacy and unresolved metadata compatibility, idempotent/retry migration, failed persistence, actual-catalog reanalysis preserving manual assignment, invalid/ambiguous suggestions, checkpoint incompatibility and invalid/stale/failed approved moves with unchanged source checksums. The older manifest-read test now explicitly constructs a pre-catalog synthetic library, avoiding replacement of a new authoritative catalog from stale manifest entries.

## Full native regression

**All 11 native UI methods passed with zero failures**: ten functional scenarios and one observational accessibility method covering six states. Log: `.local/increment2-final-native.log`; bundle: `.local/DerivedData/Logs/Test/Test-DocVault-2026.12.07_18-34-10--0600.xcresult`. Test execution took **664.47 seconds** on macOS 27.2.1 / Xcode 27.2. This run compiled the final application and test sources successfully, including stale-validation-banner recovery, full legacy identity labels and nested narrow creation.

The existing standalone date/filename presentation harness also compiled against final sources and passed all **13** checks: `.local/increment2-presentation-checks.log`. Protected naming/refinement files, page system instructions and the generated page-analysis output schema were verified byte-for-byte against 719c077.

Earlier targeted notebook workflow passed; a test initially addressed a duplicate content heading instead of the sidebar and was corrected to use sidebar accessibility identity. Intermediate full runs stopped for implementation corrections are retained locally and are not counted as successful full-suite results. Final native coverage includes the existing diagnostic/manual filing/OCR/cancellation/draft-failure/navigation/date/tag/preferences regressions, actual catalog create/rename/move/relaunch/filtering and compact-inspector notebook creation.

## Performance measurement

The actual final benchmark ran after UI automation and attachment export completed, on Apple M3 Pro / 18 GiB / macOS 27.2.1, arm64. It used an unoptimized swiftc harness linked against Debug Core and the actual app projection. Fifteen measured iterations, **5,000 documents and 100 notebooks**, including 4,500 active assignments and ten empty notebooks:

| Measured operation | Median | Maximum |
|---|---:|---:|
| One-pass counts for all documents | 4.628 ms | 4.878 ms |
| Visit all 100 notebooks sequentially, name sorting | 372.445 ms total | 430.716 ms total |
| One notebook plus filename/title filtering | 3.789 ms | 3.997 ms |

[Recorded measurement output](validation/V02NotebookNavigation.txt). These are actual single-session elapsed measurements, not estimates or guaranteed UI latency. The 100-notebook figure is a batch of 100 independent navigation projections, not one click. No PDF contents, thumbnails, disk startup, full SwiftUI rendering, iCloud or NAS performance was measured. Ordinary OS load and warm caches are uncontrolled. No new UI-scale disk-library benchmark or macOS 26 runtime claim is implied.

Reproduce after package build:

```sh
xcrun swiftc -parse-as-library -I .local/SwiftBuild/out/Products/Debug -L .local/SwiftBuild/out/Products/Debug -lDocVaultCore DocVault/WorkspaceSupport.swift DocVault/ReviewPresentation.swift Tools/NotebookNavigationBenchmark.swift -o .local/notebook-navigation-benchmark
.local/notebook-navigation-benchmark
```

## Actual application screenshots

All screenshots below were captured from the successful full native run and inspected for layout, clipping, labels, counts and preserved document presentation. Data is fictional; prepared fixture metadata is explicitly identified as manual, not presented as live AI output. Wide windows are 1320 × 860 points; narrow windows are 940 × 680 with the native compact inspector and nested notebook sheet. PNGs retain original XCTest window pixels (2× backing scale); no image edits or mockups.

| Requested view | Actual capture |
|---|---|
| Persistent notebooks/sidebar counts | [Sidebar](screenshots/V02Increment2/notebooks-01-persistent-sidebar.png) |
| New Notebook dialog | [New Notebook](screenshots/V02Increment2/notebooks-02-new-dialog.png) |
| Empty Unicode notebook | [Empty notebook](screenshots/V02Increment2/notebooks-03-empty-notebook.png) |
| Actual notebook selection during review | [Review assignment](screenshots/V02Increment2/notebooks-04-review-assignment.png) |
| Notebook containing a saved document | [Filled notebook](screenshots/V02Increment2/notebooks-05-containing-document.png) |
| Rename Notebook interaction | [Rename dialog](screenshots/V02Increment2/notebooks-06-rename-dialog.png) |
| Explicit approved-document destination/confirmation | [Move confirmation](screenshots/V02Increment2/notebooks-07-move-confirmation.png) |
| Moved document/light appearance | [Light workspace](screenshots/V02Increment2/notebooks-08-moved-document-light.png) |
| Moved document/dark appearance | [Dark workspace](screenshots/V02Increment2/notebooks-09-moved-document-dark.png) |
| Native nested creation in narrow review | [Narrow dialog](screenshots/V02Increment2/notebooks-10-narrow-create-dialog.png) |
| Narrow inspector after assignment | [Narrow assigned](screenshots/V02Increment2/notebooks-11-narrow-review-assigned.png) |

![Notebook assignment during review](screenshots/V02Increment2/notebooks-04-review-assignment.png)

![Explicit move confirmation](screenshots/V02Increment2/notebooks-07-move-confirmation.png)

![Dark workspace after moving the saved document](screenshots/V02Increment2/notebooks-09-moved-document-dark.png)

## Accessibility and remaining limitations

The accepted Increment 1 [refinement report](V02Increment1Refinement.md) retains all prior raw findings and the eleven-flag investigation. Observational audit execution is not an accessibility pass. Fresh six-state records retain every finding, with no application-description flags in these states and **61 repeated application/undetermined contrast observations** (52 failed, 9 nearly passed). These are not 61 unique defects. PDF-area and structural-framework categories are provisional, not blanket exclusions or a passing accessibility result.

| State / image | App contrast observations | PDF-area observations | Framework structural descriptions | Raw findings |
|---|---:|---:|---:|---|
| [Light primary](screenshots/V02Increment2/audit-Light-primary.png) | 11 | 12 | 8 | [All 31](screenshots/V02Increment2/accessibility-Light-primary.txt) |
| [Light Document Information](screenshots/V02Increment2/audit-Light-information.png) | 12 | 12 | 8 | [All 32](screenshots/V02Increment2/accessibility-Light-information.txt) |
| [Light Additional Metadata](screenshots/V02Increment2/audit-Light-secondary.png) | 11 | 12 | 8 | [All 31](screenshots/V02Increment2/accessibility-Light-secondary.txt) |
| [Dark primary](screenshots/V02Increment2/audit-Dark-primary.png) | 9 | 12 | 8 | [All 29](screenshots/V02Increment2/accessibility-Dark-primary.txt) |
| [Dark Document Information](screenshots/V02Increment2/audit-Dark-information.png) | 9 | 12 | 8 | [All 29](screenshots/V02Increment2/accessibility-Dark-information.txt) |
| [Dark Additional Metadata](screenshots/V02Increment2/audit-Dark-secondary.png) | 9 | 12 | 8 | [All 29](screenshots/V02Increment2/accessibility-Dark-secondary.txt) |

Remaining contrast flags concern native sidebar counts/labels (including notebook counts), list dates/titles/selected metadata, billing-period labeling and native window title/subtitle text. Prior pixel/audit disagreements remain unresolved; this increment does not assert them all false or claim contrast certification. PDF-area findings include source text and PDFKit containers; structural groups contain separately exposed children. Each raw observation retains its element identity/value/frame for follow-up. New controls change the audit surface, so raw counts are not a direct pass/fail improvement metric. VoiceOver, comprehensive Full Keyboard Access, Increase Contrast/Reduce Motion, physical external monitors, full-screen transitions and macOS 26 runtime remain unverified unless explicitly performed. Automated scripted keyboard checks are not Bill's interactive acceptance.

No notebook deletion, stacks/nested folders, custom ordering, archive, annual rollover, advanced tags, bulk moves, editable AI instructions, ENEX migration, production iCloud, shared permissions, NAS sync, remote API/web/iOS, full-text search or scanner integration is implemented. There is no notebook history/rollback UI or independent backup product. Long names/UUID suffixes may truncate in a narrow sidebar; native selection/rename controls and accessibility values retain the full strings. Live classification accuracy across varied personal taxonomies has not received a new interactive acceptance study; deterministic context/resolution/checkpoint tests and the existing on-device analysis path were validated. Catalog names/history are user configuration and remain outside Git; committed data is fictional. Missing/corrupt authority requires recovery, never default overwriting.

## Interactive review instructions

1. Open the isolated Fictional Demonstration Library. Use File → New Notebook or Shift-Command-N; try Return/Escape, whitespace, Unicode and duplicate names.
2. Select an empty notebook, then one with pending/saved documents. Check counts, alphabetical sorting, filtering and Detailed/Compact preferences. Cancelled documents should be excluded from notebook counts.
3. Review a pending fictional document. Create a notebook from its inspector and change assignment before approval. Relaunch and confirm the draft assignment persists. AI unavailability must not prevent manual review/filing.
4. Right-click a notebook and rename it. Check sidebar, inspector, rows and assignments retain identity; a duplicate/invalid name should not replace the old name.
5. Open a saved fictional document, choose Move to Notebook, review the destination and confirm. Check the approved filename and other metadata remain unchanged, then relaunch and browse the destination.
6. Inspect light/dark and narrow-window creation, focus order, inspector scrolling and actual assistive technology. Record any accessibility issue; no unperformed check is pre-marked passed.
7. Before opening an existing interactive library with the new build, retain a separate copy of the full library for independent recovery. No reset is needed; catalog migration preserves original IDs and files. No migration was executed against personal data by development.

## Files modified, Git and review gate

Core: NotebookCatalog, DocumentMetadata, AnalysisModels and AnalysisConsolidation. Services: LocalLibraryStore, InboxProcessor, LongDocumentAnalyzer and Apple provider catalog context. App: LibraryViewModel, LibraryView, WorkspaceSupport, DocVaultApp and isolated DemonstrationLibrary seeding. Tests: Core notebook cases, store notebook cases, existing legacy-manifest fixture, checkpoint tests and native UI scenarios. Tools: NotebookNavigationBenchmark. Documentation: requirements, architecture/decisions, data model, UI, AI strategy/security, testing, roadmap, README, CHANGELOG, AGENTS and this report/screenshot evidence.

**Engineering commit: `69a48f0` — `feat: add persistent basic notebook management`.** The working tree was verified clean immediately after that local commit. This documentation-only closeout records its identity; no application or test changes followed the successful final validation. No push was performed. No push is authorized. Stop after Increment 2 for review; **Increment 3 — Editable AI Instructions has not begun**.

### Modified source, test, tool and documentation files

```text
AGENTS.md
CHANGELOG.md
DocVault/DemonstrationLibrary.swift
DocVault/DocVaultApp.swift
DocVault/LibraryView.swift
DocVault/LibraryViewModel.swift
DocVault/WorkspaceSupport.swift
DocVaultUITests/DocVaultUITests.swift
Packages/DocVaultKit/Sources/DocVaultCore/AnalysisConsolidation.swift
Packages/DocVaultKit/Sources/DocVaultCore/AnalysisModels.swift
Packages/DocVaultKit/Sources/DocVaultCore/DocumentMetadata.swift
Packages/DocVaultKit/Sources/DocVaultCore/NotebookCatalog.swift
Packages/DocVaultKit/Sources/DocVaultServices/AppleLocalAIProvider.swift
Packages/DocVaultKit/Sources/DocVaultServices/ApplePageAnalysisProvider.swift
Packages/DocVaultKit/Sources/DocVaultServices/InboxProcessor.swift
Packages/DocVaultKit/Sources/DocVaultServices/LocalLibraryStore.swift
Packages/DocVaultKit/Sources/DocVaultServices/LongDocumentAnalyzer.swift
Packages/DocVaultKit/Tests/DocVaultCoreTests/NotebookCatalogTests.swift
Packages/DocVaultKit/Tests/DocVaultServicesTests/LocalLibraryStoreTests.swift
Packages/DocVaultKit/Tests/DocVaultServicesTests/LongDocumentTests.swift
Packages/DocVaultKit/Tests/DocVaultServicesTests/NotebookStoreTests.swift
README.md
Tools/NotebookNavigationBenchmark.swift
docs/AI-Strategy.md
docs/Architecture.md
docs/ArchitectureDecisions.md
docs/DataModel.md
docs/Requirements.md
docs/Roadmap.md
docs/Security.md
docs/TestingStrategy.md
docs/UI-Design.md
docs/V02Increment1Refinement.md
docs/V02Increment2.md
docs/validation/V02NotebookNavigation.txt
```

Screenshot/audit evidence: `docs/screenshots/V02Increment2/` (17 actual PNG captures, geometry records and six raw audit text records). Personal libraries, configurations, digests and raw UI hierarchies remain outside Git.
