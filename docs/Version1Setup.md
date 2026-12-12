# DocVault 1.0 release candidate setup

## Build and update

From the repository run `./Scripts/release-install.sh` with Xcode installed. It builds Release, verifies the signature and installs `/Applications/DocVault.app`. Quit the installed app before updating. Use `--install-only` only after a successful Release build in `.local/V1Release`. Installation needs write access to Applications; request/authorize that access if macOS requires it. The most recent previous app is retained as a verified ZIP at `~/Library/Application Support/DocVault Installer/Rollback/DocVault-previous.zip`, outside Applications. Old rollback ZIPs are replaced only after a successful new installation; an unchanged Release is not reinstalled or rotated. Temporary app copies are removed. Legacy `DocVault-previous-*.app` copies can be cleaned explicitly with `./Scripts/release-install.sh --cleanup-backups`: it verifies app identities/signatures, archives and verifies the newest available copy, and only then removes verified legacy app bundles from Applications/Trash. If a rollback ZIP already exists, cleanup refuses to replace it without version review. This mode never touches libraries/preferences.

Launch DocVault from Applications or `open /Applications/DocVault.app`; Xcode is unnecessary at runtime. No libraries, preferences or AI configurations are removed. Bundle identity remains `local.docvault.app`, with existing sandbox entitlements and AppIcon.

This is a locally signed release candidate, not a notarized public distribution. Version is 1.0.0, build 1; `v1.0.0-rc.1` records the source baseline. Reserve `v1.0.0` until manual production acceptance. Keep Xcode development tools available to build future updates; no extra dependency is required.

## Library and sharing

In Settings → Library, choose a parent folder within iCloud Drive and create a named Private or Shared production library, or open an existing one. Confirm the displayed location and kind. Wait for pending downloads; use Reload when reviewing synchronized changes. Separate libraries are separate folders. In Finder, share only the intended shared folder, invite the other Apple ID with appropriate edit permissions, and have that user accept and open the same library from DocVault. Private/shared labels do not grant or revoke OS permissions. Keep private libraries outside shared folders. Conflicts retain versions and block writes; do not delete receipts or overwrite files to suppress a warning. Back up before resolving conflicts manually. Actual multi-account synchronization remains subject to manual acceptance; use one Mac at a time for migration and avoid concurrent organization changes.

## Capture

Settings → Scanner & Capture: select the folder written by ScanSnap/manufacturer software, enable monitoring, choose optional OCR/AI and retain review before filing. Leave sources untouched unless explicitly choosing Processed behavior. For iPhone/iPad, select an iCloud capture folder, use Files → Scan Documents and save PDFs there. Keep DocVault open on the Mac; pending cloud files wait for download/stability. Existing Continuity capture remains available; camera UI improvements are deferred.

## Independent backup and restore

Mount a Synology shared folder in Finder using your existing credentials; DocVault needs no NAS API or configuration. In Settings → Backup select an independent destination on that mount or a local external disk. Create a version and wait for **Complete — verified**; unavailable iCloud files must download first. Sync is not backup. Verify a selected version periodically. Restore selects a verified backup and creates a separate new library folder; the active library is never overwritten or automatically switched. Open the restored library explicitly, check counts and representative originals/attachments, then keep the old library until satisfied. Preserve independent versions; automatic schedules are deferred.

## Evernote migration

Export notebooks as ENEX in Evernote, retaining original exports and a record of notebook/stack organization (ENEX may not contain the hierarchy). Open the intended production library. File → Import from Evernote → Use Current Production Library; verify and confirm the destination. Select files or a directory, map each export explicitly to existing/proposed notebooks and groups, reconcile tags, review counts/storage/warnings/duplicates, then confirm migration. Nothing runs AI/OCR/renaming. Unsupported content is retained with warnings; potential duplicates require decisions rather than silent deletion.

After interruption, reopen the same production library, choose it in the wizard, then Resume Saved Plan. Verified source archives and checkpoints permit recovery without the original export path. Review reconciliation, retry failed/unresolved notes as appropriate and export the portable report outside Git. Compare source note/attachment totals and inspect representative rich notes, PDF/image/native attachments, tags, dates and notebook paths. Keep original ENEX exports and take a verified backup after reconciliation. No personal migration was executed during development.

## Development isolation and deferred work

Debug builds use a separate DevelopmentTestLibrary-v1 and workspace preference domain, ignore the Release production bookmark and refuse production-library opening/creation/transfer/restore. Existing test libraries and AI settings remain retained. Synthetic tests still use UUID roots. Use the installed Release app for production; do not switch future development to Release against live data. The release-candidate Git tag preserves the Version 1 baseline.

Version 2 backlog: camera/workspace polish, advanced rich editing, backup scheduling, NAS API/remote access, dedicated iOS application, advanced organization/preferences and previously deferred features. No Version 2 implementation is authorized here. Live iCloud/Apple-ID/NAS acceptance, routine UI testing and prior incomplete accessibility checks remain manual/unverified.

## Release-candidate validation

The essential synthetic production-wizard test passed: destination authorization, final confirmation, cancellation/reopen/resume, idempotent repeat imports, schema/UUID preservation and unchanged source ENEX bytes. Existing accepted migration evidence is reused. Release build and signature verification passed; installed 1.0.0 launched through macOS Launch Services against a UUID synthetic library with isolated preferences. No personal library or export was accessed. Signature is local ad-hoc (no Developer ID/notarization); external distribution/Gatekeeper acceptance is unverified. No full regression, scanner/OCR/AI or routine UI checks were repeated.

## V1 closeout / V2 isolation

Bill declared V1 UAT complete December 12, 2026. Baseline `5141d4c`, local tag `v1-uat-complete`; installed V1, production documents/settings/scoped bookmarks and AI configurations are preserved. Historical incomplete automated UI/accessibility and live multi-device/iCloud/NAS validation remain recorded limitations; UAT acceptance does not claim those checks were performed. V1 includes the migration refresh/working-revision corrections and safe Trash/attachment viewing.

V2 Package 1 develops on `codex/v2-package1`. Debug builds use `DevelopmentTestLibrary-v2` and `local.docvault.workspace.development.v2` preferences; existing production-opening restrictions remain. No production documents are used for development. Subsequent release installation and live-cloud acceptance are separate user actions.
