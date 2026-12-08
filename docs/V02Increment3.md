# V0.2 Increment 3 — Editable AI Instructions

Status: implementation in validation, not yet engineering closeout or user acceptance. Baseline: engineering `69a48f0`, documentation `cc18411`. Increment 2 acceptance and permanent remote-access planning remain intact. Increment 4 is not authorized. No push.

## Native Settings and actual capabilities

Settings → AI Configuration provides a native capability picker and plain multiline editor for filename generation, filename refinement, notebook classification, tag suggestions, document summaries, metadata extraction, Quick Analysis preferences and Deep Analysis preferences. Each shows its actual factory advice or exact custom text, description and factory/custom state. Unsaved changes are visible. Save publishes all draft capabilities; Revert reloads saved settings. Capability Restore changes one draft; confirmed Restore All changes all drafts, and Save persists a new revision. No restoration automatically analyzes or mutates documents. Empty custom text deliberately removes optional advice, retaining protected rules. Model validation failure and invalid/oversized text preserve the open draft.

Quick/Deep advice controls output emphasis within protected page selection/coverage. Refinement advice only runs on the existing optional retry; no retry is added merely because it was edited. Actual relevant factory guidance comes from the bundled versioned resource, including accepted naming text and relevant schema advice. Shared schema field names, bounds, source/evidence/page/date rules, context selection and dynamic source cues are not eight independently replaceable model calls. No mandatory naming template is introduced.

Settings supports native selection/typing/scrolling/keyboard Save, system appearance and a scrolling editor area and fixed footer. Unsaved drafts survive capability switches within the AI destination; leaving that destination or closing its editor session discards them. Save/Revert/default controls are intentionally basic; no prompt-testing/comparison/history/rollback/import/export UI exists.

## Protected instruction architecture and factory equivalence

Factory-only execution retains literal accepted page system instructions, page prompt builder, schema descriptions, naming cues, refinement prompt and schema and factory filename ranking. Source comparison confirms FilenameNamingGuidance.swift is byte-for-byte identical to `367cc1d`; fixed page/refinement builders and factory schemas match accepted Increment 2 `69a48f0`. New tests compare configured factory calls directly with those original builders. Factory naming is not rewritten or optimized.

An override selects a protected custom system policy, neutral structural schema guides, and resolved applicable capability text encoded as advisory JSON in the existing combined request. This necessary custom-only composition change can affect other output even when only one capability changes. Factory advice for unmodified capabilities is still included. Custom generation omits factory editorial source cues/ranking and avoids optional factory refinement when grounded; custom refinement uses the first generated alternative and does not require a lower factory editorial penalty. Grounding, supporting evidence, contradictory-date omission and safe basename normalization remain. Existing warnings may still advise a human about filename quality; they do not enforce templates.

Application code retains on-device-only provider selection, no tools/cloud/network, original integrity, filename/collision/duplicate safety, stable unique existing-notebook UUID resolution, evidence/pages, bounded responses and human approval. Custom text cannot call a filing action, create a notebook, replace a review draft or mutate approved metadata. Instructions and model outputs are not a factual-accuracy guarantee. Existing summary/tag advisory output still requires human review.

## Configuration persistence, identity and provenance

Schema 1 stores profile UUID, revision UUID, parent revision, whole-second ISO modification time, factory identity, effective fingerprint and exact customInstructions keyed by stable capability IDs. Missing means factory; empty is distinct. Unknown versions/capabilities, factory mismatch, NUL, more than 16,384 UTF-8 bytes per override or 32,768 combined are rejected. Whitespace is preserved. The canonical sorted-JSON SHA-256 includes exact resolved text, custom key selection and factory/composer/schema/OS-flavor identities, excluding profile/revision/timestamps. Notebook vocabulary/revision remains separately pinned and compared.

User/device-local sandbox Application Support/DocVault/Configuration is outside Git and libraries. active.json publishes atomically; immutable revisions/UUID.json retain reconstruction data. Failed writes preserve the active revision. Unsupported/invalid bytes are retained; explicit Restore All plus Save preserves an invalid copy before recovery. Symlinks are rejected, stale saves checked again after asynchronous validation. This is application-local persistence, not a distributed transaction, authorization service, synchronization protocol or independent backup. No personal preferences or raw custom text are copied to document metadata or committed.

