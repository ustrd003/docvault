# ENEX discovery and inspection — V0.4.1

Open **File → Inspect ENEX Files…**, then select one or more exports using the native file panel. Each export reports byte size, note count, export attributes and unique-tag note association counts. Paged note records show titles, original creation/update strings, available note attributes, tag associations, inert ENML source, resource MIME/filename/attributes/decoded sizes, content classifications and warnings. Filenames and source URLs are labels only: no attachment paths are opened and no links are followed.

The service has no library/store dependency. It opens exports read-only, uses Foundation XML streaming with external entity resolution disabled (`.never`), rejects custom entity declarations in a bounded preflight and never instantiates a browser or rich-content renderer. ENML is parsed only after the outer parse completes because Foundation does not support reentrant XML parsing. Active elements/event handlers, encryption, internal note links, missing content, malformed ENML, unsupported attachment types and unknown note/resource/export elements are explicitly reported. Classification uses declared MIME types and content cues, not verification that an attachment is a valid PDF/image. Resource hashes and media counts are retained/reported where available; complete media-hash matching and payload validation remain future work.

## Large-export behavior and limits

A 32 KiB preflight buffer rejects unsafe declarations and NUL/UTF-16/UTF-32 input; UTF-8 exports are the supported path. Attachment base64 is decoded in four-character quanta and discarded after size counting; decoded attachments are never materialized. Invalid quanta, trailing/incomplete data and unsupported encodings are warnings; sizes for invalid resources count only successfully decoded quanta and are not trustworthy totals. Each note is spooled to a UUID-named private temporary directory (0700), then annotated one at a time. The UI loads 50 notes per page. This bounds memory relative to export size, while disk use grows with inspected text/metadata.

Individual text fields are capped at 2 MiB with explicit truncation warnings; notes exceeding 8 MiB of text/metadata, 100,000 XML elements, 10,000 tag associations or 10,000 resources, and XML nesting over 64 levels are rejected. Unique-tag summaries stop at 10,000 names with a warning; note records retain associations. XMLParser still owns its current-token buffers; this is not a constant-memory guarantee for adversarial single XML tokens. Truncated inspection text is never a migration source. Malformed outer XML fails that export rather than presenting a complete-looking partial count. Multi-file selection retains successful exports and shows each failed export separately.

Normal close/replacement, cancellation and failures remove temporary inspection state. Process crashes can leave private temporary results for operating-system cleanup; results are not a durable export or recovery format. Personal exports/results remain outside Git. No OCR, AI, import, notebook creation or library changes occur.

## Proposed future migration mapping — not implemented

| Source | Proposed preservation/mapping |
|---|---|
| Original ENEX | Preserve original bytes plus SHA-256 and original filename in provenance before migration; never rewrite it. |
| Note identity | Retain any available source identifiers/attributes. ENEX is not assumed to contain a stable note GUID. Use export fingerprint plus note ordinal as an import-instance identity, with explicit reconciliation across overlapping exports; do not deduplicate by title alone. Assign separate stable DocVault UUIDs. |
| ENML/rich text | Preserve complete original ENML, its source encoding and unknown supported-source attributes before generating any safe display derivative or rich note. Do not migrate from truncated inspection records. |
| Attachments | Preserve exact decoded bytes, claimed MIME, original filename, resource attributes and Evernote media/hash references; generate safe relative storage paths and SHA-256 independently. Preserve unknown resources instead of dropping them. Verify media/hash mappings and payload validity before commit. |
| Dates and tags | Preserve exact timestamp strings and tag spellings/associations with provenance; parse dates conservatively. Reuse the portable UUID tag catalog only after explicit mapping of ambiguous legacy spellings. Never silently merge. |
| Notebook/groups | Preserve any available source fields, but require verified external export-to-notebook/stack mapping where absent. File basename is a hint, never authoritative hierarchy. Unknown hierarchy is not an empty group. |
| Internal links/encryption/web clips | Retain source link targets/URLs and unresolved references. Resolve links only when identities are verified; preserve unresolved targets. Encrypted sections require separate user-led decryption. Retain clip metadata and inert source; no remote fetching. |
| Mixed notes | Preserve note-level identity/text and all attachment associations together. Choosing document versus rich-note representation, deduplication, approval, restartable migration, rollback and conflict handling requires a separately approved engine design. |

## Focused validation

Three synthetic tests passed in `.local/enex-targeted.log`: representative classifications/attributes/associations, exact source integrity and unsafe filenames; malformed XML/entities/cancellation; streamed attachment size and explicit text truncation. Earlier failures exposed macOS XML module/reentrancy behavior and silently skipped external entities; these were corrected before the successful run. One successful final Debug build (`.local/enex-debug-build.log`) followed correction of a SwiftUI declaration error. No full regressions, inference, OCR, audits or benchmarks were run.

Brief native check in a separately identified empty app profile opened the fixture, showed five notes/two unique tags, and expanded inert ENML/resource details. Source SHA-256 remained unchanged; all 89 existing library file paths/hashes matched the pre-check baseline. Multiple-file selection, cancellation, pagination beyond 50 notes and error presentation were not exercised interactively. Prior incomplete UI/accessibility findings remain unchanged. No personal exports were inspected and no real-export compatibility claim is made.

![Native ENEX inspection of the synthetic fixture](screenshots/V041/enex-inspection.png)
