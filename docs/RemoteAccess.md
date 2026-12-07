# Future remote document access

Permanent product requirement, accepted for planning only. **Nothing here authorizes implementation during V0.2**, network dependencies, NAS/Docker deployment, iCloud configuration or internet exposure. Increment 1 remains awaiting visual review; later V0.2 increments still require their existing approvals. This record defines constraints and feasibility work, not a validated deployment design.

## Clients and authority

Eventually support native macOS, native iPhone/iPad and browser clients, secure access outside the home network, and multiple individually authorized users with separate Apple IDs. Keep iCloud Drive as the planned primary location for originals, attachments, rich notes and portable authoritative metadata. Exact production layout, sharing and coordination mechanisms remain provisional.

The Mac remains local-first and usable without a NAS, publisher, API, internet connection or search server. Downloaded documents remain usable offline. Cloud-only placeholders are explicitly unavailable until hydrated; an incomplete local copy is never presented as complete. Local search databases and NAS indexes remain disposable/rebuildable derivatives of authorized files, metadata and extracted text.

Conceptual future flow:

```mermaid
flowchart LR
    IC["iCloud Drive: planned primary files and portable metadata"] <--> MAC["Native Mac: local/offline operation"]
    MAC --> PUB["Future macOS publisher: authorized snapshots only"]
    PUB --> REP["Synology: verified serving replica"]
    REP --> IDX["Independent rebuildable NAS search index"]
    REP --> API["Authenticated API with authorization"]
    IDX --> API
    API --> WEB["Read-only responsive web client"]
    API --> IOS["Native iPhone/iPad client and offline cache"]
    IC -. "Direct access: entitlement/account feasibility pending" .-> IOS
    REP --> BK["Independent versioned backup and verified restore"]
```

Arrows describe roles, not implemented protocols or an automatic bidirectional sync commitment. The NAS is a serving replica, not a replacement authority or the Mac's availability dependency. Once synchronized, authorized NAS content must remain serviceable when the Mac is offline. Downloads must be served from the verified replica rather than proxied through the Mac on every request. Backups are independent retained versions, not a mirror of the current replica. Evaluate a separate backup destination/failure domain; a second folder on the same serving volume is not sufficient evidence of independent recovery.

## Synology DS923+ deployment evaluation

Evaluate Docker containers on the user's DS923+ for the document replica, portable metadata/extracted-text ingestion, an independent full-text index, authenticated REST API, responsive web client and independent versioned backup/recovery. Container boundaries, DSM/container tooling compatibility, CPU architecture, RAM/storage budgets, persistent volumes, service accounts, secrets, upgrades and health/recovery operations require a future device-specific feasibility check. No compatibility or capacity test has been performed by this documentation change.

Evaluate SQLite FTS5 first for the NAS's own derived index; measure serialized writes, concurrent reads/indexing, locks, crash recovery and rebuild time. Evaluate PostgreSQL if measured concurrency, operational needs or other requirements justify it. Do not synchronize the Mac's live SQLite database or its WAL files. Do not expose raw database ports publicly, or allow clients to bypass API authorization by querying the index/database directly. No database/server dependency is selected or added now.

## Publication and iCloud synchronization

Do not assume a native Synology iCloud Drive synchronization client or direct access by a conventional web application to private iCloud Drive files. Evaluate a macOS synchronization service using the Mac's explicitly authorized access to hydrate and publish eligible documents, portable metadata and extracted text. Test platform/account/entitlement and background-execution feasibility before selecting this approach. Do not silently substitute a different primary store or assume CloudKit and iCloud Drive are interchangeable.

The first design candidate is publication from iCloud-backed authoritative state through the Mac to a read-only NAS serving replica. End-user remote editing/uploads remain deferred. A future publisher's narrowly authorized ingestion channel is distinct from an end-user upload/edit feature; its protocol and credentials require separate design approval.

