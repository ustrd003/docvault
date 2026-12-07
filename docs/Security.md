# Security and privacy

App processing uses on-device AI only. Codex development is a separate environment: never provide personal/medical/financial documents, secrets or credentials to external development services. Synthetic fixtures only in Git. No analytics, cloud AI fallback or document-content logs.

Evaluate sandboxing and security-scoped bookmarks for persistent user-selected access. The PDF diagnostic has user-selected read-only document access, balanced security-scoped resource access and no network entitlement. Persistent bookmarks remain future work. Diagnostic CLI is a development tool, not the app security boundary. Keychain is a candidate for sensitive settings. Touch ID may gate UI access but does not encrypt portable files.

Future storage: reject traversal and unsafe extraction, verify checksums, preserve original bytes, recoverable trash and explicit production-deletion approval. iCloud filesystem permissions control participants; application notebook permissions cannot hide shared files. Sharing/production layout remains provisional.

Backups: independent destination (evaluate Synology), hydrate all cloud-only files, verify manifests/checksums and perform an offline restore. Sync is not backup. No production storage or scanner changes authorized now.

## Local test storage

The approved milestone writes only to a marked sandbox Application Support test library. Originals are accessed read-only through selection and copied with before/after SHA-256 checks. UUID directories, component-wise path checks and symlink rejection prevent metadata traversal. An advisory writer lock rejects concurrent app instances; actor serialization handles in-process operations. This is not production distributed conflict handling or protection against an actively malicious process running as the same user.

User-selected source access remains read-only; app-owned staging/approved files use sandbox container access. Root/subdirectories are private (0700); JSON metadata writes use 0600. Do not mistake sandboxing, these permissions or future Touch ID for underlying file encryption. No sensitive content is logged by the app. Keep the supplied PDF and raw diagnostic outputs out of Git and external development services. Cancel retains data; permanent deletion/cleanup and verified backups are still future work.
