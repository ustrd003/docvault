# Architecture

## V0.2 Increment 2 notebooks

NotebookCatalog and NotebookRecord are platform-independent Core values. LocalLibraryStore remains the single-writer actor under the existing library lock; it owns an atomic portable `notebooks.json` snapshot, including current records and historical notebook versions. The old `library.json` retains library identity and its legacy notebook list unchanged; once present, `notebooks.json` is the notebook authority. Fresh ordinary libraries are empty; only explicit creation of a new isolated fictional demonstration seeds sample notebooks.

Legacy manifest UUID/name pairs are imported without touching documents. Missing references remain unresolved, duplicate names keep separate UUIDs and gain display-only UUID suffixes, and ambiguous AI names resolve to no notebook. Duplicate UUID catalogs or unsupported schemas fail validation with files preserved. Failed catalog writes do not replace published memory/UI names. Migration has one atomic publication and is idempotent; malformed existing catalogs are not overwritten with defaults.

Native create/rename sheets and explicit approved-document move commands use the existing model/store boundary. Rename changes only the catalog. Move verifies the original and atomically updates canonical approved metadata with revision/assignment history, preserving all other approved fields, artifacts and review drafts. No notebook filesystem folders are created. Counts are calculated once per metadata refresh; list filtering/sorting retains the background projection and lazy thumbnails. Navigation preferences use the portable library UUID, not a machine path.

InboxProcessor captures the catalog before analysis. Apple page analysis uses that same immutable snapshot for prompt construction, token counting and generation; consolidation resolves only unique catalog names to UUIDs. Checkpoints record catalog choices and catalog revision; old checkpoints lacking this context and changed catalog snapshots are incompatible for resumption. Original artifacts remain retained. Filename instructions, schemas, extraction and evidence algorithms are unchanged; only classification context and compatibility are extended. An oversized vocabulary is not silently truncated: existing budget failure/manual fallback applies.

This is local single-writer operation, not distributed synchronization. Future publication must coordinate catalog/document revisions and implement authorization/conflicts before remote editing; local atomic writes and revision ancestry alone do not solve that. Preserve the future remote-access constraints below. No speculative network service or dependency was introduced.

## V0.2 Increment 1 workspace

The app presentation now uses NavigationSplitView and native inspector/Settings scenes. LibraryViewModel retains LocalLibraryStore and InboxProcessor as the lifecycle authority. Selection flushes pending drafts and guards asynchronous loads with a generation token; completing a job refreshes its record without stealing another selection. Progress and cancellation belong to the job, independently of the selected document. Saved metadata and manual review are separate presentations. No batch architecture or new dependency is introduced.

Increment 1 initially exposed the manifest catalog read-only. Increment 2 above supersedes that notebook-specific limitation while preserving manifest bytes and notebook UUIDs; unknown references remain visibly unresolved. A serial actor renders first-page PDF thumbnails to transferable data, caching at most 200 images/12 MiB; PDFKit objects stay within their worker. Native PDFView objects never save or rotate source bytes.

DemonstrationLibrary-v1 is a separate Application Support root created only on explicit opening. Five fictional PDFs and manual metadata are seeded only at initial creation; no reset/delete action exists. UUID test libraries and test preference suites remain isolated. AnalysisProgress adds nonpersisted refinement-stage information and the analyzer forwards existing refinement checkpoints to progress; at Increment 1, naming prompts, schemas, decisions and checkpoint compatibility were unchanged. Increment 2 above extends notebook context/checkpoint compatibility only. See V02Increment1.md for verification and limitations.


Approved: one Xcode macOS application, one local Swift package with DocVaultCore and DocVaultServices, Swift Testing and XCTest UI tests, macOS 26 minimum subject to compilation. No external dependencies. Foundation Models is SystemLanguageModel only; no cloud fallback.

DocVaultCore holds portable value types, validations and the AI provider contract. DocVaultServices adapts Apple frameworks. The application owns UI state on the main actor. Async inference uses the framework's asynchronous API and a fresh session per run. A diagnostic executable reuses the service without the GUI. Future file-processing work must not block the UI.

Suggested values are never approved values. Stage imports privately before approved library publication; staging must be durable and recoverable. Versioned JSON and files are authoritative; local SQLite FTS5 is derived and never synchronized. UUID document/notebook identities survive renames. SHA-256 establishes byte identity, not semantic identity.

