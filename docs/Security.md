# Security and privacy

App processing uses on-device AI only. Codex development is a separate environment: never provide personal/medical/financial documents, secrets or credentials to external development services. Synthetic fixtures only in Git. No analytics, cloud AI fallback or document-content logs.

Evaluate sandboxing and security-scoped bookmarks for persistent user-selected access. Current app has no document access; sandbox is enabled with no network entitlement. Diagnostic CLI is a development tool, not the app security boundary. Keychain is a candidate for sensitive settings. Touch ID may gate UI access but does not encrypt portable files.

Future storage: reject traversal and unsafe extraction, verify checksums, preserve original bytes, recoverable trash and explicit production-deletion approval. iCloud filesystem permissions control participants; application notebook permissions cannot hide shared files. Sharing/production layout remains provisional.

Backups: independent destination (evaluate Synology), hydrate all cloud-only files, verify manifests/checksums and perform an offline restore. Sync is not backup. No production storage or scanner changes authorized now.
