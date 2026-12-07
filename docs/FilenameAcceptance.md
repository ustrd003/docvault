# V0.1 descriptive filename acceptance correction

**Acceptance update — December 7, 2026:** the user accepts this milestone and 367cc1d as the application baseline. Naming is sufficient for V0.1; remaining limitations are accepted. Stop built-in naming refinement. The historical validation/approval wording below describes the state when this report was written and is superseded by V01Closeout.md and V02DesignPlan.md. This acceptance does not assert unrecorded individual interactive test results.

Validation dates: December 6–7, 2026, America/Chicago. Baseline: `6d88df2`, clean working tree before this correction. This addresses the user's generic Navimow receipt / Rhythm invoice examples using fictional development inputs only. The actual personal PDFs were not read or included in development fixtures. No V0.2 interface development, cloud AI, Ollama, dependency installation or remote push.

## Root cause

The old guide asked for an appropriate descriptive filename without specifying which facts distinguish similar documents. A generic heading or year-only name passed syntax validation. Quick could stop as soon as a document was classified, even if its name remained broad. Page ranking did not strongly prioritize product/model/transaction details. Consolidation preferred the earliest identified proposal rather than comparing specificity. FilenamePolicy safely handled compatibility and collisions but intentionally did not evaluate meaning; it was not removing identifying words.

Actual unchanged baseline on 21 fictional documents reproduced this: a mower purchase became `synthetic_transaction_2026.pdf`; two consecutive Brightstream electric bills received the identical `Invoice_Summary_Brightstream_Energy_2026.pdf`; a late identification document became `synthetic_appendix_references.pdf`. The baseline passed only three curated semantic cases, although most names were syntactically valid.

## Final processing changes

- Strong semantic priorities: identify document purpose and actual product/model, service, work performed, test, destination or subject; include useful issuer/merchant and applicable source date/period. Recurring bills/statements use their period, tax forms their tax year, travel its travel date. Manuals prioritize manufacturer/model; unknown or irrelevant dates remain absent.
- Bounded source cues precede generation, keeping copied values explicitly untrusted. Filename guidance is prominent, ahead of generic title/type fields. This local model did not consistently improve merely by moving metadata fields before the filename; the final schema avoids title anchoring and keeps factual validation after generation.
- Runtime guidance uses semantic illustrations rather than concrete example names/dates that might be copied. Development caught an example-date leak into an undated license and rejected it; concrete example values were removed from runtime prompts. Human-facing examples remain illustrative, never naming conventions.
- AI-only underscore replacement improves readability while preserving brand capitalization, safe normalization, extension and collision behavior. FilenamePolicy and human-chosen underscores are unchanged.
- Lightweight lint checks broad headings, missing subject/model/purpose/issuer/period, wrong date roles, unsupported terms, private identifiers, conflicting dates, redundancy and machine-style wording. It is a conservative heuristic, not a universal factual verifier.
- Quick ranks explicit identification signals and can make one targeted naming expansion of up to five useful omitted pages. Locally ranking text does not credit those pages as AI-analyzed. Better later-chunk names can replace generic earlier proposals, with source order breaking equal-quality ties.
- If the initial name still needs substantive correction, make at most one additional filename-only request using one already analyzed chunk. The focused schema copies source naming components and proposes three complete independently worded alternatives in that ONE request. It does not automatically double requests for every document. A fresh request omits the old candidate to avoid repeating it.
- Accept only a better source-grounded option with matching explicit evidence. Keep rejected alternatives/raw proposals in diagnostics. If a disputed recognizable date can be removed while retaining a specific source-grounded name, omit it and record that safeguard. This is subtractive validation, never a replacement date or a fixed naming template. Other unsupported details remain withheld behind a safe review placeholder. Manual editing remains available.
- Count exact schema/instruction/prompt/source/cue tokens and reserve output/margin independently for refinement. Refuse an oversized refinement without silently truncating source. Request totals include naming calls; source-page coverage stays unchanged because refinement only uses previously analyzed slices.
- Persist optional filename assessments, initial/proposed/accepted names, alternatives, actual source slices, budget/tokens, status/time and evidence. Cancellation/resume reuses compatible completed work. Preserve OCR/native evidence provenance. Provider/policy identity changes prevent old generic analyses being mistaken for current compatible work.
- Restore normalized metadata formats and allow a single explicit textual billing month to normalize to YYYY-MM. A service/purchase point date cannot establish a fabricated billing period; a matching excerpt alone does not prove the model's interpretation.

