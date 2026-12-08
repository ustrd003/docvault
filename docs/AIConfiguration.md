# User-configurable AI instructions — permanent product requirement

Status: Increment 3 implementation in validation, December 7, 2026, authorized against 69a48f0 / cc18411. Factory naming remains the accepted 367cc1d behavior. Basic editing/default restoration is implemented; Increment 4 testing/comparison is now authorized and implemented; Increment 5 history/restore and import/export are implemented; advanced preferences remain deferred. The design sections below retain future requirements; the implementation section distinguishes current behavior.

## Native Settings experience

Provide Settings… (⌘,) → AI Configuration. Users edit normal text, without source changes, builds, terminal commands or development tools. Independently editable capabilities:

| Capability | Intended influence |
|---|---|
| Filename generation | Specificity, phrasing, useful identifying details and personal naming preferences |
| Filename refinement | How an insufficient proposal should be reconsidered |
| Notebook classification | Classification priorities among existing, authorized notebook IDs |
| Tag suggestions | Relevant terminology and tag preferences |
| Document summaries | Length, emphasis, style and useful topics |
| Metadata extraction | Fields and interpretation priorities within protected schemas and evidence rules |
| Quick Analysis preferences | Emphasis and brevity for selected-page routine analysis |
| Deep Analysis preferences | Depth, sections and emphasis for all-available-text analysis |

No mandatory naming template, pattern builder or fixed filename structure. Users may express preferences; AI still chooses an appropriate supported name. Quick text guides supported analysis behavior, not arbitrary code execution or a guarantee that omitted pages were read. Deep remains bounded and reports extraction/analysis failures.

An initial Settings layout has a capability list, instruction editor, factory/custom status, Restore This Capability, Restore All Defaults and explicit Save Changes / Revert Unsaved Changes. Explain that saved changes apply to future explicitly requested analysis. Show length/context validation and unsaved state. A read-only protected-safeguards summary explains the boundary. Keep hashes/schema details in optional diagnostics rather than the main editor.

Later increments add revision history/rollback, profile import/export, selection-based test and comparison, then optional per-notebook overrides and personal terminology. They belong in the design now but are not a requirement to build everything in the first increment.

## Protected boundary

Customizable text replaces only the advisory factory text for its capability. It cannot replace the protected instruction layer or application enforcement. Protected functionality includes privacy/security, on-device-only inference, untrusted document handling, structured schemas, full context budgeting, evidence validation and uncertainty handling, filename safety/collisions, original integrity and manual approval.

Enforce these boundaries in code as well as protected model instructions. A user instruction asking for cloud processing, invented evidence, unsafe paths, automatic approval, original modification or bypassing limits must not enable those actions. Prompt hierarchy alone is not a security boundary. No user text is evaluated as code, a tool definition, a schema or a filesystem command. Empty custom text cannot remove safeguards. Advisory specificity/style preferences are distinct from safety validation: legitimate custom preferences must not be silently overruled by a factory naming template or hardcoded semantic guide. Schemas retain protected types/formats; customization cannot add unsupported schema fields merely by requesting them.

Composition proposal: protected policy + resolved capability guidance + applicable Quick/Deep guidance + notebook/context snapshot + clearly delimited untrusted source. The eight editors do **not** imply eight model requests: combine applicable guidance within existing bounded requests. Refinement receives its applicable guidance only when refinement is needed. Factory defaults are versioned data seeded from the accepted behavior, not a new naming-tuning exercise. Audit all instruction locations during implementation, including schema-guide descriptions, source-cue wording and refinement selection; move advisory policy into the resolved configuration or make structural guides neutral, rather than adding an editor whose text is ignored by stronger hardcoded guidance.

## Portable data proposal

Store live personal configuration outside Git and outside document directories, initially in sandbox Application Support/DocVault/Configuration. Do not imply iCloud synchronization or shared-library preferences. Proposed profile scope is per macOS user, with an explicit active profile; per-library/profile selection can be refined before implementation. Per-notebook overrides remain future work.

Use versioned portable JSON, not hardcoded user-editable Swift strings. Factory advisory defaults become bundled versioned configuration resources. Protected policy/schema enforcement remains application-owned. Proposed data:

