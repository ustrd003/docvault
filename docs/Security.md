# Security and privacy

App processing uses on-device AI only. Codex development is a separate environment: never provide personal/medical/financial documents, secrets or credentials to external development services. Synthetic fixtures only in Git. No analytics, cloud AI fallback or document-content logs.

Evaluate sandboxing and security-scoped bookmarks for persistent user-selected access. The PDF diagnostic has user-selected read-only document access, balanced security-scoped resource access and no network entitlement. Persistent bookmarks remain future work. Diagnostic CLI is a development tool, not the app security boundary. Keychain is a candidate for sensitive settings. Touch ID may gate UI access but does not encrypt portable files.

Future storage: reject traversal and unsafe extraction, verify checksums, preserve original bytes, recoverable trash and explicit production-deletion approval. iCloud filesystem permissions control participants; application notebook permissions cannot hide shared files. Sharing/production layout remains provisional.

Backups: independent destination (evaluate Synology), hydrate all cloud-only files, verify manifests/checksums and perform an offline restore. Sync is not backup. No production storage or scanner changes authorized now.

## Local test storage

The approved milestone writes only to a marked sandbox Application Support test library. Originals are accessed read-only through selection and copied with before/after SHA-256 checks. UUID directories, component-wise path checks and symlink rejection prevent metadata traversal. An advisory writer lock rejects concurrent app instances; actor serialization handles in-process operations. This is not production distributed conflict handling or protection against an actively malicious process running as the same user.

User-selected source access remains read-only; app-owned staging/approved files use sandbox container access. Root/subdirectories are private (0700); JSON metadata writes use 0600. Do not mistake sandboxing, these permissions or future Touch ID for underlying file encryption. No sensitive content is logged by the app. Keep the supplied PDF and raw diagnostic outputs out of Git and external development services. Cancel retains data; permanent deletion/cleanup and verified backups are still future work.


## Permanent future remote-access security boundary

[RemoteAccess.md](RemoteAccess.md) defines accepted future requirements and unperformed security/feasibility gates. Authorized document replication/access to the user's NAS is distinct from sending documents to cloud AI or external development services; the existing on-device analysis/privacy safeguards remain unchanged. No network entitlement, internet exposure or infrastructure configuration is authorized now.

Evaluate preferred private Tailscale connectivity and authenticated HTTPS reverse-proxy/secure-tunnel alternatives, with encrypted transport and managed credentials. Require individual application authentication and object/library authorization for search, metadata, summaries, previews/thumbnails, originals/attachments, downloads and range requests. Do not expose raw database ports. A private-network connection, guessed UUID or captured resource URL must not bypass authorization.

Enforce private/shared scope in both API and index, before pagination, counts/facets and snippet construction; recheck current permissions on retrieval despite stale index entries. Isolate caches, thumbnails, logs, browser/service-worker state, sessions and downloaded iOS content by user/library as appropriate. Prevent unauthorized document existence/filename/snippet leakage and stale URLs serving revoked resources. Define auditable publisher scope, least-privilege ingestion credentials, credential rotation, sessions/revocation, quotas and safe resource resolution. Store secrets outside Git; never log content or credentials. Evaluate encryption at rest for NAS content/indexes and backups, key storage/rotation and separate backup failure domains. The publisher must not export Apple-ID passwords, iCloud session credentials or device-local bookmarks as API metadata.

Explicitly map Apple-ID/iCloud sharing identities to NAS/API principals and grants. An API cannot hide bytes already accessible through broader iCloud/filesystem permissions. Define where grant authority lives and how revocations reach the NAS when the Mac is offline; unknown/expired authorization must fail closed according to a reviewed freshness policy. Do not promise instant revocation when policy changes have not reached an offline replica or client. User-downloaded/shared/printed copies cannot be assumed remotely erasable.

Treat originals, extracted text, summaries and rich-note HTML as sensitive/untrusted content. Validate paths and manifests, reject traversal/symlinks, verify staged transfers before serving, sanitize rich-note rendering and constrain active content in web previews. Face ID gates native iOS access; evaluate file protection, Keychain credentials and cache/account/logout behavior separately rather than equating biometrics with encryption.

Keep serving replicas separate from independent versioned backups. Restoration must verify integrity, preserve relevant policy/revision history and avoid reopening access revoked after the backup. RA-F04/05/07/08/09 require two-user isolation, stale-index/cache/revocation tests, Mac-offline availability, transport/exposure review, safe preview rendering and isolated restore. None has been executed or passed by this planning change.

## Increment 2 notebook boundaries

Notebook names are display/configuration data, not filesystem paths or AI instructions. Stable UUIDs retain identities, and the catalog uses the existing private local library root/single-writer boundary. Renaming changes catalog metadata only; an explicit approved-document move verifies integrity/revision and never writes original bytes. Unknown/ambiguous identities remain unresolved; failed writes retain published state. Notebook history and actual personal taxonomy remain outside Git. Tests/captures use fictional data and isolated roots; existing-library inspection outputs aggregates only.

This increment adds no identity provider, notebook ACL or shared-access grant. Moving a document does not implement an access-control change. Future permission-bearing metadata requires authenticated principal/grant authority, fail-closed schema compatibility and index/API enforcement described in RemoteAccess.md. Local revision ancestry and atomic files are not distributed authorization, synchronization or backup. No iCloud/NAS/network configuration or internet exposure is performed.

## User-local AI Configuration

Custom instructions are advisory data scoped to capability fields. Protected system policy and application guards retain on-device-only inference, bounded schema/output/context, untrusted source and notebook handling, evidence/page validation, stable existing-notebook resolution, safe collision handling, original integrity and manual approval. No tools, networking, new providers or executable prompt actions are added. Instructions cannot authorize filing or change approved records. Prompt isolation is a model instruction, not a guarantee of factual accuracy; code continues rejecting unsupported evidence and requiring human review.

Personal terminology/configuration/revision archives remain in user-local Application Support outside document libraries and Git. Synthetic development content only is committed. Atomic active publication preserves prior valid settings on failure; invalid/unsupported files are rejected without automatic rewriting, and explicit recovery preserves old bytes. Symlink targets are rejected. Compare-before-write prevents overlapping Settings operations from silently replacing a newer revision within the app; cross-process/distributed coordination remains future work. No cloud synchronization, remote configuration access or shared-library settings propagation is implemented.

## Instruction portability (Increment 5)

JSON import uses bounded input and validates configuration schema, capability keys, exact-text limits, factory compatibility and context capacity before activation. Imported paths/identifiers/hashes are not storage authority: local UUID paths and effective fingerprints are regenerated. Preview/confirmation precedes activation, prior archives remain, and stale or failed writes do not replace the previous active file. Export gathers configuration records only, never library documents, extracted text or prompt-trial results; personal exports should remain outside Git.

The sandbox user-selected-file entitlement changes from read-only to read-write to support the native configuration save dialog. This permits writing explicitly selected export destinations; it adds no unrestricted filesystem/network access. Existing PDF analysis paths remain read-only, with original integrity and manual approval safeguards unchanged. No synchronization, public exposure or new provider is implemented.

## V0.5.1 monitored-folder access

Persistent app-scoped bookmarks extend only explicit native folder selections across app launches; the sandbox remains enabled. Bookmarks, paths and capture history stay device-local/private outside Git. Access is scoped to checks, stale grants are refreshed, unsafe/nested/library/Git roots are rejected, and source moves require opt-in plus verified durable Inbox copies. Original files remain untouched by default and no background daemon/network service is introduced. Current boundaries, source-writer races and hardware/recovery limitations: [FolderCapture.md](FolderCapture.md).
