import Foundation
import CoreGraphics
import Testing
import DocVaultCore
@testable import DocVaultServices

func ocrFixture(_ name: String) -> URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    return root.appendingPathComponent("TestFixtures/OCR/Generated/\(name).pdf")
}

private final class CountingOCR: PageOCRRecognizing, @unchecked Sendable {
    let lock = NSLock()
    private var calls = 0
    let fails: Bool
    init(fails: Bool = false) { self.fails = fails }
    var count: Int { lock.withLock { calls } }
    func recognize(_ image: CGImage, configuration: ExtractionConfiguration, cancellation: ExtractionCancellation,
                   progress: @escaping @Sendable (Double) -> Void) throws -> OCRRecognition {
        lock.withLock { calls += 1 }
        if fails { throw OCRRecognitionError.renderingFailed }
        return .init(text: "Synthetic recognized utility bill June 2026", meanConfidence: nil)
    }
}

@Test func automaticNativeOnlyAndForceOCRMakePageLevelDecisions() async throws {
    let automatic = CountingOCR()
    let mixed = try await PDFTextExtractor.extract(from: ocrFixture("mixed-statement"), configuration: .init(), recognizer: automatic)
    #expect(automatic.count == 1 && mixed.pages.map(\.method) == [.nativeText, .ocr, .nativeText])
    #expect(mixed.pages.map(\.number) == [1, 2, 3] && !mixed.hasIncompletePages)
    let noOCR = CountingOCR()
    let existing = try await PDFTextExtractor.extract(from: ocrFixture("mixed-statement"), configuration: .init(mode: .existingTextOnly), recognizer: noOCR)
    #expect(noOCR.count == 0 && existing.pages[1].status == .skipped && existing.hasIncompletePages)
    let forced = CountingOCR()
    let result = try await PDFTextExtractor.extract(from: ocrFixture("mixed-statement"), configuration: .init(mode: .forceOCR), recognizer: forced)
    #expect(forced.count == 3 && result.pages.allSatisfy { $0.method == .ocr })
}

@Test func poorLayersTriggerAlternativeOCRAndFailuresRemainReviewable() async throws {
    let recognizer = CountingOCR()
    let result = try await PDFTextExtractor.extract(from: ocrFixture("poor-text-layer"), configuration: .init(), recognizer: recognizer)
    #expect(recognizer.count == 1 && result.pages[0].method == .ocr)
    #expect(result.pages[0].nativeQuality?.isUsable == false)
    let failed = try await PDFTextExtractor.extract(from: ocrFixture("image-only-utility-bill"), configuration: .init(), recognizer: CountingOCR(fails: true))
    #expect(failed.status == .partial && failed.pages[0].status == .failed && !failed.pages[0].warnings.isEmpty)
}

@Test func blankPagesRemainInPlaceAndCancellationRetainsCompletedPages() async throws {
    let result = try await PDFTextExtractor.extract(from: ocrFixture("blank-page-document"), configuration: .init(), recognizer: CountingOCR())
    #expect(result.pages.map(\.number) == [1,2,3] && result.pages[1].status == .blank)
    let cancellation = ExtractionCancellation()
    let cancelled = try await PDFTextExtractor.extract(from: ocrFixture("mixed-statement"), configuration: .init(), cancellation: cancellation,
        progress: { if $0.completedPages == 1 { cancellation.cancel() } }, recognizer: CountingOCR())
    #expect(cancelled.status == .cancelled && cancelled.pages[0].status == .completed)
    #expect(cancelled.pages[1].status == .cancelled && cancelled.pages[2].status == .cancelled)
}

@Test func corruptLockedEmptyAndInvalidConfigurationsAreHandled() async throws {
    await #expect(throws: PDFExtractionError.unreadable) { try await PDFTextExtractor.extract(from: ocrFixture("corrupt")) }
    await #expect(throws: PDFExtractionError.locked) { try await PDFTextExtractor.extract(from: ocrFixture("password-protected")) }
    // PDFKit rejects zero-page files before exposing a PDFDocument on this SDK.
    await #expect(throws: PDFExtractionError.unreadable) { try await PDFTextExtractor.extract(from: ocrFixture("empty")) }
    await #expect(throws: PDFExtractionError.invalidConfiguration) {
        try await PDFTextExtractor.extract(from: ocrFixture("searchable-utility-bill"), configuration: .init(recognitionLanguages: []))
    }
    let unsupported = try await PDFTextExtractor.extract(from: ocrFixture("image-only-utility-bill"), configuration: .init(recognitionLanguages: ["not-a-supported-language"]))
    #expect(unsupported.pages[0].status == .failed && unsupported.pages[0].warnings.contains { $0.contains("not supported") })
}