| Record | Planned fields |
|---|---|
| Instruction profile | schemaVersion, profile UUID, active revision ID |
| Immutable revision | revision UUID, parent ID, timestamps, optional restoredFrom ID, factory-defaults version, eight capability entries, content SHA-256 |
| Capability entry | stable capability ID, factory/custom selection, exact instruction text; preserve intentionally empty custom text distinctly from factory selection |
| Effective snapshot | resolved applicable instructions, factory version, protected-policy/composer/schema/selection versions, effective configuration hash |
| Analysis provenance | profile/revision ID, effective hash, applicable capability versions, pinned snapshot reference/hash and notebook-context hash |

The effective hash covers canonical serialization of exact saved/resolved text and behavior-affecting versions/parameters; exclude timestamps and profile-only display labels from the content identity. Notebook names or other labels actually sent to the model must participate in the effective context identity. Do not trim or silently rewrite instruction text for hashing. Distinguish personal profile revision identity from effective prompt compatibility. Store enough immutable local data to reproduce an old run; a hash alone cannot reconstruct its instructions. These field names/layouts are proposals for approval, not current implemented schemas.

Writes are atomic, revisions immutable and rollback creates a new revision rather than erasing history. Import validates version, size, known capability IDs and text before activation; unknown schemas are rejected without rewriting the active profile. Import offers a preview and creates a new local revision instead of overwriting arbitrary files or trusting imported paths/IDs. Export only explicitly selected configuration/history; do not include document contents or test outputs implicitly. Do not commit personal configurations, terminology, history or exports to Git; development examples must be synthetic.

## Budget, provenance and recovery

Count protected instructions, resolved custom/factory guidance, mode guidance, notebook vocabulary, schema, source, wrapper text, response reserve and safety margin. Use supported exact token counting, retaining a documented conservative fallback where unavailable. Character length alone is insufficient. Invalid/oversized drafts remain editable but cannot become active; never silently truncate instructions or source to make them fit.

Pin an immutable effective snapshot when analysis begins. Settings changes do not hot-swap it or restart running work. New explicitly requested analyses use the new active snapshot. Checkpoint compatibility includes the effective instruction hash along with existing document/extraction/provider/policy/budget identities and the pinned notebook-context hash. Initially invalidate conservatively on any active-profile behavior change; selective per-capability reuse is a future optimization, not a reason to reuse uncertain checkpoints.

A changed hash means start a new run; never merge chunks from incompatible configurations. An explicit Resume With Recorded Instructions option may later resume an old compatible snapshot, clearly labelled. Legacy runs without configuration identity remain readable but must not be assumed compatible after this feature is introduced. Show the applicable configuration revision in analysis details, including results completed under an earlier active configuration.

Saving, restoring, rolling back or importing instructions must **not** rename approved files, overwrite review drafts, trigger bulk reanalysis, change notebooks or approve suggestions. Reanalysis remains explicit and preserves manual edits.

## Non-destructive testing and comparison

After basic editing/default restore, add Test on Selected Documents and Compare With Active Instructions. Pin the same original/extraction artifacts for both sides; outputs are separate local trial artifacts, never authoritative suggested/draft/approved fields. No auto-apply. Side-by-side results show names, classification, tags, summaries, metadata, evidence, warnings, coverage, request counts and elapsed time. Names are evaluated semantically, not against an exact template.

A controlled comparison should use the same source slices that fit both budgets. If the full workflows have different selection/coverage because the custom prompt consumes more capacity, show that difference explicitly rather than presenting results as equivalent coverage. Testing requires an explicit local document selection and model readiness; failure/unavailability preserves edits and manual filing. All inference remains on-device. Trial data may contain personal information and stays outside Git; export/share requires a separate explicit user action.

## Incremental acceptance gates

1. Basic: all eight editors, factory selection/default restore, portable atomic revisions, validation, protected composition, hashes/provenance and incompatible-checkpoint rejection. No testing/history UI required yet; preserve revisions from day one.
2. Testing/comparison: selected documents, isolated trial outputs, comparable source snapshots and visible coverage/cost differences.
3. History and portability: browse revisions, rollback as a new revision, import/export previews and failure recovery.
4. Optional future: per-notebook overrides, explicit precedence, personal terminology/preferences and additional profile/library scopes.

