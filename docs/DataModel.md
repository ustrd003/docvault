# Metadata schema v1

Implemented in DocVaultCore/DocumentMetadata.swift. JSON is portable and authoritative alongside original bytes. Document identity and revision identity are UUIDs, never names or paths. Timestamp JSON uses UTC ISO 8601 at whole-second precision; revision UUIDs distinguish updates within the same second.

| JSON field | Meaning |
|---|---|
| schemaVersion | Currently 1; unsupported versions are rejected and preserved |
| id | Stable document UUID |
| originalFilename | Original source basename, unchanged by AI or user filing edits |
| sourceFormat | pdf in this milestone; preserved output extension is .pdf |
| fileSize, sha256 | Original byte size and lowercase SHA-256 |
| importSource, importedAt | Capture mechanism and import timestamp, distinct from document date |
| createdAt, modifiedAt | Record timestamps |
| revision | UUID, parentID and monotonic number; ancestry information, not a full revision history |
| status | pendingImport, readyForAnalysis, processing, awaitingReview, approved, failed, cancelled |
| storedFilePath | Relative original.pdf in staging; descriptive approved basename in documents/ |
| extractedTextPath, extractedTextSHA256 | Optional page-text JSON derivative and its checksum |
| suggested | Optional original AI proposal; never replaced by human draft edits |
| reviewDraft | Optional human review draft, persisted as edits are committed by the UI |
| approved | Optional fields explicitly approved for filing; populated only during approval publication |
| aiProvider | Name, onDevice, optional generatedAt and durationSeconds; no invented model version |
| evidence | Field, optional original excerpt/claimed page, disposition and validation result |
| reviewWarnings, failureCode | Review/recovery diagnostics without content-bearing log messages |

Each suggested/reviewDraft/approved group is FilingMetadata: filename, optional title/type/documentDate/billingPeriod/notebookID/merchant/amount/summary, and tags. Suggested and approved filenames/notebook IDs/tags are therefore separately addressable in JSON. Empty optional values remain absent; no guessed dates, merchants or amounts are introduced. The initial model provider still generates the original diagnostic fields; merchant, amount and document date may be entered manually.

DocumentDate stores a value string and precision (year, month or day); validate actual calendar dates, never fill missing month/day. Billing period is an optional YYYY-MM and must not be confused with import/statement/due dates. MonetaryAmount uses a decimal string to avoid binary floating-point loss, plus an optional three-letter currency code. Notebook references are optional stable UUIDs into the actual persistent catalog. Basic notebook management is implemented in Increment 2; advanced organization and tag management remain deferred.

Extracted text is separate JSON with numbered page/text pairs. Evidence validation reports exact text match, whitespace-normalized match, unverified or missing, with matching page numbers. A text match is not factual verification of a field. Claimed-page mismatch remains unverified; paraphrase is never silently rewritten as a quote. Verification is recomputed against the checksummed derivative on recovery rather than trusted from cached JSON flags.

## Evolution

Schema version is checked before full decoding. Unknown versions, malformed records, unsafe paths and invalid hashes remain on disk with visible warnings, not rewritten or silently discarded. Add optional fields compatibly within v1; incompatible structural changes require an explicit version and migration with preserved backups and round-trip fixtures. Unknown extra v1 fields are not guaranteed to survive an edit by this initial decoder; future extensions that require retention must use a new version. No production migration is performed.

## Lifecycle

Import intent is persisted as pendingImport before copying. Verified staging becomes readyForAnalysis. Analyze persists processing before extraction/generation; success becomes awaitingReview. AI unavailable permits awaitingReview/manual filing, while extraction or generation failure becomes failed and can be retried. Reanalysis preserves a human draft until Use Latest AI Suggestions is chosen. Manual approval is allowed from readyForAnalysis, awaitingReview or failed, provided original bytes verify and editable fields validate.

Approval creates a verified transaction, then publishes approved metadata and bytes together into documents/<UUID>/. The staged original is retained; saved records are canonical. Interrupted processing resets to readyForAnalysis on restart. Partial imports become failed with copies retained. Cancelled retains all staged resources and can be restored. No permanent deletion UI or automatic filing exists.

## Extraction artifact schema v2 (OCR milestone)

