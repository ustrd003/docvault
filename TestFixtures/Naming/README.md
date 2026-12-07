# Fictional semantic naming evaluation

Generate `fixtures.json` with `python3 TestFixtures/Naming/Generate.py`. The 21 fictional extracted-page documents cover the requested 16 categories plus consecutive utility bills, another purchase from the same merchant, legal documents, software licenses and correspondence. No personal files are read. The late-identification document puts product/date information on page 10 of 12.

Run `docvault-ai-diagnostic --naming-evaluation TestFixtures/Naming/fixtures.json` to execute actual on-device Quick Analysis, writing JSON Lines to an ignored local output file. Each row retains actual names, source pages, coverage, request counts, elapsed time and optional refinement audit. The harness rejects an unmarked/nonfictional suite; it has no filing action. PDF extraction/OCR and persistent filing remain covered by separate existing fixtures and full regressions.

Capture baseline using the prior committed provider before changing prompts. Compare with `python3 TestFixtures/Naming/Evaluate.py before.jsonl after.jsonl report.json`. Both actual runs must include all cases with identical source pages. Expectations are semantic groups of alternative source-supported terms, purpose and appropriate dates, not exact filenames. Comparison groups check distinct names for consecutive bills and same-merchant purchases. Unsupported years, private identifiers and disputed date selection fail review. Manually inspect every result against its fictional source; these checks are not a universal factual-verification system.

No fixed filename order or separator is required. Names remain AI proposals with explicit human approval. Actual personal Navimow/Rhythm PDFs are deliberately excluded; the user retests those locally.

The final disputed-date safeguard can be checked with `--naming-replay actual-synthetic-run.jsonl`. It accepts recorded fictional completions, uses a provider that refuses generation, and asserts unchanged request counts. This revalidates actual AI wording without another AI call; it must not be reported as fresh model generation.

`document-date-fallback.json` is a separate additional edge case: use an explicit invoice date when no billing period is stated, leaving billing-period metadata absent. It is not part of the frozen before/after 21-case cohort.
