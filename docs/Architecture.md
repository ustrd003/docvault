# Architecture

Approved: one Xcode macOS application, one local Swift package with DocVaultCore and DocVaultServices, Swift Testing and XCTest UI tests, macOS 26 minimum subject to compilation. No external dependencies. Foundation Models is SystemLanguageModel only; no cloud fallback.

DocVaultCore holds portable value types, validations and the AI provider contract. DocVaultServices adapts Apple frameworks. The application owns UI state on the main actor. Async inference uses the framework's asynchronous API and a fresh session per run. A diagnostic executable reuses the service without the GUI. Future file-processing work must not block the UI.

Suggested values are never approved values. Stage imports privately before approved library publication; staging must be durable and recoverable. Versioned JSON and files are authoritative; local SQLite FTS5 is derived and never synchronized. UUID document/notebook identities survive renames. SHA-256 establishes byte identity, not semantic identity.

## Provisional storage comparison

| Option | Strength | Cost/risk |
|---|---|---|
| Notebook folders + readable filenames | Familiar Finder browsing and manual export | Notebook rename/move affects many paths; collisions and sync churn; identity must still live in metadata |
| UUID document folders + readable filenames | Stable paths, contained attachments, less notebook-move churn | Less readable top-level Finder layout; needs complete human-readable export |
| Hybrid authoritative UUID tree + generated notebook export | Stable authority plus portable familiar view | Additional space; export must be clearly derived and rebuildable |

Sprint 1 prototype uses UUID folders; no storage implementation is authorized in Steps 1–3. Production selection requires Finder, rename, conflict, collision, backup and recovery experiments. Do not introduce symlinks or duplicated authoritative trees without a separate decision.

Separate library roots are proposed for personal, work and household sharing. A shared filesystem root exposes its contents according to filesystem sharing; notebook permissions cannot conceal files from participants. Two-account validation is required. NSFileCoordinator is a candidate for coordinated access, not a cross-device lock or transaction. Observation must tolerate duplicate/missing events and reconcile on launch.

Rich notes: evaluate sanitized portable HTML plus assets against alternatives; retain ENEX source for recovery. Dedicated mobile apps remain future work.

## Read-only PDF diagnostic follow-up

The user authorized read-only PDF testing after the initial milestone. PDFKit extraction is a bounded worker service returning page-labelled values; the UI requests only user-selected read-only file access. Analysis accepts general text through the existing provider abstraction. No persistent import or storage architecture is introduced. AI chooses filenames without a prescribed convention; safe-basename checks remain. See ADRs 014/015 and PDFDiagnostic.md.
