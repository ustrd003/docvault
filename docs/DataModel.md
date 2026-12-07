# Data model (design unless explicitly implemented)

Library: UUID, schemaVersion, displayName and storage role. Notebook/stack: UUID, parentID, node kind, name, icon, color, sort mode/order, archived flag. Reject cycles. Names are mutable; references use IDs. Tags likewise have stable IDs.

Document: UUID, schemaVersion, revisionID, parentRevisionIDs, notebookID, title, approved metadata, originals/resources, source provenance, originalFilename, SHA-256, import timestamp and distinct document date/billing-period values. Monetary amounts require decimal + currency; absent values are absent. Future revisions must preserve history and detect concurrent ancestry.

Suggestion: provider, generation timestamp, unapproved fields, validation issues and evidence. Evidence has optional page (1-based), verbatim excerpt, explicit/inferred disposition, missing/ambiguous status; never an invented score. Page/excerpt claims must be checked against extraction. A successful structural check is not factual approval.

ImportJob: UUID, schemaVersion, staged resource references/checksums, source information, state, timestamps, attempt count, safe error code, optional suggestion and approvedDocumentID. States: pending → extracting → awaitingAI → processingAI → awaitingReview → approved; manual mode may go from extraction to review. Nonterminal states may fail/cancel. Failed jobs retain data and resumable checkpoint; restart during active work returns to a retryable checkpoint. Approved publication must be idempotent; never publish twice after a crash. Cancelled items have explicit retention/cleanup rules still to be decided; no silent deletion.

Duplicate classification: same hash = identical bytes; same filename/different hash = collision; rescans = possible semantic match; revisions = related but distinct content. Only exact detection is initially required. User choice must determine whether to retain/link/revise; never discard silently.

Steps 1–3 implement only AI diagnostic value types, validation and provider boundaries. Document persistence and the import state machine are specified here, not implemented prematurely.