@Suite(.serialized)
struct VisionOCRIntegrationTests {
    func normalized(_ text: String) -> String { EvidenceValidator.normalizeWhitespace(text).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")) }

    @Test func actualVisionRecognizesEnglishImageRotatedPoorAndLowResolutionFixtures() async throws {
        for name in ["image-only-utility-bill", "rotated-scan", "rotated-scan-180", "rotated-scan-270", "poor-text-layer", "low-resolution-receipt"] {
            let url = ocrFixture(name)
            let before = try LocalLibraryStore.checksum(of: url)
            let result = try await PDFTextExtractor.extract(from: url)
            let text = normalized(result.text)
            let expected = name == "low-resolution-receipt" ? ["example", "market", "12.34"] : ["clearbrook", "water bill", "account", "000123", "june", "2026", "42.75"]
            #expect(result.pages[0].method == .ocr, "\(name): expected OCR")
            for term in expected { #expect(text.contains(term), "\(name): missing \(term)") }
            if name.hasPrefix("rotated") {
                let merchant = text.range(of: "clearbrook")
                let usage = text.range(of: "water usage")
                #expect(merchant != nil && usage != nil && merchant!.lowerBound < usage!.lowerBound)
            }
            #expect(result.pages[0].meanRecognitionConfidence != nil)
            #expect(try LocalLibraryStore.checksum(of: url) == before)
        }
    }
    @Test func actualVisionSupportsEnglishFrenchAndBilingualRecognition() async throws {
        let supported = try VisionOCRRecognizer.supportedLanguages()
        #expect(supported.contains("en-US") && supported.contains("fr-FR"))
        for languages in [["fr-FR"], ["en-US", "fr-FR"]] {
            let result = try await PDFTextExtractor.extract(from: ocrFixture("french-statement"), configuration: .init(recognitionLanguages: languages))
            let text = normalized(result.text)
            for term in ["facture", "electricite", "juin", "2026", "58,20"] { #expect(text.contains(term)) }
            #expect(result.pages[0].recognitionLanguages == languages)
        }
    }
    @Test func largeMixedDocumentKeepsAllPagesAndUsesOCRSelectively() async throws {
        let result = try await PDFTextExtractor.extract(from: ocrFixture("large-mixed-document"))
        #expect(result.pages.count == 24 && result.summary.nativePages == 20 && result.summary.ocrPages == 4)
        #expect(result.pages.map(\.number) == Array(1...24))
        #expect(!result.hasIncompletePages)
    }
    @Test func fluentMisleadingNativeLayerRequiresExplicitForceOCR() async throws {
        let url = ocrFixture("misleading-fluent-layer")
        let automatic = try await PDFTextExtractor.extract(from: url)
        #expect(automatic.pages[0].method == .nativeText && automatic.text.contains("administrative"))
        let forced = try await PDFTextExtractor.extract(from: url, configuration: .init(mode: .forceOCR))
        #expect(forced.pages[0].method == .ocr && normalized(forced.text).contains("clearbrook"))
    }
    @Test func actualVisionRequestCanBeCancelledWithoutSourceWrites() async throws {
        let cancellation = ExtractionCancellation()
        let url = ocrFixture("image-only-utility-bill")
        let before = try LocalLibraryStore.checksum(of: url)
        let result = try await PDFTextExtractor.extract(from: url, cancellation: cancellation, progress: {
            if $0.stage.hasPrefix("OCR page") { cancellation.cancel() }
        })
        #expect(cancellation.isCancelled && result.status == .cancelled)
        #expect(try LocalLibraryStore.checksum(of: url) == before)
    }
}

private struct UnavailableOCRTestAI: LocalAIProvider {
    func readiness() async -> ModelReadiness { .init(isAvailable: false, message: "Synthetic unavailable provider") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport { .init(readiness: await readiness(), outcome: "Manual filing") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { await analyze(.init(text: "", allowedNotebooks: [])) }
}
private actor TestCheckpointWriter {
    let store: LocalLibraryStore; let id: UUID; var token: UUID
    init(store: LocalLibraryStore, id: UUID, token: UUID) { self.store = store; self.id = id; self.token = token }
    func write(_ result: ExtractedPDF) async throws { token = try await store.saveExtraction(id, extraction: result, token: token) }
}
private enum TestExtractionInterruption: Error { case crash }

@Test func extractionCacheConfigurationAndReviewDraftsSurviveInboxProcessing() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OCRCache-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: ocrFixture("searchable-utility-bill"))
    let config = ExtractionConfiguration(mode: .existingTextOnly)
    try await store.saveDraft(record.id, draft: .init(filename: "A human edited name.pdf", merchant: "Fictional merchant"))
    let processor = InboxProcessor(store: store, provider: UnavailableOCRTestAI())
    try await processor.process(record.id, configuration: config, extractOnly: true)
    let firstPath = try await store.document(record.id).extractedTextPath
    try await processor.process(record.id, configuration: config)
    #expect(try await store.document(record.id).extractedTextPath == firstPath)
    try await processor.process(record.id, configuration: .init(), extractOnly: true)
    #expect(try await store.document(record.id).extractedTextPath != firstPath)
    #expect(try await store.document(record.id).reviewDraft?.filename == "A human edited name.pdf")
    #expect(try await store.extractedText(record.id)?.documentID == record.id)
    await store.close()
}

@Test func extractionCheckpointsRecoverAcrossRestartWithoutLosingOriginalOrCompletedPages() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OCRRecovery-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: ocrFixture("mixed-statement"))
    let token = try await store.beginProcessing(record.id, configuration: .init())
    let writer = TestCheckpointWriter(store: store, id: record.id, token: token)
    let url = try await store.documentURL(record.id)
    await #expect(throws: TestExtractionInterruption.self) {
        try await PDFTextExtractor.extract(from: url, documentID: record.id, checkpoint: { result in
            try await writer.write(result)
            throw TestExtractionInterruption.crash
        })
    }
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: root)
    #expect(try await reopened.document(record.id).status == .readyForAnalysis)
    let checkpoint = try #require(await reopened.extractedText(record.id))
    #expect(checkpoint.pages[0].status == .completed && checkpoint.pages[1].status == .pending)
    #expect(checkpoint.documentID == record.id && checkpoint.sourceSHA256 == record.sha256)
    try await InboxProcessor(store: reopened, provider: UnavailableOCRTestAI()).process(record.id, configuration: .init(mode: .existingTextOnly), extractOnly: true)
    #expect(try await reopened.extractedText(record.id)?.pages.count == 3)
    #expect(try LocalLibraryStore.checksum(of: await reopened.documentURL(record.id)) == record.sha256)
    await reopened.close()
}

