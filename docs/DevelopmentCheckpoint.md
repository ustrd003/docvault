# Resume checkpoint — local processing / iCloud publication

Baseline a2fd86b. Implementation complete for manual acceptance; see the local commit containing this checkpoint. No push or Version 2. No production library accessed/modified/repaired; no AI/OCR inference run.

- Production staging/transactions now use durable device state/work/<destination library UUID>; local processing implementation is reused.
- Approval publishes verified payloads plus completeness manifest and final metadata/receipt, retaining local originals/drafts/transactions. Receiving devices hide incomplete packages and recheck later arrivals. Pre/post-commit restart recovery is idempotent.
- Approved edits/catalogs retain conflict checks; FTS stays local. Backup snapshots include this device's staging. Legacy cloud Inbox/transactions remain untouched; explicit copy recovery preserves originals/drafts without resolving cloud flags.
- Schema-1 metadata/schema-4 libraries remain readable. First new approval upgrades library schema to 5; new published metadata uses schema 2. Update all participating Macs before approval. Do not move a selected library with pending work; its old device-state namespace remains retained.

Validation: 3 focused deterministic tests passed (.local/local-publication-tests.log): local write isolation, original/draft retention, backup/restore staging, incomplete/out-of-order publication, restart/idempotence, duplicates and stale approved-edit refusal. Release build passed (.local/local-publication-release.log); installed via Scripts/release-install.sh --install-only and signature/executable verified (.local/local-publication-install.log). No screenshots/regressions/actual model or OCR tests. Actual iCloud/shared Apple IDs and native interactions remain unverified manual acceptance.

Next: Bill retests fresh import → Deep → review → Approve → reopen/other updated Mac. Old pending UUIDs can be copied explicitly through Library Settings → Copy Legacy Inbox to Local Staging. Do not run production recovery/migration automatically. Instructions/limits: ProductionStorage.md. Preserve prior incomplete UI/accessibility findings. If acceptance fails, investigate only that issue and reuse valid evidence.