Inbox processing pins the snapshot before extraction. Selected-PDF diagnostic analysis also uses saved instructions; the fixed synthetic diagnostic remains a labelled factory baseline. Deterministic clients/CLI default to factory unless explicitly configured. Runs and derived document metadata record optional aiInstructions provenance (profile/revision/factory/composer/hash/custom capability IDs). Legacy metadata stays readable without rewrite; legacy checkpoints without identity are not reused. Compatible resume compares full provenance plus existing source/extraction/provider/policy/budget/catalog checks. Even restoring factory text creates a new revision and invalidates older checkpoint reuse. Active runs retain their pinned snapshot when Settings changes.

## Context capacity

Save validates structural limits, actual model instructions/schema/token count, current notebook catalog, mode/refinement wrappers, response reservations and source reserve. Factory-only composition is unchanged. Execution plans accepted factory source slices, then verifies the custom composition fits those same slices; it rejects rather than truncating instructions/source, reducing coverage or adding chunks to fit settings. Actual counted tokens are recorded. A direct on-device counting probe measured the 8,192-token context: factory system/schema/wrapper 188/746/496 tokens, custom filename sample 270/577/182, with unchanged 1,400 output and 384 safety reservations. This sample had 4,978 factory versus 5,379 custom source-token room; custom instructions do not necessarily cost more than full factory advice. These are tokenizer counts, not guaranteed model accuracy or a promise that all configurations fit. A 16,000-byte custom summary passed structural limits but was rejected by actual context validation before inference. Refinement similarly rejects an oversized existing source chunk without truncation. Save-time acceptance cannot guarantee every later document/catalog fits. Custom Save when model validation is unavailable fails visibly; factory restore/manual workflows remain possible. macOS 26.0–26.3 conservative-byte runtime remains unverified.

## Actual on-device fictional evaluation

Developer-only `docvault-ai-diagnostic --instruction-evaluation <local output>` used in-memory fictional text for five document types. It opens no personal library/configuration and is not the deferred product prompt-testing interface. Both configurations analyzed all text of each one-page fixture, retaining existing protected guards. Custom generation requested concise sentence-case source-supported names without a template; custom summary requested one short sentence beginning “Overview:”. All five custom summaries used that opening. Filename wording changed; sentence case was not consistently obeyed. No deterministic output or accuracy guarantee is inferred.

| Fictional fixture | Factory seconds | Factory requests | Custom seconds | Custom requests |
|---|---:|---:|---:|---:|
| Navimow receipt | 9.42 | 1 | 10.35 | 1 |
| Rhythm bill | 6.84 | 1 | 7.33 | 1 |
| Bank statement | 6.65 | 1 | 8.26 | 1 |
| Insurance policy | 13.73 | 2 | 7.15 | 1 |
| Owner manual | 7.43 | 1 | 10.54 | 2 |

Factory total: **44.06 seconds / 6 requests**, mean 8.81 seconds. Custom total: **43.63 seconds / 6 requests**, mean 8.73 seconds. One serial sample per configuration per fixture, factory first, same on-device Mac; no warmup, repeated distribution or performance claim. The factory insurance policy used the existing optional refinement (2 requests); the custom owner manual used it (2), one more than that fixture’s factory run. No per-capability inference calls were introduced. Other fixtures used one request each.

Custom Rhythm billing-period evidence was rejected by the existing role guard; it was not silently treated as verified. Some outputs contained invalid amount formats or unsupported section excerpts; existing guards omitted them and recorded warnings. Names sometimes omitted issuer/date despite the preference, and summaries could emphasize missing dates rather than setup content. These remain reviewable prototype limitations, not prompts to retune accepted factory naming.

Host: Apple M3 Pro, 18 GiB, arm64, macOS 27.2.1, Xcode 27.2. Minimum macOS 26 runtime is unperformed. Synthetic aggregate outputs are retained locally; no personal content is committed.

## Package and presentation regression

Full package command passed **126 tests: 41 Core and 85 Services** (`.local/increment3-final-package.log`). Twelve new tests cover factory-equivalent builders, all eight exact-text identities/scoped composition, empty/unknown/oversized data, atomic save/relaunch/restore/stale writes, fault-injected publication, invalid-profile preservation/recovery, capacity rejection/symlinks, compatible/incompatible/legacy checkpoints, pinned runs during Settings changes, malicious preference/evidence rejection, preserved draft/approval/original/catalog and manual filing with invalid configuration. Existing 114 package regressions remain.

Standalone native presentation compilation/execution passed **13 checks** (`.local/increment3-presentation.log`), retaining locale/partial-date precision, invalid fallbacks and filename display behavior.

## Native UI regression and visual evidence