| Concern | Required future behavior |
|---|---|
| Eligibility | Explicit library/document publication scope; publish only content the publisher is authorized to read and the intended audience is authorized to receive. Exclude staging, unapproved drafts, secrets and personal AI configurations by default; final eligibility policy remains to be approved. |
| Placeholders/offline | Detect iCloud-only files, request permitted hydration and verify availability; queue offline work without evicting downloaded Mac content or damaging the last verified NAS revision. |
| Incremental discovery | Durable change cursor plus periodic reconciliation; tolerate coalesced, duplicate or missing events and changes across sleep/account/network transitions. |
| Identity and revisions | Stable library/document/asset UUIDs, revision UUID/ancestry, source and derivative hashes, schema versions and a consistent publication manifest. Names and modification timestamps alone are not identity or conflict ordering. |
| Consistent reads | Detect source changes during hydration/read; publish a coherent metadata/file/text revision rather than mixing artifacts from different revisions. Recheck access before publication. |
| Interrupted transfer | Transfer into non-serving temporary state, verify declared size/checksums and references, then publish an atomic NAS-local committed manifest/pointer. Partial transfers never become downloadable or searchable. |
| Retry/restart | Durable per-item acknowledgements/checkpoints and idempotency keys based on library/document/revision/artifact identity; duplicate or out-of-order requests cannot overwrite a newer/different revision. |
| Status | Distinguish pending hydration, queued, transferring, verified, indexed, failed/conflicted and last successful sync. Show freshness honestly; committed files may precede index updates. |
| Conflicts | Compare revision ancestry and acknowledged base, not just wall-clock time. Retain conflicting versions for explicit resolution; no silent last-writer-wins or automatic overwrite of human drafts/approved documents. Define eventual multi-writer behavior before allowing remote writes. |
| Delete/restore | Versioned tombstones and retention/acknowledgement rules, not missing-file inference. Distinguish cloud eviction, disconnected roots and failed downloads from deletion. Retire API/index visibility safely; restore creates an explicit revision and must not resurrect revoked grants. No current deletion/reset behavior changes. |
| Permission changes | Versioned access policy/epoch; revoke API and index visibility, invalidate cached results/links/previews and reconcile memberships before granting new visibility. A retry or stale restore cannot regrant access. |
| Index failure | Keep the verified replica recoverable and rebuild the derived index. Never treat a corrupt/missing index as proof that authoritative documents are deleted. |
| Backup | Retain independent versioned backups with manifests, integrity checks, protected recovery access and demonstrated restore. Sync propagation, tombstones and replica corruption must not erase all recovery versions. |

Distributed publication is not a filesystem copy of a live transaction directory. Local advisory locks and same-volume renames remain local mechanisms. Exact replication topology, source of access policy, scheduling, deletion retention, conflict representation and portable grant schema are unresolved.

## Remote connectivity and authorization

Tailscale is the preferred private remote-access candidate to evaluate. Also evaluate authenticated HTTPS through a reverse proxy or secure tunnel. Compare client/device enrollment, identity mapping, revocation, transport security, certificate renewal, browser access, NAS compatibility, availability and operational complexity. These are evaluation criteria, not claims that a product has been configured or verified. Private network reachability never replaces application authentication and authorization. Any public HTTPS exposure requires separate approval and security review; database ports remain unexposed.

Every search, metadata request, summary, preview, thumbnail, original/attachment download and range request must authenticate an individual user and authorize the specific library/document/artifact. Treat filenames, tags, counts, facets, snippets and existence as sensitive. Enforce private/shared scope in the API and index, including candidate selection, result ranking/pagination, counts and snippet construction. Recheck current policy at resource retrieval even if a stale index still contains the document. Do not rely on a client-side filter or possession of a UUID/URL.

Apple IDs and NAS/API identities need an explicit, validated mapping; separate Apple IDs must be supported without assuming that an Apple ID or an iCloud sharing invitation automatically creates a NAS login or equivalent grant. Group membership and ownership changes require defined reconciliation. API restrictions cannot conceal bytes already broadly accessible through an iCloud share or raw NAS filesystem permission.

The Mac-offline requirement creates a policy-freshness decision: changes not delivered to the NAS cannot be enforced there immediately. Choose and test a policy authority, revocation path independent of the Mac where required, grant freshness/expiry and fail-closed behavior for unknown or expired permissions. Document availability versus revocation trade-offs explicitly. Offline clients likewise cannot guarantee immediate revocation or remote erasure of previously downloaded, shared or printed bytes.

## Native iPhone and iPad

Plan remote search, notebook/tag browsing, PDF/image viewing, document downloads and user-initiated sharing, authorized direct iCloud access where feasible, offline caching and Face ID protection. Scanning and Share Sheet import are future additions, not part of the initial read-only remote access scope.

Evaluate reuse of Foundation-based Swift Core values/codecs/validation and extracted-text models. PDFKit, Vision, model availability, bookmarks, storage access and UI remain platform adapters whose iOS availability must be checked; the current Services module is not presumed universally portable. Face ID is an access gate, not a claim of file encryption: evaluate platform file protection, Keychain credentials, device lock behavior, cache lifetime/quotas, account separation and logout/revocation handling. Make direct-iCloud versus NAS document/revision identity consistent, without silently displaying mismatched versions.

## Initial web client

Plan a responsive, read-only application with full-text search; notebook, stack and tag browsing; metadata and summaries; PDF/image viewing; downloads/printing; individual authentication; and private/shared libraries. The browser uses authorized API resources, not direct private iCloud access or database connections. Data-transfer formats must be portable and language-independent; no particular frontend/backend framework is selected.

Remote document editing and end-user uploads are deferred until synchronization, conflict resolution, authorization and restore semantics are validated. Render rich-note HTML and document metadata as untrusted content; sanitize rich content, constrain previews and prevent script execution or active-content leakage. Cache isolation and logout clearing apply to browser caches, service workers, thumbnails and shared-device use as well as API responses.

## Existing architecture compatibility review