Document metadata remains schema v1. Added optional `extractionSummary`, `extractionConfiguration` and `aiExtractionSHA256`; existing v1 documents decode with these absent. `extractedTextPath` may now reference an immutable `extraction-<UUID>.json` rather than the old fixed filename. The old `{"pages":[{"number":1,"text":"..."}]}` format is decoded as legacy artifact v1; legacy empty pages are unknown/skipped, not assumed visually blank. No eager migration or source rewrite occurs. Unsupported future artifact versions are rejected/preserved; explicit re-extraction writes a new file.

Artifact v2 fields: schemaVersion, documentID (persistent imports use the stable UUID), sourceSHA256, configuration, engine signature (algorithm, PDFKit/Vision versions, request revision and OS), startedAt/finishedAt, actual monotonic durations, status, warnings and ordered pages. Artifact timestamps are UTC ISO 8601. Configuration includes mode, ordered recognition languages, requested DPI, maximum pixel dimension and native-quality policy version. Diagnostic-only extraction has no durable library identity until saved by the repository.

Each page records original number, selected text, method (nativeText/ocr/none), status (pending/completed/blank/skipped/failed/cancelled), native quality reasons, warnings, native/render-OCR durations, timestamp, recognition languages, actual Vision candidate confidence where available, rendered pixel dimensions and applied derived-image orientation. OCR confidence is recognition confidence for detected text only, not a factual or completeness score. A blank classification never removes a page.

Metadata stores only the artifact path/hash, compact counts/status/configuration and which artifact hash AI suggestions used; large text is not duplicated into metadata. Evidence adds optional native/OCR source methods and is revalidated against completed pages only. OCR source matching means matching a derived OCR transcript, not independent verification against pixels or proof of a proposed fact.

Every checkpoint is a separate complete JSON file. The metadata pointer is published atomically after writing/hashing the artifact; a crash may leave an orphan artifact but cannot invalidate the prior pointer. Staging and saved originals remain unchanged. Saved-document re-extraction preserves approved metadata/status and persists only derivative updates; interrupted derived work is reported on reopening. Cleanup is now preview-only; current and recoverable artifacts remain retained.


## Analysis schema v1 (metadata remains backward-compatible v1)

Optional metadata fields: `analysisPath`, `analysisSHA256`, `analysisCoverage`. Missing keys decode as nil. `AnalysisRun` records schema/id/documentID/mode, source checksum, extraction filename/checksum, selection-policy/provider/budget identity, timestamps/duration/request count, selected/extracted/available pages, chunks, status, warnings, conflicts, filing proposal and comprehensive summary.

Each chunk records index, original page/character slices, prompt tokens, pending/processing/completed/failed state, result/warning/duration. Findings retain field/value/page/excerpt/disposition and exact/normalized/unverified/missing validation. Sections retain title/page/excerpt. Coverage derives total/extracted/available/submitted/analyzed/omitted/failed-extraction/unsuccessful-analysis pages. A split page is analyzed only after every selected slice completes. Completed mode execution is distinct from all-page coverage; Quick's completed state does not mean comprehensive.

Checksummed analysis snapshots are immutable; old snapshots remain retained. Unknown schemas are not rewritten. On reopening, source and referenced extraction checksum must match; stale extraction warnings preserve prior analysis for review. Evidence rejected against a submitted slice cannot be upgraded merely because its text occurs elsewhere in the full document. `CleanupPreview` is an auditable versioned decision record, not a deletion transaction.


## Optional filename acceptance diagnostics

AnalysisRun adds optional `filenameAssessment`, `filenameReview` and `filenameExpansionPages`; old records decode without these keys. FilenameReview stores initial/proposed/accepted filenames and up to three alternatives, initial/final issues, refinement state, optional dateOmissionApplied flag, original analyzed slices, actual prompt count/budget, duration and explicit source evidence. Request counts include refinements; they do not grant new page coverage. Raw proposals stay separate from the selected FilingMetadata filename. Existing metadata schema, approved filenames, review drafts and original filename provenance are unchanged.


## Future replication and cross-client compatibility — no schema change now