The full native invocation exercised all existing 11 methods: **10 functional regressions passed**, and the six-state observational accessibility method completed with every finding retained. The new Settings method failed, so the complete invocation is **not** reported as passing. Log: `.local/increment3-native-full.log`. Existing checks cover import/manual approval/relaunch, OCR/draft retention, cancellation, failure guards, notebook management, list/date preferences and workspace appearance/navigation.

Targeted Settings runs demonstrated factory display, custom typing/unsaved state, Command-S Save, successful Revert after the layout correction, and capability switching. The original short-window footer clipping was fixed with a scrolling editor area and fixed footer actions. A long character-by-character oversized-input run was interrupted; the test now pastes that input and restores prior clipboard contents. An overlapping teardown interfered with the next run's typing; a later run lost the application automation connection before checks completed. No crash report was found, and that connection failure's cause is unresolved. None of these attempts is marked passed. Further retries stopped after Bill requested lower testing cost. The complete new Settings test, native custom-profile relaunch, bulk restore, error-state and dark-mode captures remain **unverified/incomplete**. The checked-in targeted test remains available for a later focused run; do not repeat full regressions merely for a clean aggregate log.

Actual unedited window captures from the corrected layout (fictional configuration only):

| View | Capture |
|---|---|
| AI Configuration / factory filename instructions, light | [Factory](screenshots/V02Increment3/AI-01-factory-filename-light.png) |
| Customized filename instructions / unsaved state | [Unsaved](screenshots/V02Increment3/AI-02-custom-unsaved.png) |
| Saved customization, revision and accessible footer | [Saved](screenshots/V02Increment3/AI-03-custom-saved.png) |
| Another editable capability | [Summary](screenshots/V02Increment3/AI-04-summary-editor.png) |

Validation-error, restore-confirmation and AI Configuration dark-mode screenshots were **not captured**. Prior dark workspace images are not substituted for them. This remains implementation work awaiting focused UI validation and review, not a completed engineering acceptance milestone.

## Accessibility and limitations

Prior findings remain retained: Increment 2 recorded 61 repeated application contrast observations across six states (not 61 unique controls), 72 PDF-area and 48 structural description observations. These classifications are provisional. Audit execution is not accessibility certification. VoiceOver, full keyboard traversal/Full Keyboard Access, alternate locales and minimum-OS runtime remain unverified. No findings are suppressed as a passing audit. Fresh audit results match the prior aggregate: 61 application contrast observations, 72 PDF-area and 48 structural description observations. Raw six-state records are in screenshots/V02Increment3/accessibility-<appearance>-<state>.txt. No finding was suppressed. Settings typing/Command-A/Command-S was observed; comprehensive Settings keyboard traversal and contrast audit remain unverified.

Existing interactive library was inspected read-only through hashes, never opened through LocalLibraryStore or migrated by this work. All 87 paths in the previous milestone inventory retain identical bytes; the current tree additionally contains notebooks.json and .writer.lock (89 regular files). No inference, test fixture or configuration operation targets that library. The timing/origin of those two additions is not inferred from the old inventory. UI tests use UUID-isolated libraries and configuration profiles.

## Interactive review steps

Open Settings → AI Configuration; select each capability and scroll its real factory text. Edit fictional text, check unsaved state, switch capabilities, Revert, Save, close/reopen and verify the saved revision. Restore one capability; confirm Restore All edits drafts only, then Save. Try excessive text and model unavailability; verify visible errors and retained drafts. With an isolated fictional document, explicitly start analysis, then edit settings; verify the active run’s older provenance and next run’s newer revision. Confirm saved names/drafts stay unchanged until explicit user actions. These are instructions for review, not claims of performed interactive acceptance.

## Modified files, commits and scope gate

Core: configuration/resource, optional analysis/document provenance and custom editorial selection. Services: private persistence/identity/composition/capacity, provider variants, pinned inbox/long analysis/refinement, metadata provenance. Native app: Settings editor, processing/diagnostic integration and provenance display. Tests: configuration/service regression and native Settings flow. Developer CLI: five-fixture synthetic evaluation. Documentation: Requirements, Architecture, ADRs, Data Model, Security, AI Strategy, AI Configuration, Testing Strategy, Roadmap, README, AGENTS and CHANGELOG.

Local implementation snapshot: `80f2b23` (`feat: add AI instruction configuration with UI validation pending`). This documentation follow-up records that identity and retains the incomplete UI gate. The working tree was clean before this report-only follow-up; no tests or inference comparisons were repeated. No push, external dependency, personal configuration commit, library migration, cloud/NAS/web/iOS implementation or Increment 4 work is performed.