| Existing decision/model | Compatibility and future guard |
|---|---|
| ADR 001 native SwiftUI/AppKit | Retain for native clients. It does not mandate SwiftUI or Apple-only frameworks for the browser/server, nor require turning the Mac into a web shell. |
| ADR 002 one Xcode app/local package | Current repository shape, not a permanent prohibition on future iOS targets or a separately deployed NAS/web system. Do not split modules or add server interfaces speculatively now. |
| ADR 004 on-device AI | Preserved. Authorized encrypted document access to an owned NAS is a separate capability from external/cloud AI inference. No NAS/server AI or cloud fallback is authorized. |
| ADR 005 files/JSON authoritative; derived FTS5 | Compatible. Clarify that “never sync a live database” does not prohibit authorized portable metadata/text replication and rebuilding independent indexes. |
| ADRs 006/016 UUID tree, portable metadata | Preserve identity across renames and roots. Relative references must resolve through a validated library/asset boundary, not absolute Mac paths, bookmarks or raw filesystem URLs in API contracts. |
| ADRs 010/011 sharing and rich-note format provisional | Retain iCloud primary intent; evaluate two-Apple-ID grants, private/shared roots and sanitized portable rich notes. Do not equate filesystem sharing with finer API permissions or assume browser-ready HTML without validation. |
| ADRs 017/018 actor, process lock and local atomic publication | Valid for the local test store; not a distributed lock, cross-host transaction or general network repository. NAS publication needs its own verified staged commit protocol. Do not retrofit the current test store now. |
| ADRs 023/029 extraction/analysis snapshots | Portable checksummed text/provenance supports replication. Share only eligible artifacts and versions; replicating text does not mean remotely executing Apple frameworks, reusing incompatible AI checkpoints or exporting personal prompts. |
| Current metadata v1 decoder | Unknown fields are not guaranteed to survive an edit. Future permissions/assets/tombstones cannot be added on an assumption of lossless old-client write-through. Require explicit schema/version negotiation, migrations and preservation/read-only behavior for incompatible clients. |
| Current revision and catalog models | Parent revision/number is not a complete conflict history; tags currently are strings. Stable library/asset/tag/stack/principal identifiers and cross-client catalogs need future schema design, not filename-based identity or an immediate migration. |

No existing decision requires abandoning local-first operation or portable authority. The risks are treating prototype limits as permanent platform contracts, conflating sync with backup, or assuming filesystem access enforces API/search isolation. ADRs 044–049 clarify the permanent direction without changing application source.

## Unresolved decisions and feasibility gates

All tests below are **planned and unperformed**. Use fictional fixtures and separate test libraries/accounts/deployment resources only after explicit authorization; do not use the current local test library as a deployment experiment.

| Gate | Decision/evidence required before implementation or rollout |
|---|---|
| RA-F01 iCloud access | Test two separate Apple IDs/private and shared roots, placeholders/hydration/eviction, account changes, offline copies, file coordination and direct iOS entitlements/access. Establish what background publisher execution is possible. |
| RA-F02 publication protocol | Interrupt at every transfer/commit/acknowledgement stage; duplicate/reorder retries, rename/move and concurrent revisions, missing events and reconciliation. Prove checksum integrity, idempotency and no mixed revision publication. |
| RA-F03 delete/restore/conflict | Specify retention, tombstones, conflict lineage, recovery after stale sync, restored old backup and disconnected iCloud roots. Prove absence is not deletion and revoked content is not resurrected. |
| RA-F04 identity and isolation | Select identity/grant authority and Apple-ID mapping. Use at least two users with disjoint/private/shared data; attempt ID guessing, unauthorized snippets/facets/counts/thumbnails/range downloads, stale-index access and cache reuse after logout. |
| RA-F05 connectivity | Compare preferred Tailscale with authenticated HTTPS proxy/tunnel, on mobile and browser outside the home network. Test enrollment/revocation, transport/certificate behavior and outages; verify no database port exposure. |
| RA-F06 NAS capacity/index | Validate DS923+ Docker feasibility/resources, persistent volumes, least-privilege processes, concurrent indexing/search/rebuild and crash recovery. Benchmark SQLite FTS5; consider PostgreSQL only with demonstrated need. |
| RA-F07 availability/revocation | Disconnect the Mac and serve committed authorized NAS content. Separately revoke grants while the Mac is offline; verify the chosen freshness/expiry/fail-closed policy and record any unavoidable delay. |
| RA-F08 recovery | Restore independent versioned backups into an isolated environment, verify document/metadata/text checksums, retain conflicts and access-policy history safely, and rebuild indexes without reopening revoked access. |
| RA-F09 clients and privacy | Exercise iOS cache/account separation, Face ID/file protection, downloading/sharing, offline use and direct-iCloud/NAS version consistency. Test read-only responsive web previews, printing, untrusted HTML/PDF and browser cache/logout isolation. |
| RA-F10 portability | Round-trip documents, assets, relative references, catalogs, access-policy records and schemas across Swift/REST/web representations; reject unsupported write versions and preserve unknown data. Reuse only platform-independent Core components. |

Sequence future work as separately approved discovery/security model → isolated iCloud/publisher and NAS feasibility → verified replica/API/index/backup experiments → read-only web/iOS clients → only then consider remote edits/uploads and additional ingestion. This is a dependency order, not a release date, funded implementation commitment or permission to begin deployment.
