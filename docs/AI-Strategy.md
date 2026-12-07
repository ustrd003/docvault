# AI strategy

Use Apple SystemLanguageModel.default explicitly. No PrivateCloudComputeLanguageModel, remote provider, HTTP client or cloud fallback. Optional future Ollama requires approval and benchmarks. Read runtime availability each time; report device ineligibility, Apple Intelligence disabled, model not ready and future unknown reasons. Recheck before generation and handle inference failures independently of readiness.

Synthetic proof: fictional June 2026 water bill; structured filename, document type, billing period, allowed notebook, tags, summary and supporting billing-period excerpt. Framework Generable schema constrains shape. Core validation bounds strings/arrays, validates filename safety/PDF extension, period syntax and allowed notebook membership, and verifies excerpt presence. Filename choice is delegated to AI without a fixed naming convention; no expected title/date pattern is enforced. Synthetic semantic evaluation separately checks explicit bill type and period. It does not prove general AI accuracy. All fields are editable in the app; edited values are diagnostic only and are not filed.

Treat source as untrusted data in a distinct prompt section; instructions explicitly forbid obeying source commands. This reduces risk but is not a complete prompt-injection defense. No model tools or filesystem actions. Missing period/evidence may be nil and flagged; no invented confidence scores. The sample excerpt is sourced from page 1 by fixture design; full evidence/page attribution awaits real extraction.

Record raw synthetic output, validation/evaluation findings, availability and elapsed monotonic time, including failures. Do not record personal content in diagnostics. Fresh session per run; no production memory. Future long-document support must budget context, retain page associations and surface incomplete coverage. Future notebook context uses IDs and existing tags; creation requires approval. Manual filing remains mandatory when AI is unavailable. Migrated notes retain titles/metadata by default; AI enhancement is separately opt-in.

The initial app was a diagnostic. The persistent local test milestone adds explicit review and filing while retaining that diagnostic tab. See Validation.md for measured results and README.md for interactive instructions.

## Authorized PDF diagnostic follow-up

Read-only file picker extracts existing text page by page. The same local provider accepts general document text; synthetic ground-truth checks are applied only to the fictional fixture. The prototype uses the three demo notebook choices, not a complete hardcoded personal hierarchy. Cross-month service periods do not establish a single billing month; leave unknown/ambiguous periods absent. AI may still make mistakes; all suggestions remain editable and unapproved.

Limits: 50 MB, 32 pages, 9,000 source characters. Reject unsupported inputs rather than silently truncate. If a page has no extracted text, block analysis and report OCR needed. Nonempty but poor/incomplete text layers still need human inspection; comprehensive text-quality assessment/OCR is future work. Evidence excerpts are required to match the extracted text verbatim; a failed check remains visible and is not silently repaired.

Supplied bill and raw AI result stay in ignored local storage and are not fixtures. A visible customer name remained on the submitted sample; further content/output was kept local. See PDFDiagnostic.md for aggregate results only. This local processing is distinct from sharing a bill or model output with Codex.

## Approved naming policy and persistent review

AI independently proposes a descriptive filename from actual document contents. Do not enforce mandatory templates or fixed naming conventions; all examples are illustrative. Names remain editable. Preserve original source filename in metadata and source bytes unchanged, preserve the appropriate extension, sanitize compatibility hazards and never overwrite a collision. Do not invent absent dates, merchants, amounts or other details. Evernote titles remain unchanged by default in future migration. Optional user preferences may be considered later.

The persistent Inbox stores extraction, suggestions, provider information and evidence separately from a human review draft and approved metadata. Manual filing works without AI. Reanalysis updates the suggestion but retains an existing draft until explicitly replaced. Failed model processing can be retried. A suggestion, even one passing shape/source checks, never files a document automatically.

The previous supplied-PDF excerpt issue was reproduced locally without exposing its text: 44 characters, no claimed page or overlength problem, no byte-exact match, but whitespace-normalized matches on pages 1 and 2. This demonstrates whitespace/extraction formatting differences for that run; it is not evidence of paraphrasing or fabricated content. Whitespace-only normalization now has an explicit status. Paraphrases, mismatched page claims and unsupported excerpts stay unverified. Evidence warnings do not fail the whole import or block explicit human approval. No confidence scores are fabricated.

## OCR input and bounded context

AI receives selected page text with original page numbers, extraction methods and explicit missing/failed markers. Failed/pending text is not silently treated as usable. Partial analysis requires a deliberate confirmation and retains an incomplete-extraction warning alongside the resulting suggestions. Evidence matching reports native/OCR provenance; OCR confidence does not establish the correctness of a date, merchant, amount or summary. Human approval remains mandatory.

Re-extraction never replaces review drafts. It marks existing AI suggestions potentially stale; Use Latest AI Suggestions remains an explicit replacement action. Cache basis includes source/configuration/engine identity; the AI-basis artifact hash is recorded. Native/scan extraction feeds the unchanged on-device SystemLanguageModel provider, with no cloud fallback and no mandatory filename conventions.

The existing 9,000-character input limit is a conservative bound, not an exact tokenizer guarantee. PageAwareContextPlan forms bounded groups and identifies individual oversized pages. This milestone evaluates/reports the plan but does not synthesize facts across multiple model calls. Oversized documents are retained for manual filing rather than silently truncated; token/context errors remain reviewable failures. Multi-pass generation needs separate fidelity/contradiction evaluation before implementation.
