import Foundation
import Testing
@testable import DocVaultCore

@Test func textQualityRecognizesWeakNonemptyLayersWithoutClaimingSemanticAccuracy() {
    #expect(TextQualityAssessment.assess("A readable fictional utility bill for June 2026").isUsable)
    for text in ["", " ", String(repeating: "Z", count: 100), "a b c d e f g h i j k l m n o p", String(repeating: "\u{FFFD}", count: 20)] {
        #expect(!TextQualityAssessment.assess(text).isUsable)
    }
    // A fluent misleading layer is intentionally not claimed to be detectable by character heuristics.
    #expect(TextQualityAssessment.assess("A fluent but incorrect description of a scanned document").isUsable)
}

@Test func legacyPageArtifactAndMetadataRemainReadableWithoutRewrite() throws {
    let legacy = Data(#"{"pages":[{"number":1,"text":"Earlier native text layer"},{"number":2,"text":""}]}"#.utf8)
    let result = try ExtractionCodec.decode(legacy)
    #expect(result.schemaVersion == 1 && result.configuration == nil)
    #expect(result.pages[0].method == .nativeText && result.pages[1].status == .skipped)
    var metadata = DocumentMetadata(originalFilename: "old.pdf", sourceFormat: "pdf", fileSize: 1,
        sha256: String(repeating: "a", count: 64), importSource: "synthetic-v1")
    metadata.extractedTextPath = "extracted-text.json"
    let decoded = try MetadataCodec.decode(MetadataCodec.encode(metadata))
    #expect(decoded.schemaVersion == 1 && decoded.extractionSummary == nil && decoded.extractionConfiguration == nil)
    #expect(throws: ExtractionCodingError.self) { try ExtractionCodec.decode(Data(#"{"schemaVersion":999,"pages":[]}"#.utf8)) }
}

@Test func extractionSerializationCacheKeysAndSourceIdentityAreExplicit() throws {
    let id = UUID(); let hash = String(repeating: "a", count: 64); let config = ExtractionConfiguration()
    let result = DocumentExtractionResult(documentID: id, sourceSHA256: hash, configuration: config, engine: "synthetic-engine-v2",
        pages: [.init(number: 1, text: "Synthetic OCR text", method: .ocr)], startedAt: Date(timeIntervalSince1970: 1_800_000_000), durationSeconds: 1.25, status: .completed, warnings: [])
    let decoded = try ExtractionCodec.decode(ExtractionCodec.encode(result))
    #expect(decoded.pages == result.pages && decoded.schemaVersion == 2 && decoded.durationSeconds == 1.25)
    #expect(decoded.isReusable(documentID: id, sourceSHA256: hash, configuration: config, engine: "synthetic-engine-v2"))
    #expect(!decoded.isReusable(documentID: UUID(), sourceSHA256: hash, configuration: config, engine: "synthetic-engine-v2"))
    #expect(!decoded.isReusable(documentID: id, sourceSHA256: String(repeating: "b", count: 64), configuration: config, engine: "synthetic-engine-v2"))
    for changed in [ExtractionConfiguration(mode: .forceOCR), .init(recognitionLanguages: ["fr-FR"]), .init(renderDPI: 150), .init(maximumPixelDimension: 1600)] {
        #expect(!decoded.isReusable(documentID: id, sourceSHA256: hash, configuration: changed, engine: "synthetic-engine-v2"))
    }
    #expect(!decoded.isReusable(documentID: id, sourceSHA256: hash, configuration: config, engine: "new-engine"))
}

@Test func pageContextPlanRetainsBoundariesAndReportsOversizedPages() {
    let pages = (1...10).map { SourceTextPage(number: $0, text: String(repeating: "x", count: 1500)) }
    let result = DocumentExtractionResult(pages: pages)
    let plan = PageAwareContextPlan(extraction: result)
    #expect(!plan.fitsSingleRequest && plan.pageGroups.flatMap { $0 } == Array(1...10))
    #expect(plan.pageGroups.count > 1 && plan.oversizedPages.isEmpty)
    let oversized = PageAwareContextPlan(extraction: .init(pages: [.init(number: 1, text: String(repeating: "x", count: 10_000))]))
    #expect(oversized.oversizedPages == [1] && !oversized.fitsSingleRequest)
}

@Test func partialTextIsClearlyMarkedAndOCREvidenceHasProvenance() {
    let pages = [SourceTextPage(number: 1, text: "Billing period:\nJune 2026", method: .ocr),
                 .init(number: 2, text: "Unusable content", method: .none, status: .failed)]
    let extraction = DocumentExtractionResult(pages: pages)
    #expect(extraction.hasIncompletePages && extraction.text.contains("Page 2 [none; failed]"))
    #expect(!extraction.text.contains("Unusable content"))
    let evidence = EvidenceValidator.validate(excerpt: "Billing period: June 2026", claimedPage: 1, pages: pages)
    #expect(evidence.match == .whitespaceNormalized && evidence.sourceMethods == [.ocr])
    #expect(!EvidenceValidator.validate(excerpt: "Unusable content", pages: pages).isSourceMatched)
}
