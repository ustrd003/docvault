# AI strategy

Use Apple SystemLanguageModel.default explicitly. No PrivateCloudComputeLanguageModel, remote provider, HTTP client or cloud fallback. Optional future Ollama requires approval and benchmarks. Read runtime availability each time; report device ineligibility, Apple Intelligence disabled, model not ready and future unknown reasons. Recheck before generation and handle inference failures independently of readiness.

Synthetic proof: fictional June 2026 water bill; structured filename, document type, billing period, allowed notebook, tags, summary and supporting billing-period excerpt. Framework Generable schema constrains shape. Core validation bounds strings/arrays, validates filename safety/PDF extension, period syntax and allowed notebook membership, and verifies excerpt presence. Synthetic semantic evaluation separately checks explicit bill type and period. It does not prove general AI accuracy. All fields are editable in the app; edited values are diagnostic only and are not filed.

Treat source as untrusted data in a distinct prompt section; instructions explicitly forbid obeying source commands. This reduces risk but is not a complete prompt-injection defense. No model tools or filesystem actions. Missing period/evidence may be nil and flagged; no invented confidence scores. The sample excerpt is sourced from page 1 by fixture design; full evidence/page attribution awaits real extraction.

Record raw synthetic output, validation/evaluation findings, availability and elapsed monotonic time, including failures. Do not record personal content in diagnostics. Fresh session per run; no production memory. Future long-document support must budget context, retain page associations and surface incomplete coverage. Future notebook context uses IDs and existing tags; creation requires approval. Manual filing remains mandatory when AI is unavailable. Migrated notes retain titles/metadata by default; AI enhancement is separately opt-in.

The current app is a diagnostic, not a document-analysis or filing workflow. See Validation.md for measured results and README.md for interactive instructions.