Every implementation increment requires approval and its own validation. The later explicit Increment 3 approval authorizes basic editing/default restoration; future gates remain unapproved.

## Increment 3 implementation

Native Settings → AI Configuration offers a capability picker, multiline plain text, actual relevant factory guidance, descriptions, factory/custom and unsaved status, saved revision, Save, Revert, Restore Capability Default and confirmed Restore All Defaults. Restore edits the draft; Save publishes it. All eight capabilities are independently saved. Quick/Deep preferences influence output emphasis; protected selection/coverage does not become editable. Refinement preferences apply only to the existing optional retry. Source cues are derived context, not invented factory placeholders. Shared schema/evidence/date/coverage rules remain protected. No fixed filename template is introduced.

The factory resource accepted-367cc1d-factory-v1 contains actual accepted naming text, fixed refinement guidance, relevant schema advisory descriptions, and actual mode guidance. Factory-only prompt/system/schema construction uses the original literal branch unchanged. Any override selects protected custom composition with neutral schema advisory descriptions and resolved capability JSON in the existing combined request. This necessary composition change can change otherwise unmodified outputs; see the measured fictional examples in V02Increment3.md. A custom filename preference avoids factory editorial selection/refinement when grounded, but source grounding, conflicting-date omission, safe PDF normalization and explicit approval remain. Factory naming is not retuned.

The portable schema and private revision layout are documented in DataModel.md. Missing override means factory; exact empty text means no optional advice for that capability. Revert reloads all saved capabilities, discarding unsaved changes. Each Settings view retains drafts while switching capabilities; closing the AI destination discards its unsaved editor session. Save failure retains the open draft. Unsupported existing files are not silently replaced: explicit Restore All Defaults plus Save preserves their original bytes before recovery. History copies support provenance only; no history UI is included.

Saving checks structural limits and the real model tokenizer/current library catalog/source reserve. Execution rechecks the actual source against factory-planned slices, retaining source coverage and rejecting an over-budget composition. A short instruction can therefore save yet fail for a larger document or catalog. No instructions or source are silently truncated. When model validation is unavailable custom Save fails visibly; factory restoration and manual filing remain possible. macOS 26.0–26.3 uses conservative byte accounting; runtime validation on those releases is still unperformed.

Library and selected-PDF analyses use the saved pinned snapshot. The fixed synthetic diagnostic remains a factory baseline (labelled by tooltip), and developer CLI tools default to factory unless explicitly running the fictional instruction experiment. Settings changes never trigger reanalysis, apply suggestions or change approved files. Profile text/history remains on this device, independently of the selected library; no synchronization or automatic import/export is implemented.

## Increment 4 — isolated prompt testing and comparison

Test Instructions in native Settings opens an in-memory trial workspace. Select an existing library PDF or an external PDF without importing it; choose factory defaults, saved instructions or current unsaved edits independently for each side. Quick is the default; Deep remains available. Explicit Run comparison runs both sequentially; Run left/right updates only that result. Completed results remain while preferences are edited or another run fails/cancels. The workspace includes an unsaved-instruction editor that updates the same Settings draft without saving it. Each result identifies its configuration selection, revision/hash and analysis mode. Fields that differ are highlighted without scoring or a claim of superiority; different retained modes are labelled. Changing source clears prior results and pins a fresh catalog.

PromptTrialSession reuses existing extraction and LongDocumentAnalyzer in fresh, non-resuming runs. Compatible in-memory or library extraction is reused by source checksum, extraction configuration, engine and completion state. One selected source and notebook catalog/revision remain pinned across the comparison. Both instruction snapshots are resolved before either request; later edits cannot alter them. A changed source is rejected until reselected. Trial UUIDs and an in-memory artifact label are separate from production document/checkpoint identities. No library/configuration writes or temporary PDF copies occur; closing cancels work, clears in-memory extraction/results and releases external security-scoped access. Original checksums are verified before/after analysis. Existing context/coverage/evidence/filename/notebook safeguards remain enforced; no partial extraction is silently analyzed. Results show suggestions, metadata, evidence/warnings, coverage, analysis duration/request count and shared extraction time. A passed trial does not establish factual accuracy.

