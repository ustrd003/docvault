# Isolated local test library

Default runtime location on Bill's sandboxed Mac:

`/Users/bill/Library/Containers/local.docvault.app/Data/Library/Application Support/DocVault/LocalTestLibrary/`

Derived from FileManager.applicationSupportDirectory plus DocVault/LocalTestLibrary. The UI displays the actual path and Show in Finder reveals it. It is outside the Git repository and iCloud. No production library is selected or modified. Native tests instead use sandbox Application Support/DocVault/UITestLibraries/<UUID>/; service tests use unique temporary directories. No arbitrary production-root setting exists in the UI.

```text
LocalTestLibrary/
├── library.json                    # schema/version, UUID, local-test marker, demo notebook IDs/names
├── .writer.lock                    # advisory process lock; not document data
├── staging/
│   └── <document-UUID>/
│       ├── metadata.json
│       ├── original.pdf            # unchanged source bytes
│       ├── extracted-text.json     # optional numbered pages + checksum in metadata
│       └── incoming.pdf            # only for an incomplete copy, retained for recovery
├── transactions/
│   └── <attempt-UUID>/             # incomplete saves retained; completed saves moved
│       ├── <descriptive-name>.pdf
│       ├── metadata.json
│       └── extracted-text.json
└── documents/
    └── <document-UUID>/
        ├── <descriptive-name>.pdf
        ├── metadata.json           # approved record
        └── extracted-text.json     # optional
```

Production layout is not finalized. Descriptive names are AI/user choices, sanitized only for compatibility and correct extension. Identical basenames can safely exist in different UUID folders. An existing document destination causes an error; it is never replaced. FilenamePolicy also provides a case/Unicode-aware suffix helper for future flat exports; current UUID storage does not require flattening or renaming distinct documents.

## Import and duplicates

Persist pendingImport metadata before source copying. Copy to incoming.pdf, compare source-before/source-after/copied SHA-256, verify byte size, rename the complete staged resource to original.pdf, then persist readyForAnalysis. The source is never written. A partial copy remains visible as a failed recoverable record after restart; reimporting the source may be necessary if the staged original is incomplete.

Exact hashes are compared against known staged, cancelled and saved records. Duplicate choice is explicit and identifies the existing document. Cancel creates no new entry and leaves the source untouched; Keep Separate Copy creates another UUID. Different bytes with the same filename remain separate. Corrupt/unsupported records are reported, not silently counted as trusted duplicates. Semantic rescans/revisions remain deferred.

## Processing and review

InboxProcessor persists processing before extraction/inference. Numbered text and its checksum, structured AI suggestions/provider/evidence and review warnings are saved. Runtime AI unavailability permits manual review; genuine extraction/generation failure becomes failed/retryable. Reanalysis is allowed before filing and retains an existing human draft until explicitly replaced. Cancellation changes state only, retaining bytes and metadata; Restore returns to Inbox. Approved documents are reopened read-only; saved-document editing/version history is future work.

## Approval and recovery

Approve requires a current revision, verified staged original and valid reviewed fields. It copies original bytes into an isolated save transaction, copies available derived text, verifies source-byte hash/size, writes complete approved metadata and publishes the directory by a same-volume rename. No directory appears under documents/ until that step. A final staging marker records approval; retained staging is a recoverable original, not a second saved entry.

On launch, only transactions with complete approved metadata, matching staged revision ancestry and verified original bytes may be completed. Partial/conflicting transactions remain on disk with warnings. Saved records must decode, have safe paths/names and verify integrity before appearing filed. Interrupted processing resets to readyForAnalysis. Missing/corrupt staged copies become failed, not approved. Unknown schema versions are preserved and reported. Original PDFs and JSON remain accessible using Finder without DocVault or a database.

This is a single-writer local prototype. Atomic file writes/directory publication and injected process-interruption recovery have tests; sudden power loss, disk exhaustion at every I/O boundary, hostile same-user filesystem races, coordinated production iCloud access and independent backup/restore are not established by those tests. Retained stage copies/cancelled imports and failed transactions currently require inspection; there is no automatic cleanup or permanent-delete UI.

## OCR artifact/checkpoint extension

New extractions use immutable `extraction-<UUID>.json` files instead of replacing the old `extracted-text.json`. Metadata path/hash points to the last completely written checkpoint, so interrupted artifact/pointer publication leaves the previous checkpoint valid. Each artifact contains original source UUID/checksum, extraction configuration and all page statuses; completed pages are retained alongside pending/failed entries. Orphan/previous artifacts are retained for now; there is no silent cleanup.

Legacy fixed-name artifacts still read without migration. Cache reuse requires a completed result matching source/configuration and engine signature. Extraction on an already approved PDF writes only derived artifacts/metadata pointers and leaves approved filing fields and original bytes unchanged. On restart, interrupted work is marked for rerun; completed checkpoint pages remain inspectable but the next extraction traverses the document again.