@Test func savedPDFCanBeReextractedWithoutChangingApprovedMetadataOrOriginalBytes() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OCRSaved-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: ocrFixture("searchable-utility-bill"))
    let approved = try await store.approve(record.id, fields: .init(filename: "My approved name.pdf", title: "Human reviewed title"), expectedRevision: record.revision.id)
    try await InboxProcessor(store: store, provider: UnavailableOCRTestAI()).process(record.id, configuration: .init(mode: .existingTextOnly), extractOnly: true)
    let updated = try await store.document(record.id)
    #expect(updated.status == .approved && updated.approved == approved.approved)
    #expect(updated.extractionSummary?.nativePages == 1)
    #expect(try LocalLibraryStore.checksum(of: await store.documentURL(record.id)) == record.sha256)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: root)
    #expect(try await reopened.document(record.id).status == .approved)
    #expect(try await reopened.extractedText(record.id)?.summary.nativePages == 1)
    await reopened.close()
}

private actor RecordingOCRTestAI: LocalAIProvider {
    var calls = 0
    var lastText = ""
    func readiness() async -> ModelReadiness { .init(isAvailable: true, message: "Synthetic available provider") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport {
        calls += 1; lastText = input.text
        let value = MetadataSuggestion(filename: "A descriptive AI proposal.pdf", documentType: "Utility bill", billingPeriod: "2026-06",
            notebook: "Bills 2026", tags: ["Utilities"], summary: "Fictional bill", billingPeriodEvidence: "June 2026")
        return .init(readiness: await readiness(), suggestion: value, outcome: "Synthetic response")
    }
    func runSyntheticDiagnostic() async -> DiagnosticReport { await analyze(.init(text: "", allowedNotebooks: [])) }
}

@Test func partialAIRequiresExplicitConsentAndCarriesPageMarkersAndWarning() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OCRPartial-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: ocrFixture("mixed-statement"))
    let provider = RecordingOCRTestAI()
    let processor = InboxProcessor(store: store, provider: provider)
    try await processor.process(record.id, configuration: .init(mode: .existingTextOnly))
    #expect(await provider.calls == 0)
    try await processor.process(record.id, configuration: .init(mode: .existingTextOnly), allowPartialAnalysis: true)
    #expect(await provider.calls == 1)
    #expect(await provider.lastText.contains("Page 2 [nativeText; skipped]"))
    #expect(try await store.document(record.id).reviewWarnings.contains { $0.contains("incomplete extraction") })
    #expect(try await store.document(record.id).approved == nil)
    await store.close()
}