Increment 3 incomplete UI checks and recorded accessibility findings remain unchanged, not rerun or reclassified. No prompt history/rollback/configuration import/export or automatic application of results is included.

Increment 4 focused validation (December 8, 2026): final Debug build passed (`.local/increment4-final-debug-build.log`); three targeted deterministic service tests passed (`.local/increment4-targeted.log`). They cover factory/saved/unsaved selection, snapshot identity, shared extraction, independent reruns, unchanged original/library/approved metadata and saved configuration, unsupported evidence/notebook rejection, unavailable/cancelled trials and changed-source rejection. No full suites, previous AI comparisons, accessibility audits or benchmarks were repeated.

One fictional one-page electricity PDF was compared through the actual on-device trial service: factory 11.18 seconds / one request; unsaved summary preference 6.73 seconds / one request. Extraction took 0.06 seconds and was reused. Both covered all available text; original checksums remained identical. The custom summary began “Trial overview:”; this single observation is not an accuracy or performance guarantee. Fictional outputs remain in `.local/Increment4/comparison.json`, outside Git. The native XCTest runner timed out enabling automation before making model calls; that test is not reported as passed. Manual native inspection verified opening the workspace, external PDF selection, enabled independent run controls, draft-editor disclosure and closing. The screenshot shows the ready-to-run workspace; completed-result UI, library-picker interaction, cancellation interaction and full keyboard/appearance checks remain unverified. Increment 3 incomplete checks and accessibility findings remain retained.

![Native prompt-testing workspace with a fictional external PDF selected](screenshots/V02Increment4/prompt-testing.png)

## Increment 5 — history and portability

History & Portability in native AI Settings lists revision dates, active/archived status and categories changed against the recorded parent (factory baseline when no parent is available). Select a revision and category to read its exact text beside active instructions; factory/custom/explicit-empty status is visible. Confirmed Restore Selected Revision creates a new active revision instead of overwriting history. Unsaved Settings edits stay in the editor, clearly separate from the active configuration, after restoration or import.

Export Active JSON opens a native save dialog and includes only active configuration data, with history included only when explicitly selected. Import JSON opens a native file dialog, validates the file and shows a category-by-category preview against current active text. A second explicit confirmation installs it as a new local revision. Included archives are copied with fresh local identities; existing history stays intact. Exact whitespace and intentionally empty overrides survive round-trip. Imported paths, hashes and identities never control local storage or checkpoint authority. Every activation uses the existing atomic publication, context checks and new revision provenance; it never reanalyzes documents or changes drafts, approved metadata or filenames. Transfer schema/limits are in DataModel.md.

Validation (December 8, 2026): one successful Debug build (`.local/increment5-debug-build.log`) and four targeted tests (`.local/increment5-targeted.log`) passed. Tests cover restoration/history retention and relaunch; export/import round-trip, optional histories and exact text; malformed/schema/capability/length/factory/context rejection and fault-injected publication preserving active bytes; foreign IDs/paths/hashes being ignored as authority. No full regressions, AI inference, OCR, accessibility audits or benchmarks were repeated. In a separate fictional app profile, native browsing/comparison and confirmed restoration were exercised; the restored revision was new, archives remained, and the unsaved draft was visibly preserved. Native import/export dialogs, import confirmation and broader keyboard/appearance interactions were not exercised end to end. Existing incomplete UI/accessibility findings remain retained.

Limits: transfers support up to 16 MB and 256 included historical revisions; no silent truncation. Incompatible/corrupt local archives are preserved and reported, with active-only export still available. Import/restore requires current factory compatibility and on-device context validation; when validation is unavailable nothing is activated. Archives may contain valid unpublished save attempts after an interrupted write; only active.json identifies the active configuration. A failed publication may leave additional immutable archive copies, while the previous active file remains authoritative. No distributed synchronization, automated rollback or backup/recovery system is introduced.

![Native instruction history and active comparison, with fictional settings](screenshots/V02Increment5/instruction-history.png)