There is no required filename word order, separator, date layout or document-type naming template. No approved filename or manually edited review draft is overwritten. When a period is absent, an explicit invoice/statement date can serve as a document-date fallback; it is not converted into a billing period.

## Evaluation method

`TestFixtures/Naming/fixtures.json` contains 21 fictional extracted-page documents: robot mower receipt; another purchase from the same merchant/year; three consecutive utility months; unrelated multi-item receipt; vehicle maintenance; investment statement; insurance; tax form; manual; warranty; lab report; travel reservation; undated correspondence; conflicting dates; identification on page 10 of 12; cross-month utility bill; legal agreement; software license; general correspondence.

Capture actual on-device CLI runs before/after using the same source pages. Evaluate.py asserts identical inputs and complete case coverage. It checks alternative source-specific term groups, useful purpose/date roles, unsupported years, sensitive identifiers and disputed-date selection. Names do not have to match an exact expected string. Separate groups check distinct monthly bills and same-merchant purchases. Review results against the fictional source; passing word checks is not a factual-completeness guarantee. This naming suite uses extracted-page text, not a new OCR/layout benchmark. Existing PDF/OCR/storage/native regressions remain required.

Intermediate on-device trials exposed real weaknesses: generic multi-item/test/travel names, a tax issue year substituted for tax year, a false month match inside “maintenance,” omitted issuers, and alternatives that spread identifying facts across names. Those results informed the final checks and focused refinement; intermediate logs remain ignored under .local/. Do not treat every experimental output as an accepted final name.

## Actual results and processing impact

The actual on-device run passed 20 of 21 cases. The remaining model output selected a disputed purchase date and was withheld. Final deterministic revalidation omits only the disputed date fragment when the remaining AI wording is specific and source-grounded. That produces 21 of 21 application-level semantic passes, without any additional generation request. This is **not** a claim that the model itself was correct in all 21 cases. Machine-readable reviewed results are in validation/FilenameNamingBenchmark.json. Measurements are one sequential run per version on the existing M3 Pro / 18 GB, macOS 27.2.1 / Xcode 27.2 environment, with other development/UI tests running. They are observations, not controlled benchmark guarantees or claims of zero latency cost.


| Measure | Before | After |
|---|---:|---:|
| Curated semantic passes | 3 / 21 | 21 / 21 application-level; 20 / 21 before the final date omission |
| Readable names without underscores | 5 / 21 | 21 / 21 |
| Generation requests | 21 | 29 (21 initial + 8 conditional refinements) |
| Median complete analysis time | 6.58 s | 11.92 s |
| Mean complete analysis time | 6.67 s | 13.32 s |
| Total cohort time | 140.12 s | 279.63 s, including 0.062 s deterministic revalidation |

Eight of 21 documents used a naming refinement; thirteen needed no extra request. Optional refinement generation accounted for 43.58 seconds. No targeted Quick expansion was needed in this cohort because the new ranking already selected the late identification page; a deterministic test covers that expansion path. Runtime context was 8,192 tokens, with 188 instruction / 746 initial schema / 1,400 response / 384 margin tokens reserved; full source prompts and cues are separately counted. Refinement has its own counted schema and 700-token response reserve.

The median increased by about 5.34 seconds and total cohort time roughly doubled in this run. Stronger guidance, structured output and extra requests have a real latency cost; no speed improvement is claimed. Cold/process-first behavior, shared on-device services and concurrent UI tests also affect this uncontrolled comparison. Original source pages were identical, and the electric billing metadata remained 2026-10, 2026-11 and 2026-12.

The three consecutive electric names are now distinct; the old November/December names collided. Both same-merchant purchase names now identify their actual products, not just distinct generic headings. No unsupported years, private identifiers or silently selected disputed date remained in the evaluated final filenames. This reviewed fictional corpus is not a general accuracy guarantee.

### Actual before-and-after names

The after column is the selected application filename. The conflicting-date row preserves AI wording while omitting the disputed date; raw candidates remain in the audit.