## Provisional storage comparison

| Option | Strength | Cost/risk |
|---|---|---|
| Notebook folders + readable filenames | Familiar Finder browsing and manual export | Notebook rename/move affects many paths; collisions and sync churn; identity must still live in metadata |
| UUID document folders + readable filenames | Stable paths, contained attachments, less notebook-move churn | Less readable top-level Finder layout; needs complete human-readable export |
| Hybrid authoritative UUID tree + generated notebook export | Stable authority plus portable familiar view | Additional space; export must be clearly derived and rebuildable |

Sprint 1 prototype uses UUID folders; no storage implementation is authorized in Steps 1–3. Production selection requires Finder, rename, conflict, collision, backup and recovery experiments. Do not introduce symlinks or duplicated authoritative trees without a separate decision.

Separate library roots are proposed for personal, work and household sharing. A shared filesystem root exposes its contents according to filesystem sharing; notebook permissions cannot conceal files from participants. Two-account validation is required. NSFileCoordinator is a candidate for coordinated access, not a cross-device lock or transaction. Observation must tolerate duplicate/missing events and reconcile on launch.

Rich notes: evaluate sanitized portable HTML plus assets against alternatives; retain ENEX source for recovery. Dedicated mobile apps remain future work.

## Read-only PDF diagnostic follow-up

The user authorized read-only PDF testing after the initial milestone. PDFKit extraction is a bounded worker service returning page-labelled values; the UI requests only user-selected read-only file access. Analysis accepts general text through the existing provider abstraction. No persistent import or storage architecture is introduced. AI chooses filenames without a prescribed convention; safe-basename checks remain. See ADRs 014/015 and PDFDiagnostic.md.

## Persistent local test milestone

LocalLibraryStore is an actor with an advisory process writer lock. It owns a marked, sandbox-local test root outside Git/iCloud. Original bytes and versioned JSON remain authoritative; no database is introduced. InboxProcessor orchestrates PDF extraction and the existing LocalAIProvider with durable processing tokens, making late/stale responses rejectable. SwiftUI presents a minimal two-pane Inbox/Saved workflow, alongside the unchanged PDF Diagnostic tab; this is not the complete production interface.

Approval uses an isolated transaction directory, verified original copy and complete metadata before atomic same-volume publication into documents/. Recovery only publishes complete verified transactions that match staged revision ancestry and prior user approval. Incomplete/conflicting files are retained visibly. Stage copies remain after approval for recovery; independent cleanup/backups are future work. Same descriptive basenames coexist under different UUIDs, with no overwrite. See LocalTestLibrary.md for filesystem details and limitations.

## OCR and extraction-quality milestone

PDFTextExtractor runs page-by-page on a cancellable worker. It assesses each native layer, selects native text when adequate, otherwise renders a bounded crop-box image and uses VisionOCRRecognizer. Existing Text Only forbids OCR; Force OCR evaluates every nonblank applicable page. One page is rendered at a time inside an autorelease pool. Rotation correction is confined to temporary derived images; original PDFs are never written.

Core owns ExtractionConfiguration, quality assessment, page/result schemas, provenance and page-aware context plans. Services own PDFKit rendering, Vision revision 3 recognition, cancellation and persistence orchestration. An explicit checkpoint writer actor serializes per-page revision tokens. The existing two library modules and one Xcode app remain; no external dependency is added. CoreImage is used only to normalize a derived bitmap after Vision's text-box geometry identifies its orientation.

Extraction artifacts are immutable `extraction-<UUID>.json` files referenced by metadata path/checksum. This makes a previous checkpoint remain valid if a new artifact write or metadata-pointer publication is interrupted. Old/orphan derivatives remain recoverable; conservative cleanup preview is described below. Artifact schema v2 records source identity/hash, full configuration, engine/OS versions, timestamps, per-page method/status/text/warnings/confidence/timing and document totals. Metadata schema stays v1 with additive optional extraction summaries/configuration and AI-basis hashes. Legacy artifacts remain readable and are upgraded only by explicit re-extraction.

Cache reuse requires matching document UUID, source checksum, configuration, algorithm/framework/OS signature and a completed artifact without missing pages. Partial/cancelled/interrupted results remain inspectable but are rerun. Partial AI input requires explicit consent. The Apple provider now uses bounded page-aware Quick/Deep processing; the legacy single-request API retains its compatibility guard. See OCR-Extraction.md and OCRMilestone.md.