@Test func longDocumentPlanBlocksSilentTruncationAndAllowsManualFiling() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OCRContext-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: ocrFixture("large-mixed-document"))
    let provider = RecordingOCRTestAI()
    // Force a small bound in the pure plan test; actual provider input uses its existing conservative 9k bound.
    try await InboxProcessor(store: store, provider: provider).process(record.id)
    let extracted = try #require(await store.extractedText(record.id))
    #expect(extracted.pages.count == 24)
    #expect(await provider.calls == 0)
    let review = try await store.document(record.id)
    #expect(review.reviewWarnings.contains { $0.contains("No pages were silently truncated") })
    _ = try await store.approve(record.id, fields: .init(filename: "Reviewed large statement.pdf"), expectedRevision: review.revision.id)
    await store.close()
}

@Test func persistedV1ArtifactUpgradesLazilyAndPreservesReviewDraft() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("OCRLegacy-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: ocrFixture("searchable-utility-bill"))
    try await store.saveDraft(record.id, draft: .init(filename: "Legacy human draft.pdf"))
    let token = try await store.beginProcessing(record.id)
    let newToken = try await store.saveExtraction(record.id, extraction: .init(pages: [.init(number: 1, text: "Earlier native text")]), token: token)
    try await store.finishExtractionOnly(record.id, token: newToken)
    let metadata = try await store.document(record.id)
    await store.close()
    let path = root.appendingPathComponent("staging/\(record.id.uuidString)/metadata.json")
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
    for field in ["extractionSummary", "extractionConfiguration", "aiExtractionSHA256"] { json.removeValue(forKey: field) }
    let artifact = root.appendingPathComponent("staging/\(record.id.uuidString)/\(metadata.extractedTextPath!)")
    try Data(#"{"pages":[{"number":1,"text":"Earlier native text"}]}"#.utf8).write(to: artifact)
    json["extractedTextSHA256"] = try LocalLibraryStore.checksum(of: artifact)
    try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: path)
    let before = try Data(contentsOf: path)
    let reopened = try await LocalLibraryStore.open(at: root)
    #expect(try await reopened.extractedText(record.id)?.schemaVersion == 1)
    #expect(try Data(contentsOf: path) == before) // no eager rewrite/migration on read
    try await InboxProcessor(store: reopened, provider: UnavailableOCRTestAI()).process(record.id, configuration: .init(mode: .existingTextOnly), extractOnly: true)
    #expect(try await reopened.extractedText(record.id)?.schemaVersion == 2)
    #expect(try await reopened.document(record.id).reviewDraft?.filename == "Legacy human draft.pdf")
    await reopened.close()
}
