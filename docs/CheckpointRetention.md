# Checkpoint retention: preview only

Current policy `preview-only-v1` never deletes files. Cleanup Preview creates `maintenance/cleanup-preview-<UUID>.json` with time/policy, candidate relative path/checksum/bytes/reason and retained-directory warnings. This audit is a proposal, not authorization to execute it.

| Artifact | Current treatment |
|---|---|
| Original PDF, approved/staging metadata and review draft | Always preserve; verify originals before considering any derivative candidate |
| Current extraction, every extraction referenced by any analysis snapshot | Always preserve |
| Analysis snapshots | Preserve all; atomic pointer publication allows previous checkpoints to survive interruption |
| Processing, pending, cancelled/restorable directories and saved-document active extraction | Preserve the entire directory |
| Transactions, unknown/orphan directories, corrupt/future-schema/unsafe artifacts | Retain for explicit review; never infer ownership from a filename alone |
| Extra known extraction snapshots | Keep two most recent unreferenced snapshots; older owned/schema-v2/source-UUID-and-hash-matched snapshots can appear as candidates |
| Temporary native page images | In-memory worker lifetime only; autorelease pool bounds per-page memory; no original rewrite |

Interrupted publication may leave an unreferenced immutable snapshot. Previous metadata still points to the last published version. Extraction is rerun after interruption; compatible completed AI chunks are reused. Approval retains current extraction and the current AI run's older basis when they differ. Staged originals remain recoverable after approval.

A future automatic policy, requiring separate review, could consider superseded rebuildable derivatives only after seven days of inactivity, retain current plus a previous known-good version and all active/recovery/analysis references, then quarantine candidates for thirty days before permanent removal. Revalidate ownership, paths, checksums, current references and writer state immediately before action. Never automatically delete originals, drafts, approved metadata, cancelled/restorable imports or unknown data. Keep an audit and support recovery from quarantine. This policy is proposed, not enabled; no existing test-library data was deleted in this milestone.

Tests exercise active and cancelled protection, current/reference protection, extra-checkpoint counting, repeated audits, original preservation and disk restart. Unknown/corrupt/symlink handling uses the existing guarded path and schema readers; new cleanup actions would require fresh failure-injection and stale-preview tests.