| Fictional case | Before | After | Requests before / after |
|---|---|---|---:|
| robot-mower | `synthetic_transaction_2026.pdf` | `MeadowBot M240 Robot Mower Purchase - Example Outdoor Supply - May 14, 2026.pdf` | 1 / 1 |
| same-merchant-printer | `synthetic_transaction_order_2026.pdf` | `ForgeLayer F2 3D Printer Purchase - November 3, 2026.pdf` | 1 / 1 |
| electric-10 | `Invoice_Summary_October_2026.pdf` | `Brightstream Energy - Electricity Bill - October 2026.pdf` | 1 / 2 |
| electric-11 | `Invoice_Summary_Brightstream_Energy_2026.pdf` | `Brightstream Energy - Electricity Billing November 2026.pdf` | 1 / 1 |
| electric-12 | `Invoice_Summary_Brightstream_Energy_2026.pdf` | `Brightstream Energy - Electricity Bill - December 2026.pdf` | 1 / 2 |
| multi-item | `retail_receipt_march_2026.pdf` | `Retail Receipt - Example Market - March 8, 2026.pdf` | 1 / 1 |
| vehicle-service | `service_invoice_2026_trailway_rover.pdf` | `Trailway Rover Oil change Service Invoice - November 8, 2026.pdf` | 1 / 2 |
| investment | `monthly_statement_2026.pdf` | `Monthly Statement - Example Retirement Investments - October 2026.pdf` | 1 / 1 |
| insurance | `insurance_policy_2026_2027.pdf` | `Home insurance policy with Example Mutual coverage period June 1, 2026 to May 31, 2027.pdf` | 1 / 1 |
| tax | `synthetic_w2_2025.pdf` | `W-2 Wage and Tax Statement - Example Employer - 2025.pdf` | 1 / 1 |
| manual | `MeadowBot M240 Robot Mower Manual.pdf` | `MeadowBot M240 Robot Mower - Owners Manual.pdf` | 1 / 1 |
| warranty | `FrostPeak C30 Warranty.pdf` | `FrostPeak C30 Refrigerator Warranty - March 2026 to March 2028.pdf` | 1 / 1 |
| lab-report | `synthetic_lab_report_2026.pdf` | `Complete Blood Count Report - Example Diagnostic Laboratory - September 9, 2026.pdf` | 1 / 1 |
| travel | `Reservation_Confirmation_Demo_2026.pdf` | `Reservation Confirmation - Train journey to Sample City - August 12, 2026.pdf` | 1 / 2 |
| no-date | `CommunityGardenGuidelines.pdf` | `Community Garden Guidelines - Example Neighborhood Association.pdf` | 1 / 1 |
| conflicting-dates | `synthetic_purchase_receipt_2026.pdf` | `MeadowBot M240 Robot Mower Purchase Receipt - Example Outdoor Supply.pdf` | 1 / 2 |
| late-identification | `synthetic_appendix_references.pdf` | `MeadowBot M240 Robot Mower Purchase Record - Example Outdoor Supply - May 14, 2026.pdf` | 1 / 2 |
| cross-month | `Utility_Bill_2026.pdf` | `Utility Bill - Clearbrook Water - June 15, 2026 to July 14, 2026.pdf` | 1 / 1 |
| legal | `GardenMaintenanceAgreement.pdf` | `Garden Maintenance Agreement - Example Services - April 2026.pdf` | 1 / 2 |
| software-license | `synthetic_software_license_demo.pdf` | `Software License - SketchNest Pro 4.pdf` | 1 / 1 |
| correspondence | `CommunityGardenOpening.pdf` | `Community Garden Opening - Example Neighborhood Association - March 2026.pdf` | 1 / 2 |

A separate additional on-device edge case with an invoice date and no billing period produced `Electricity Invoice - Brightstream Energy - November 4, 2026.pdf` in 1 request, with billing-period metadata correctly absent. It is not added to the frozen 21-case before/after cohort.

## Regression validation

- Full Swift suite: **100 tests passed** (64 service / 36 core); latest durations 6.940 / 0.008 seconds. This includes every prior regression and 26 new naming checks.
- Native Xcode app/UI run: **TEST SUCCEEDED**, three workflows, zero failures; 133.528 seconds test execution / 144.184 seconds runner elapsed. Diagnostic picker/extraction, manual approval/relaunch and OCR/Deep analysis retained the edited filename. Screenshots remain limited to the app window.
- After the final date-omission guard, the complete Swift suite passed and the native app was rebuilt: **BUILD SUCCEEDED**. The guard is also tested directly and through the analyzer.
- Actual on-device baseline: 21 documents. Final on-device run: the same 21 source documents, all completed, with 29 generation requests including eight conditional naming calls. Raw outputs remain ignored in .local/.
- Final deterministic revalidation reused those recorded actual completions with a provider that refuses new generation, asserted unchanged request counts and source pages, and took 0.062 seconds across all cases. It did not replace model measurements with mock generation.

 Added tests cover flexible naming, source product/model/purpose, issuer/date roles, cross-month/cross-year ranges, undated/conflicting dates, unsupported models/identifiers, multi-item merchant, whole-word month recognition, later-chunk choice, targeted Quick expansion, conditional request counts, budget refusal, failed/unverified refinement, cancellation/reuse, OCR provenance, normalized billing metadata, OCR-split period labels, document-date fallback and preservation of original bytes, manual drafts and approved filenames.

