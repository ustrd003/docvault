# V2 local Release candidate

Staged for review only. Installed V1 and production libraries have not been replaced, opened or migrated. No push/public release. Source baseline: 9173ec9 plus this icon/staging commit.

## Review and launch

- Artifact: `.local/V2ReleaseCandidate/DocVault-2.0.0-local-rc.1.zip` (2.0.0, build 2).
- Preserved installed V1: `.local/V2ReleaseCandidate/DocVault-V1-preserved.zip`; V1 source tag `v1-uat-complete` resolves to 5141d4c.
- Checksums/provenance: `.local/V2ReleaseCandidate/manifest.json`.
- Icon master: `DocVault-V2-Icon.png`; built icon preview: `.local/V2ReleaseCandidate/built-icon.iconset/icon_128x128@2x.png`.

Quit any current DocVault normally, then run:

```sh
/Users/bill/Developer/DocVault/Scripts/launch-v2-release-uat.sh
```

The launcher selects the retained UUID synthetic library and test preference suite. Release now isolates AppKit split-pane autosave keys too. Use this launcher for review; do not open the staged bundle directly or select production. A normal Release launch without the test profile uses production defaults/bookmarks. Signing/account settings and the bundle identifier are unchanged.

## Evidence and limits

All ten macOS asset sizes validated (16–1024 px); new simplified document/vault silhouette, stronger document strokes and four-spoke wheel, original visual identity/palette and transparent rounded tile retained. AppIcon.icns extracted from the built app visibly matches the new artwork; high-resolution assets compiled in Assets.car. Release signature verified; entitlements match installed V1 exactly. Local development signing is retained; no notarization/public distribution.

Final Release build passed (`.local/V2ReleaseCandidate/release-build-final.log`); the initial build was followed by a small incremental build to include Release test-pane preference isolation. Three targeted Release tests passed (`release-smoke-tests.log`): synthetic Evernote import with dates/tags/attachments, direct-PDF commentary/search/stale-write/original-byte integrity, and rich-note publication/verified backup/separate-library restore. No full regression, OCR/AI, accessibility audit or benchmark.

Native Release entry-point smoke passed: existing 10,004-note synthetic profile, original two-page PDF open, commentary edit/Save, and exact saved-marker search in All Documents and its notebook. Marker `releasecandidateuat` was appended only to synthetic sample 01. Search initially missed the fresh edit during background refresh and later found exactly one result; immediate index freshness/latency remains manual acceptance, not a measured passing target. Release quit normally. No production/iCloud/NAS/other-Apple-ID testing. Both ZIPs passed archive checks and their executables match source bundles; installed V1 signature remains valid. Installer/rollback execution is deliberately unperformed; installer changes received syntax validation only.

## Future approved cutover — do not execute yet

1. Review the icon and candidate in synthetic/staging data. Resolve/accept search freshness and remaining compatibility limitations.
2. With explicit permission, quit V1 on every participating Mac; independently back up the complete downloaded production library, verify it and test restore to a separate location. Preserve this pre-V2 backup and the V1 ZIP independently of rolling installer backups. No production backup was made by this task.
3. After explicit installation approval, run the existing safeguarded installer with the exact candidate source (new explicit-source option):

```sh
/Users/bill/Developer/DocVault/Scripts/release-install.sh --install-from "/Users/bill/Developer/DocVault/.local/V2ReleaseCandidate/Build/Build/Products/Release/DocVault.app"
```

It verifies the bundle/signature, refuses a running DocVault, retains the previous app as the single rollback ZIP outside Applications, and registers only canonical `/Applications/DocVault.app`. Do not use the default/--install-only path for this V2 candidate: those still target `.local/V1Release`.

4. Only after backup and separate production-access approval, launch canonical installed V2 and choose the approved library. Do not let an older client edit V2 rich-record schemas; old readers fail closed. Expanded shared/multi-device acceptance and former Packages 6–7 remain V3 work.

## Rollback plan

During staging, quit candidate and continue using unchanged `/Applications/DocVault.app`; no production rollback is needed.

After a future cutover: quit all clients; retain the V2 library/changes and create a recovery copy. Extract `DocVault-V1-preserved.zip` to a separate staging folder, then use `release-install.sh --install-from <extracted DocVault.app>` with explicit approval. Restore the verified pre-V2 library backup into a separate library and select that in V1. Never point V1 at V2 rich-edited records, overwrite the V2 library, or assume new V2 edits are backward-compatible. Reconcile post-cutover changes separately. No rollback installation or production restore has been executed.
