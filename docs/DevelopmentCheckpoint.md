# Resume checkpoint — installer/launcher cleanup complete

Application source remains exactly at 2bfcb3e; canonical /Applications/DocVault.app matches the tested Release bundle byte-for-byte and passes signature verification. Only that app remains in Applications and in local.docvault.app Launch Services registrations. Noncanonical developer/trashed registrations were unregistered without deleting developer builds. No rebuild/regressions/AI/OCR or production-library/preferences/configuration changes.

The most recent verified previous app was archived/CRC-tested/extracted/signature-checked/content-compared at ~/Library/Application Support/DocVault Installer/Rollback/DocVault-previous.zip. macOS denied Trash deletion, so the user deleted only the seven verified DocVault backup apps in Finder. No unrelated Trash deletion. One rollback ZIP remains.

Installer now uses private temporary staging, verified ZIP rollback outside Applications, replacement recovery and unchanged-source no-op. Explicit --cleanup-backups uses verified known app paths and refuses uncertain rollback replacement; denied removal is reported. zsh syntax, cleanup/archive and no-op installation checks passed. Launch Services registration was refreshed only for DocVault. Isolated launch created a UUID test library and visible native window; ApplePersistenceIgnoreState kept existing window state untouched. Only that test instance was closed.

Ready for local script/docs commit; no push. Logs .local/installer-cleanup.log, installer-verification.log, installer-launch*.log. User can reopen the launcher/DocVault normally. No Version 2 begins.
