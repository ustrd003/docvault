# PDF extraction and OCR design

## Selection and quality

Automatic evaluates each native text layer; adequate text is selected without rendering or Vision OCR. Nonempty is not synonymous with usable. Existing Text Only forbids OCR and explicitly skips weak/empty layers. Force OCR evaluates rendered pages; a near-white page with no native text may be classified blank without recognition. Blank pages remain present and in order; the original is never modified.

Native quality policy v1 rejects: fewer than 12 meaningful Unicode letters/digits; more than 2% replacement/control characters among non-whitespace characters; fewer than 45% letters/digits; at least 12 whitespace tokens with more than 70% isolated single glyphs; or at least 24 non-whitespace characters dominated more than 50% by one character. These are decision heuristics, not language understanding, confidence or factual accuracy. Short legitimate headings may be flagged; fluent but misleading hidden layers can pass. Compare the preview/text and choose Force OCR when needed.

When automatic OCR is evaluated, adequate OCR text is selected, or a more meaningful alternative is retained with warnings. If neither result is adequate, the page is explicitly failed/skipped for AI and remains inspectable. Near-white detection samples the rendered page on a roughly 300-point-per-short-edge grid and checks for no sampled pixel below RGB 245; it is not proof of blankness and may miss very low-contrast/thin content. The page warning calls for visual inspection; no page is removed. PDF annotations, complicated tables/columns, handwriting and adversarial or malformed layers have not received comprehensive fidelity testing.

## Native APIs and rendering

SDK inspected: macOS 27.2 Vision headers VNRecognizeTextRequest.h and VNRequest.h. Selected VNRecognizeTextRequest revision 3, accurate mode, minimumTextHeight=0, language correction enabled, ordered recognitionLanguages, supportedRecognitionLanguages() validation, progressHandler and cancel(). Automatic language detection is enabled for multiple selected languages. Initial UI offers en-US, fr-FR and both; the service accepts supported language configurations. No OCR transport/service/paid SDK or external dependency exists.

PDFKit supplies text/page identity; CoreGraphics renders a crop-box image with PDF rotation respected and a white background. Requested DPI defaults to 200 (UI 150/200/300), maximum dimension 2400 pixels (service bound 600–3200). A default letter page renders at 1700×2200 pixels, about 14.3 MiB for its RGBA bitmap. DPI is requested, not guaranteed: the pixel cap can lower effective resolution, especially at 300 DPI. Source scan detail cannot be restored by upsampling.

Vision revision 3 can recognize rotated glyphs while still returning geometry in a rotated reading direction. Recognition therefore examines full-string text-box direction, tries bounded quadrant orientations, and normalizes only a derived bitmap with CoreImage when needed. Rows are grouped by vertical centers and ordered left-to-right. This is a practical row-major heuristic, not complete document-layout reconstruction; complex columns/tables can interleave.

Whole-page recognition omitted short lines in the synthetic bill despite high Vision confidence. The refined recognizer adds overlapping full-width strips of up to 1000 pixels with 200-pixel overlap. Observations are mapped back to page coordinates; overlapping same-location candidates are deduplicated, retaining an observed string rather than concatenating/inventing text. Strips recover short labels and improve coverage but do not prove completeness. Every text/score originates from actual Vision candidates. The reported average recognition confidence is over selected detected candidates; omissions are not penalized by that framework score and factual interpretation is separate.

## Resources, progress and cancellation

A worker processes one page inside an autorelease pool, retains text/diagnostics, then releases render resources before the next page. No array of full-document rendered images is retained. A rotated page may temporarily require a second upright bitmap; crop views share the current page. Vision/CoreImage/PDFKit may retain caches, and GPU/service memory is not fully represented by process RSS.

Progress reports text inspection, render/preparation, actual Vision request fractions and completed/native/OCR/failed/skipped counts. First-use Vision preparation was materially slower in measured fresh-process runs and has an explicit preparation message. Cancellation marks a thread-safe gate, cancels the active VNRequest and worker task, and preserves completed page results with cancelled/pending markers. Cancellation is cooperative; framework preparation or an uninterruptible phase may delay completion. First-use initialization timing was observed, not attributed to a specific subsystem without profiling.

## Persistence and compatibility

Document metadata remains schema v1 with optional extractionConfiguration, extractionSummary and aiExtractionSHA256. Separate artifact schema v2 holds full numbered text and diagnostics. Identity/source SHA-256, complete configuration, algorithm/framework/OS signature and completion state determine cache reuse. Old native-text artifact v1 is readable without eager rewriting but is not reused as a complete OCR-aware cache.

Each per-page checkpoint is written as immutable extraction-<UUID>.json; metadata's path/hash is atomically advanced only afterward. A crash can leave an orphan but cannot overwrite the previous valid checkpoint. Original PDFs and approved fields are independent and verified. Complete/failed/pending pages survive restart. Re-extraction traverses pages again; this milestone does not resume an unfinished Vision request or skip already completed pages automatically. Old/orphan artifacts are retained; cleanup is deferred.

## AI and integrity

Combined text retains page number, native/OCR method and status. Failed/pending content is represented by a marker and not silently treated as usable. Incomplete AI analysis requires explicit consent and persists an incomplete-input warning. Evidence checks completed page text with native/OCR provenance; a match to OCR is a match to a derivative transcript, not independent visual proof. Review drafts and approved metadata remain separate; extraction never replaces them.

The existing 9,000-character AI bound is enforced without truncation. PageAwareContextPlan reports bounded groups and oversized individual pages. Multi-pass synthesis and token-exact capacity management are evaluated/deferred; manual filing remains available. PDF source hashes are checked before/after extraction and during storage/save. No OCR PDF, searchable derivative, page deletion or original rotation/reordering is produced.