Permanent remote-access requirements are [FR-REMOTE-001–012](Requirements.md#permanent-future-remote-access-requirements); the candidate protocol and unresolved fields are in [RemoteAccess.md](RemoteAccess.md). Retain portable authoritative metadata alongside iCloud-primary originals, attachments and rich notes. NAS serving replicas, API projections, local/iOS/browser caches and search indexes must have explicit roles and must not silently become the document authority.

Plan versioned publication manifests with stable library/document/asset UUIDs, document and derivative revision identities, ancestry/base revision, original byte size/SHA-256, metadata/extracted-text checksums and schema/provenance versions. A manifest must identify one coherent revision, with acknowledgements/cursors and idempotency keys for incremental retry. API resources identify authorized objects/revisions; never expose absolute Mac paths, security-scoped bookmarks or arbitrary filesystem-path reads. Root-relative references must remain validated across storage adapters and attachments/rich-note assets.

Future design must define portable catalogs (including stable notebook/stack/tag identity where required), principal/group/grant records and policy epochs, tombstones/restoration ancestry, conflict records, retention and per-target synchronization status. These are planning concerns, not new v1 fields or a selected wire schema. Separate replicated content from device-specific hydration/cache state, serving commit/index status, API credentials and independent backup manifests. Do not export local recovery transactions, manual drafts or personal AI configurations implicitly.

Current `revision.number`/parent identity does not provide complete distributed history or ordering; UTC timestamps alone cannot resolve concurrent edits. The initial decoder may discard unknown v1 fields when editing. Version negotiation, explicit migration/preservation and incompatible-client read-only/refusal behavior must be designed before introducing remote permission/asset/tombstone fields. Replicated extracted text retains source/artifact hashes, page association, extraction method and analysis provenance, without implying that NAS/iOS can execute Apple services or reuse incompatible checkpoints.

Feasibility gates RA-F02/03/04/10 must prove coherent transfer/commit, old-client safety, cross-language round trips, conflict retention, permission changes and restore without unauthorized resurrection. An absent placeholder or disconnected root is not a tombstone. Initial web/iOS remote access is read-only; remote editing/end-user uploads remain deferred. No codec, schema, migration, store or application source is modified by this documentation update.

## Notebook catalog v1 — Increment 2

`notebooks.json` is authoritative notebook configuration relative to the library root. It contains `schemaVersion` (1), catalog `revision` (UUID/parent UUID/number), `notebooks` (current NotebookRecord values) and `history` (each migrated/created version and subsequent renamed version). Each NotebookRecord has schemaVersion 1, stable UUID `id`, Unicode display `name`, `createdAt`, `modifiedAt` and revision UUID/parent/number. UTC ISO timestamps have whole-second precision; revision UUIDs distinguish same-second changes. Legacy record creation timestamps mean **creation of the portable catalog record at migration**, not a fabricated historical notebook creation date.

Names normalize canonical Unicode and trim outer whitespace. Empty/control/newline names or names above 100 characters are rejected for new edits. Duplicate comparison is deterministic case-insensitive canonical Unicode, preserving diacritic distinctions. Display punctuation is allowed and never used as a filesystem path. Legacy duplicate names remain separate records; AI resolution requires one unique matching name and UI labels append a full UUID for ambiguity. Duplicate UUIDs and unsupported schema versions reject the catalog without deleting it.

The library manifest schema remains 1 and is preserved byte-for-byte during migration. Existing inline notebook ID/name pairs become the initial atomic catalog and historical versions. Documents are not rewritten during this migration; missing notebook references are retained, never guessed. Once a catalog exists it supersedes inline legacy names. Restore the manifest, catalog and document metadata together; the stale inline list is a migration source, not a current backup of later renames/creations. Older application binaries do not understand the new catalog and should not be used to edit upgraded libraries. No separate backup/recovery product is implemented here.

DocumentMetadata schema remains 1, with additive optional `notebookAssignmentHistory` entries containing `from`, `to`, date and the corresponding document revision UUID. Existing JSON without that field decodes unchanged. Explicit approved movement changes only `approved.notebookID`, record modification/revision and this history; review drafts, suggestions, other approved fields, source paths and checksums remain untouched. The original approval lineage remains in revision ancestry. This is assignment provenance, not a complete audit of every historical document field.

AnalysisRun schema remains 1 with additive optional `notebookCatalog` (the exact UUID/name choices) and `notebookCatalogRevision`. Missing legacy fields decode but disqualify reuse in the current catalog-aware analyzer. New runs record a coherent vocabulary snapshot; catalog mutations do not themselves launch analysis, alter approved assignments or overwrite drafts.

Future parent-stack UUIDs, order keys, archive state and external Evernote GUID mappings can be introduced through explicit versioned fields/migrations without changing notebook IDs or source paths. Do not preallocate fake stack/permission data now. Permission-bearing schema changes will require fail-closed compatibility and principal/grant authority; an older reader must not silently ignore required authorization semantics. Cross-host revision conflict rules and coherent replica publication remain future feasibility work, not solved by these local revision chains.

## Implemented AI configuration (V0.2 Increment 3)

Portable configuration schema 1 uses profileID, revisionID, optional parentRevisionID, modifiedAt (UTC ISO whole seconds), factoryIdentity, effectiveFingerprint and customInstructions keyed by stable capability IDs: filename.generation, filename.refinement, notebook.classification, tags, summary, metadata, analysis.quick, analysis.deep. Missing keys resolve to the bundled factory resource; an explicit empty string differs from missing. Text is preserved exactly, including whitespace. Unknown schemas/keys, factory mismatches, NUL and excessive lengths are rejected. Limits: 16,384 UTF-8 bytes per override, 32,768 combined, plus actual context checks.

Configuration lives separately from any library in sandbox Application Support/DocVault/Configuration. active.json is atomic authority; revisions/<revision UUID>.json retain private immutable copies for provenance. Recovery preserves unreadable bytes under a generated preserved-invalid name. These are private configuration files, not document data, cloud synchronization or independent backups. No history/import/export/rollback UI is implemented.

AnalysisRun and DocumentMetadata retain schema 1 with optional aiInstructions: profile/revision UUIDs, factory identity, effective SHA-256, composer identity and sorted custom capability IDs. No raw custom text is copied into document metadata; reconstruct it from private revision archives and the matching application factory/composer version. Moving a library alone does not carry personal instructions. Old metadata decodes without this field. Checkpoint reuse requires identical provenance, as well as exact notebook snapshot/revision and existing source/extraction/provider/policy/budget checks. Hash identity covers exact resolved text, override selection, factory/composer/schema and OS prompt flavor; IDs/timestamps are excluded. Notebook context remains separately recorded and compared.

## Instruction transfer schema 1 (Increment 5)

The portable JSON envelope uses format `DocVaultAIInstructions`, schemaVersion `1`, exportedAt (ISO UTC), active (existing AIInstructionConfiguration schema 1) and optional history (configuration array). Export encodes these known fields only; no document/extraction/trial data or filesystem paths are collected. Legacy raw configuration JSON is also accepted. Limits are 16 MB per transfer and 256 historical records, in addition to existing per-capability/total text bounds and context validation.

Import replaces profile/revision authority with local values, remaps included historical IDs/ancestry and recomputes effective fingerprints. Active publication remains atomic through the existing store; restores copy only instruction choices/text into a new revision. Historical dates are imported descriptive data, not authorization. Existing archives remain immutable. The active file and archive record schemas are unchanged. See AIConfiguration.md for UI behavior and validation.

## Notebook catalog schema 2 — V0.3.1

`notebooks.json` remains the sole portable notebook/group authority. NotebookRecord stays schema 1, adding optional parentGroupID and order fields. NotebookGroup schema 1 adds stable UUID, name, optional parentGroupID/order, creation/modification timestamps, revision ancestry and a deletion flag for archived versions. Catalog schema 2 adds groups, immutable groupHistory and alphabetical/manual ordering alongside existing notebooks/history/revision. UUID spaces are disjoint. Current parent references must resolve to existing groups; cycles, orphan parents and nesting beyond 64 groups are rejected. History retains prior references and tombstones rather than requiring historical parents to remain current.

Schema 1 catalog migration validates first, then atomically publishes schema 2 with existing notebooks at the root. Existing notebook identities, record revisions/history, document assignments/files and library manifest are preserved. An interrupted or failed publication leaves the old catalog bytes usable for retry. Older binaries must not edit upgraded catalogs; their schema-1 validator rejects schema 2. Organization changes update only catalog references/order and revisions, never PDF paths or approved metadata. Groups can be deleted only when they have neither notebooks nor child groups; deletion never cascades.

NotebookChoice gains optional path, with classificationName resolving to the path or legacy name. Paths use group names plus the notebook name; colliding display paths receive UUID disambiguation. Classification resolves existing notebook UUIDs only, retaining unambiguous legacy-name fallback. Pinned choices now include paths; the existing catalog revision and context-budget/checkpoint comparisons cover renames, moves and ordering. Original filename-generation instructions and request structure are unchanged.

## Tag authority and recovery — V0.3.2

Versioned `tags.json` schema 1 contains stable UUID records, exact display names, revision ancestry, retained historical definitions and retired/merged records. FilingMetadata retains its portable string tags and adds parallel optional tagIDs; nil slots are unapproved proposals. Migration registers approved/draft legacy spellings byte-for-byte, including case, whitespace and Unicode variants; only identical spellings coalesce. AI-only suggestions do not create catalog entries. New names use normalized case-insensitive uniqueness. Ambiguous legacy names require exact resolution; identifiers preserve their associations.

The library marker upgrades atomically to version 2 before tag-aware metadata writes; older clients must reject it. Original files and identities remain unchanged. `tag-operation.json` records catalog and document before/after revisions before multi-document writes; each replacement is atomic. Completion publishes the catalog and archives the plan under `tag-history/<UUID>.json`. Reopening resumes idempotently; a pending operation blocks other metadata writes and exposes Resume in Manage Tags. Archived plans contain private metadata, remain outside Git and are neither synchronization nor independent backup.

Global rename/merge/delete preflight every known affected record. Bulk edits report selected-record failures and valid successes separately. Recovery rolls forward; original-integrity or unexpected revision conflicts must be resolved before retry. There is no undo UI. Explicit approval may create a valid unused catalog tag if later document filing fails. Counts exclude cancelled records; destructive-operation affected counts also inspect drafts/suggestions.

## Migration provenance and library marker 3 — V0.4.2

DocumentMetadata remains schema 1 with an optional ENEXMigrationProvenance schema-1 value; absent fields retain legacy PDF compatibility. Migrated records permit `sourceFormat = enml` only with supported migration provenance. Provenance carries export SHA-256/relative archive path, source ordinal/full-note fingerprint, declared record kind, original timestamps/tags/attributes, resource filename/MIME/metadata/MD5 and relative file manifests (SHA-256/size), plus potential duplicate UUIDs. Complete unknown nested metadata and ENML remain companion files, with original lexical source preserved in the per-export archive. Existing catalogs remain authoritative; mapping never replaces notebook identities or unrelated metadata.

Migrated libraries upgrade to marker version 3; current readers accept 1/2/3, while prior binaries reject 3. Package and archive manifests are verified on recovery, with archive verification cached per open store. Checkpoint schema 1 and state transitions are documented once in [MigrationStrategy.md](MigrationStrategy.md). No permission/sync/search authority or production rich-note format is defined by these source-preservation packages.

## Wizard plan/report schema 1 — V0.4.3

`wizard-plans/<UUID>.json` stores plan/library UUIDs, dates, step/status/confirmation, source names/SHA-256/previews, explicit notebook/tag mappings, proposed notebook/group UUIDs, decisions and latest attempt results. `migrations/<SHA>/wizard-prepared.json` binds full parsed summaries, export attributes and prepared file manifests to the library/source for checkpoint adoption. Existing document/catalog schemas and engine checkpoint schema stay unchanged. ENEXMigrationDecisions becomes Codable for these new plans; no prior checkpoint decision encoding is replaced.

Portable reconciliation schema 1 carries plan/library identity, generated status/time, source fingerprints, known/unknown counts, note identities/status/diagnostics and attachment verification/hash totals without source bodies or absolute source paths. It is an exported report, not an editable/imported plan. Detailed persistence and recovery semantics: [MigrationStrategy.md](MigrationStrategy.md).

## Capture state schema 1 — V0.5.1

Private `capture/state.json` stores library UUID, monotonic revision, named folder UUIDs/bookmarks/paths/options/access errors and persistent capture history. Each intent carries its capture/document UUID, source folder UUID/basename, size/timestamp/inode/device signature, SHA-256, timestamps, capture/processing/move states and pinned options/messages. Store-side revision ordering rejects stale saves. Security-scoped bookmarks are app/device-local access data, not portable authoritative document or sharing metadata.

Existing DocumentMetadata/manifest schemas remain unchanged; originalFilename/SHA-256/importSource and manual lifecycle are reused. Capture importSource identifies its intent UUID; copied-before-history recovery verifies the correlated record. Incomplete attempts are retained under capture-recovery and Processed filenames use UUIDs. Detailed state transitions and limits: [FolderCapture.md](FolderCapture.md).

### V0.5.2 compatible capture/extraction additions

Capture schema 1 adds optional folder/intent `ocrDPI` (absent means 200). SourceTextPage adds optional visual assessment and suggested preview rotation. DocumentMetadata adds optional schema-1 ProcessingDiagnostic with state, reason and explicit usable/blank/unavailable/analyzed page lists. Existing UUIDs, approved metadata and original documents are unchanged. Portable extraction heuristic version 2 and the OCR engine identity prevent reuse of incompatible extraction/analysis artifacts. See FolderCapture.md for behavior and validation.

### V0.5.2 preparation provenance and scan profiles

Optional `DocumentMetadata.preparation` schema 1 records session UUID/time/kind, stable source UUIDs/optional original-document UUIDs, source filenames/SHA-256/relative archive paths, and ordered output-page references with rotation. Source archives travel with the derivative during approval and are verified on reopening. New output UUIDs have no inherited extraction/AI state. Private scan-profile JSON has schema 1 with profile UUID/name/unit/resolution/pixel type/duplex; no document contents or production catalog authority. Detailed behavior/limits: [NativeCapturePreparation.md](NativeCapturePreparation.md).

### V0.5.3 capture availability

Capture-state schema 1 adds optional history `synchronization` text; older entries remain valid. Unavailable inputs use existing waiting UUID intents with an unknown signature until local bytes exist. Legacy iCloud placeholder names and downloaded logical PDF names share history identity. Per-path download throttling is ephemeral and safely restarts; no second database. Continuity uses temporary validated payloads and existing preparation provenance/Inbox records, not a new schema or iCloud library authority. Behavior and evidence: [FolderCapture.md](FolderCapture.md).

### Version 1 Package 1 — notes and derived search

Schema-1 metadata adds optional `note` (revision UUID, parent UUID, relative `notes/<UUID>.json` path and SHA-256). New native records use sourceFormat `txt`, immutable original UTF-8 bytes and `original.txt` staging; existing PDF/ENML records remain compatible. New JSON note revisions are immutable and verified; metadata publication atomically selects the current version, approval carries history, and edits preserve original SHA/source and manual/approved fields. Migrated ENML and attachment manifests remain untouched.

`cache/search.sqlite` is disposable local FTS5, not portable authority. Record/catalog revision keys drive incremental replacement; rebuilding reads JSON, current note content, verified extraction and available native PDF text. Missing/corrupt caches do not change originals. The library remains local in Package 1; Package 2 must keep this per-device cache out of production iCloud synchronization/backup authority.

### Version 1 Package 2 — portable storage

Schema-4 `library.json` retains UUID and adds storage kind; legacy test descriptors remain readable. Optional metadata `processingDeviceID` identifies recoverable local work without resetting another device's job. Immutable `revisions/<UUID>.json` receipts contain logical path, parent/content SHA-256, device identity and payload. Production device state (lock, capture bookmarks/history, FTS and rejected writes) lives in local Application Support keyed by library/root. Backup schema 1 lists relative paths, byte counts and SHA-256; `backup.sha256` verifies the manifest. Restore preserves identities unless explicitly copying test data into a new production identity. See ProductionStorage.md.

### Version 1 release candidate migration

Production migration retains schema-4 descriptors rather than downgrading them to legacy schema 3. Production wizard/checkpoint JSON may contain `_storageRevision`, a unique publication UUID ignored by existing decoders, ensuring repeated operational states remain distinct in immutable revision chains. Existing note/export/attachment and plan schemas remain unchanged. Authorization is session-local and destination-UUID-bound, never inferred from imported paths or persisted source content.

### Local staging and approved publication

Metadata schema 2 adds optional publication UUID/manifest SHA-256; schema-1 records remain readable/writable. Library schema 5 gates the approval-publication workflow; schema 4 is read without automatic upgrade. Immutable publication manifests list required payload paths, sizes and SHA-256 including an approval snapshot. Current metadata remains separately revisioned for approved edits. Local work is associated with destination UUID/root; backups include that device's staging and preserve legacy cloud staging separately. See ProductionStorage.md for visibility, compatibility and recovery semantics.

### Trash lifecycle

Library schema 6 requires `trash-state.json` for shared lifecycle authority. Catalog schema 1 has library/catalog revisions and per-document active/trashed/purged state, entry revision, original status, metadata revision/number, source SHA, published scope, migration export/ordinal/fingerprint and purge completion. No note contents or filenames are embedded. Lifecycle modifiedAt is encoded as numeric seconds from 2001-01-01 UTC (schema-1 Foundation reference epoch); ordering relies on revisions, not wall-clock time. Unpublished work uses device-local `local-trash-state.json` with immutable lifecycle history. Backups snapshot that local state/history alongside staging. Existing metadata schema 1/2 remains unchanged on disk; `trashed` is a runtime status overlay. Tombstones and immutable catalog receipts persist after purge to block stale records and exact-source migration retries.