## Bounded analysis and retention

`PageAnalysisProvider` extends the original provider protocol. `LongDocumentAnalyzer` selects pages, budgets/chunks with original character offsets, checkpoints requests, reports progress/cancellation and delegates deterministic evidence-linked consolidation to Core. `AnalysisRun` is the portable record; metadata holds a compact coverage summary and a checksummed immutable snapshot pointer. The UI exposes modes, coverage, conflicts/sections/provenance and existing reanalysis/cancel controls. No new service or dependency.

Store publication writes immutable `analysis-<run UUID>-<snapshot UUID>.json`, hashes it, then atomically updates metadata/revision. Staging recovery makes interrupted work retryable; completed matching chunks survive a restart. Approval copies current extraction, current analysis and its referenced older extraction basis if different. Reanalysis preserves the separate draft. Token/schema/context errors remain explicit partial/failed results; no missing pages are silently credited.

Cleanup scans owned staging/documents folders only, validates originals and known artifacts, protects every analysis basis and keeps two recent extra checkpoints. Active, cancelled, unknown, corrupt and transaction directories are retained. Preview audits under maintenance contain exact relative candidate paths, hashes, bytes and reasons. No deletion is implemented. Future cleanup must revalidate a fresh audit immediately before any explicit action, use a grace period/recoverable quarantine, coordinate active locks and retain the last known good version. Existing test-library deletion remains approval-gated.


## V0.1 naming acceptance correction

FilenameQuality adds lightweight source-based semantic lint and AI-only readability normalization. Page selection prioritizes explicit product/model/subject/date cues, and consolidation compares names across completed chunks. FilenameRefiningProvider is an optional capability behind the existing page provider, with one bounded extra request only when needed. It receives already analyzed slices; a focused factual schema produces complete alternative names, the best supported option is selected, and existing coverage does not expand merely because of refinement. New optional analysis fields retain assessments, alternatives, source evidence, budget/request/time and recovery state. No approved name or manual draft is rewritten. See AI-Strategy.md and FilenameAcceptance.md.


## Planned user-configurable AI instructions (accepted requirement; no implementation yet)

Keep protected application policy/enforcement separate from user-editable capability guidance. Privacy/security, local-only providers, untrusted source handling, schema/response validation, context/coverage limits, evidence, safe names/collisions, original integrity and explicit manual approval remain protected code paths; model instruction hierarchy alone cannot enforce them.

Resolve eight capability entries from versioned portable profile data and versioned factory advisory defaults. An override replaces only its capability's advisory text. Store personal profiles/immutable revisions outside Git in local Application Support; no automatic sync or library migration. Core owns values/codecs/canonical content identity, Services owns atomic storage and protected composition, and native Settings owns editable drafts/activation. Existing combined requests may consume multiple capability layers; this does not require eight calls.

Pin an effective snapshot at run start. Count all custom/default/protected/mode/catalog/schema/source/output layers. Record configuration revision/hash and behavior-affecting versions in provenance. Include the effective instruction and notebook-context hashes in checkpoint compatibility: changed configuration cannot mix with old completed chunks. Active jobs retain their old snapshot; no hot swap, bulk reanalysis, approved rename or draft replacement. Legacy runs remain readable without assuming compatibility.

Future prompt tests/comparisons use isolated local trial outputs and immutable selected source artifacts; they never publish authoritative document changes implicitly. Import/export/history/rollback are versioned and explicit. See AIConfiguration.md for accepted requirements and V02DesignPlan.md for proposed implementation increments, including the selected basic UUID notebook catalog work. No application source changes are made by this design record.


## Permanent future remote access — planning only

[RemoteAccess.md](RemoteAccess.md) records the accepted future client/storage boundary, architectural compatibility review and unperformed feasibility gates. Plan native macOS, native iPhone/iPad, read-only responsive web and secure off-home-network access for multiple individually authorized users, including separate Apple IDs. iCloud Drive remains the planned primary store for originals, attachments, rich notes and portable authoritative metadata. The Mac retains local/offline operation independently of any NAS/service.