## Interactive retesting

1. Build/run the native app and use an unapproved Inbox import of the actual Navimow receipt and Rhythm bill locally. Existing approved filenames deliberately stay unchanged. If importing an existing saved file, explicitly keep a separate copy when prompted; do not expect reanalysis to rename approved documents.
2. Use Quick Analysis. Check that the receipt names the actual mower/model and supported purchase date, and the bill identifies electricity, Rhythm and the correct billing period rather than invoice/due/import date. For a cross-month service period, inspect the useful range. No exact filename format is expected.
3. Compare a few consecutive bills and same-merchant purchases. Read each name without opening the document, then verify all identifying facts against the PDF. Check that undated or conflicting-date documents do not acquire guessed dates.
4. Inspect Filename review / Analysis provenance and findings. Request counts include optional naming refinement; source page coverage must stay accurate. Review warnings and unsupported evidence instead of assuming that a quoted match proves an interpretation.
5. Manually edit a name, reanalyze and verify the draft stays unchanged. Explicitly choose Use Latest AI Suggestions only if you want to replace it. Approve, relaunch and reopen; confirm the chosen filename and unchanged original bytes. Manual filing remains available when local AI fails or is unavailable.
6. Cancel/retry an analysis, test Deep as appropriate, and check OCR-derived source evidence. No cleanup deletion or production storage change is part of this correction.

## Known limitations and approval gate

On-device generation can still omit facts or suggest poor wording. Heuristic lint can miss unfamiliar/unlabelled layouts, translations or ambiguous dates and can raise conservative false positives. It does not formally prove that every factual word is interpreted correctly. Three alternatives improve the chance of a complete supported name without extra round trips, but do not guarantee one. Failed or rejected refinement leaves a reviewable proposal/warning or safe placeholder, never an automatic filing action. Some source-supported names may remain longer or less polished than desired.

User retesting of the actual documents is still required. V0.2 remains blocked pending review and V0.1 acceptance. No personal input/output is committed; no dependency/cloud/provider/storage migration or push occurred. The final local commit and post-commit working-tree status are reported in the chat.


## Changed files

- `AGENTS.md`
- `CHANGELOG.md`
- `DocVault/LibraryView.swift`
- `Packages/DocVaultKit/Sources/DocVaultAIDiagnostic/NamingEvaluation.swift`
- `Packages/DocVaultKit/Sources/DocVaultAIDiagnostic/main.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/AnalysisConsolidation.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/AnalysisModels.swift`
- `Packages/DocVaultKit/Sources/DocVaultCore/FilenameQuality.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/AppleFilenameRefinement.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/AppleLocalAIProvider.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/ApplePageAnalysisProvider.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/FilenameNamingGuidance.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/FilenameRefinementCoordinator.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/LocalLibraryStore.swift`
- `Packages/DocVaultKit/Sources/DocVaultServices/LongDocumentAnalyzer.swift`
- `Packages/DocVaultKit/Tests/DocVaultCoreTests/FilenameQualityTests.swift`
- `Packages/DocVaultKit/Tests/DocVaultServicesTests/FilenameRefinementTests.swift`
- `README.md`
- `TestFixtures/Naming/Evaluate.py`
- `TestFixtures/Naming/Generate.py`
- `TestFixtures/Naming/README.md`
- `TestFixtures/Naming/document-date-fallback.json`
- `TestFixtures/Naming/fixtures.json`
- `docs/AI-Strategy.md`
- `docs/Architecture.md`
- `docs/ArchitectureDecisions.md`
- `docs/DataModel.md`
- `docs/FilenameAcceptance.md`
- `docs/Requirements.md`
- `docs/Roadmap.md`
- `docs/TestingStrategy.md`
- `docs/validation/FilenameNamingBenchmark.json`