Evaluate an explicitly authorized Mac publisher that hydrates iCloud placeholders and sends coherent checksummed file/metadata/extracted-text revisions to a DS923+ Docker serving replica. Do not assume native NAS iCloud synchronization or direct conventional-browser access to private iCloud Drive. The NAS must serve committed authorized replicas while the Mac is offline. It may maintain its own rebuildable FTS5 index, with PostgreSQL evaluated only if measured requirements justify it; never replicate a live Mac index. Independent versioned backup/recovery is a separate role from replication.

Evaluate an authenticated REST API and read-only web/iOS access over preferred private Tailscale connectivity, or authenticated HTTPS proxy/tunnel alternatives. API and index authorization must protect results, snippets, counts, metadata, summaries, thumbnails, previews and downloads. Identity/grant authority, Apple-ID mapping, stale-index policy checks and revocation while the Mac is offline remain explicit design decisions. Network reachability alone is not authorization; database ports must not be public.

ADRs 001/002 describe the current native application/repository, not a ban on future browser/server clients or iOS targets. ADR 004's on-device AI boundary remains intact. ADRs 017/018's actor/process lock and same-volume publication are local mechanisms, not distributed transactions. Preserve portable UUID/revision/hash artifacts and safe relative references; future schema evolution must account for the v1 decoder's unknown-field loss on edits. No speculative abstraction, service, dependency, entitlement or application-source change is introduced now. Production iCloud layout and sharing mechanics remain provisional; remote editing/uploads follow validated synchronization/conflict handling, not this requirement.

## V0.2 Increment 3 AI configuration implementation

Core defines portable configuration, factory resource, capability IDs, immutable snapshots and provenance. Services owns canonical SHA-256 identity, user-local actor persistence, token-capacity validation and protected composition. Native Settings owns editable drafts and explicit Save/Revert/default restores; it does not own processing policy. See ADRs 055–059 and AIConfiguration.md.

InboxProcessor pins configuration before extraction; LongDocumentAnalyzer uses that immutable snapshot for counting and requests. Factory-only composition is unchanged. Custom mode resolves all applicable capability advice into existing combined analysis/refinement requests with neutral structural guides and a protected system policy. Source slice coverage remains bounded and visible; oversized custom composition fails without silently reducing it. Configuration changes do not trigger processing, invalidate files, alter drafts or rename approved documents. Native app processing explicitly uses the private shared configuration store; deterministic package clients default to factory snapshots unless a store is injected. Developer baseline diagnostics remain explicitly factory-oriented and are not Settings prompt-testing UI.

Local settings are separate from iCloud-primary future document authority, rebuildable search and NAS replicas. Platform-independent metadata and stable UUID/revision references remain usable by future clients. No network adapters, remote configuration service or speculative synchronization abstractions are introduced.

## V0.4.2 isolated migration service

The existing LocalLibraryStore owns publication under its single-writer lock and portable notebook/tag/document authorities. A separate full-source XML delegate streams source-note XML/ENML and decoded resources into private staging; it never reuses truncated inspection records. Per-export archives and durable prepared file manifests precede atomic package publication and idempotent resume. Optional migration provenance and marker version 3 preserve old PDF decoding while preventing older binaries from editing migrated libraries. Migrated records use inert read-only placeholders with processing disabled. Mapping, reconciliation, security boundaries and limitations: [MigrationStrategy.md](MigrationStrategy.md). No wizard, production storage or synchronization is implemented.

## V0.4.3 wizard coordination

ENEXMigrationWizardService coordinates only an explicit isolated LocalLibraryStore; it never receives the active personal-library store. The native five-step window owns editable drafts, selection/save panels and cooperative progress/cancellation. Versioned library-bound plans reference verified source preparations and existing engine checkpoints. Proposed catalog UUIDs are created only after confirmed review; portable reports are read-only reconciliation data, not importable authority. Full behavior, retry/preservation boundaries and limits: [MigrationStrategy.md](MigrationStrategy.md).

## V0.5.1 monitored-folder capture

FolderCaptureService coordinates private versioned folder access/history and reuses the active LocalLibraryStore's Inbox authority, duplicate checks and capture-UUID import path. The app model polls while open; it installs no daemon/login item. Source completeness and checksum verification precede durable capture acknowledgement, optional source movement and independently queued InboxProcessor work. Native Scanner & Capture Settings owns explicit folder/options selection; no manufacturer driver or AI availability is required. Persistence/recovery, security-scoped access and validation limits: [FolderCapture.md](FolderCapture.md).
