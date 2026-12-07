import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private actor NamingStub: FilenameRefiningProvider {
    nonisolated let analysisProviderID = "naming-test"
    let initial: String; let refined: String; let badEvidence: Bool; let fail: Bool
    let tokenCount: Int; let cancelDuringRefinement: ExtractionCancellation?
    var refinements = 0
    init(initial: String,refined: String = "MeadowBot M240 Mower Purchase May 2026.pdf",badEvidence: Bool = false,fail: Bool = false,tokenCount: Int = 150,cancelDuringRefinement: ExtractionCancellation? = nil) { self.tokenCount = tokenCount; self.cancelDuringRefinement = cancelDuringRefinement; self.initial = initial; self.refined = refined; self.badEvidence = badEvidence; self.fail = fail }
    func readiness() -> ModelReadiness { .init(isAvailable: true,message: "Test") }
    func runSyntheticDiagnostic() -> DiagnosticReport { .init(readiness: readiness(),outcome: "Test") }
    func analyze(_ input: DocumentAnalysisInput) -> DiagnosticReport { runSyntheticDiagnostic() }
    func analysisBudget() -> AnalysisBudget { .init(contextTokens: 4096) }
    func filenameRefinementBudget() -> AnalysisBudget { .init(contextTokens: 4096) }
    func countAnalysisPrompt(slices: [AnalysisSlice],pages: [SourceTextPage],mode: AnalysisMode) -> Int { 100 }
    func countFilenameRefinement(slices: [AnalysisSlice],pages: [SourceTextPage],filename: String,issues: [FilenameIssue]) -> Int { tokenCount }
    func analyzeChunk(slices: [AnalysisSlice],pages: [SourceTextPage],mode: AnalysisMode) -> ChunkFindings { .init(identified: true,filename: initial,title: "Mower purchase",documentType: "Receipt",summary: "Fictional purchase.") }
    func refineFilename(slices: [AnalysisSlice],pages: [SourceTextPage],filename: String,issues: [FilenameIssue]) throws -> ChunkFindings {
        refinements += 1
        cancelDuringRefinement?.cancel()
        if fail { throw AnalysisError.invalidOutput }
        return .init(identified: true,filename: refined,summary: "Refinement",findings: [.init(field: "filename.subject",value: "MeadowBot M240",page: 1,excerpt: badEvidence ? "invented quotation" : "MeadowBot M240 Robot Mower")])
    }
}
private let namingSource = DocumentExtractionResult(pages: [.init(number: 1,text: "Product: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026")])
@Test func goodNamesAndSimpleUnderscorePresentationNeedNoExtraAIRequest() async throws {
    for initial in ["MeadowBot M240 Mower Purchase May 2026.pdf","MeadowBot_M240_Mower_Purchase_May_2026.pdf"] {
        let provider = NamingStub(initial: initial)
        let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: namingSource,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
        #expect(run.requestCount == 1); #expect(await provider.refinements == 0); #expect(run.filing?.filename.contains("_") == false)
    }
}
@Test func genericNameGetsOneGroundedRefinementWithoutChangingPageCoverage() async throws {
    let provider = NamingStub(initial: "Order Summary 2026.pdf")
    let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: namingSource,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
    #expect(run.requestCount == 2); #expect(await provider.refinements == 1)
    #expect(run.filenameReview?.acceptedFilename == run.filing?.filename); #expect(run.filenameAssessment?.issues.isEmpty == true)
    #expect(run.coverage.analyzedPages == [1]); #expect(run.chunks.count == 1)
    #expect(run.filenameReview?.evidence.first?.validation?.isSourceMatched == true)
}
@Test func unsupportedOrUnverifiedRefinementCannotReplaceTheInitialProposal() async throws {
    for provider in [NamingStub(initial: "Order Summary 2026.pdf",refined: "MeadowBot X999 Mower May 2026.pdf"), NamingStub(initial: "Order Summary 2026.pdf",badEvidence: true)] {
        let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: namingSource,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
        #expect(run.filenameReview?.acceptedFilename == nil); #expect(run.filing?.filename == "Order Summary 2026.pdf")
        #expect(await provider.refinements == 1)
    }
}
@Test func failedRefinementLeavesManualWorkflowAndMetadataAvailable() async throws {
    let run = try await LongDocumentAnalyzer(provider: NamingStub(initial: "Order Summary 2026.pdf",fail: true)).analyze(extraction: namingSource,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
    #expect(run.filenameReview?.status == .failed); #expect(run.filing?.documentType == "Receipt")
    #expect(run.coverage.analyzedPages == [1]); #expect(!run.warnings.isEmpty)
}
@Test func lateIdentificationSignalIsRankedBeforeGenericAppendixPages() {
    var pages = (1...12).map { SourceTextPage(number: $0,text: "Fictional reference appendix") }
    pages[9] = .init(number: 10,text: "Product: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026")
    #expect(AnalysisSelection.initialPages(pages,mode: .quick).contains(10))
}

@Test func overBudgetRefinementDoesNotTruncateOrSubmitAnotherRequest() async throws {
    let provider = NamingStub(initial: "Order Summary 2026.pdf",tokenCount: 9999)
    let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: namingSource,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
    #expect(run.requestCount == 1); #expect(await provider.refinements == 0)
    #expect(run.warnings.contains { $0.contains("no source was truncated") })
}
@Test func cancellationDuringNamingAndResumeReuseTheInitialAnalysis() async throws {
    let id = UUID(); let gate = ExtractionCancellation()
    let cancelled = try await LongDocumentAnalyzer(provider: NamingStub(initial: "Order Summary 2026.pdf",cancelDuringRefinement: gate)).analyze(extraction: namingSource,documentID: id,sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text",cancellation: gate)
    #expect(cancelled.status == .cancelled); #expect(cancelled.filenameReview?.status == .cancelled)
    let provider = NamingStub(initial: "Order Summary 2026.pdf")
    let resumed = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: namingSource,documentID: id,sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text",resume: cancelled)
    #expect(resumed.status == .completed); #expect(resumed.requestCount == 3)
    #expect(resumed.filenameReview?.acceptedFilename != nil)
    let again = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: namingSource,documentID: id,sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text",resume: resumed)
    #expect(again.requestCount == 3); #expect(await provider.refinements == 1)
}
@Test func namingRefinementPreservesDraftApprovedNameAndOriginalBytes() async throws {
    let pdf = try makePDF(["MeadowBot M240 Robot Mower Purchase May 2026 fictional transaction."])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: pdf); try? FileManager.default.removeItem(at: root) }
    let original = try Data(contentsOf: pdf)
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: pdf)
    let human = FilingMetadata(filename: "Human_chosen_mower_receipt.pdf",title: "My mower")
    try await store.saveDraft(record.id,draft: human)
    try await InboxProcessor(store: store,provider: NamingStub(initial: "Order Summary 2026.pdf")).process(record.id)
    let analyzed = try await store.document(record.id)
    #expect(analyzed.reviewDraft == human); #expect(analyzed.suggested?.filename != human.filename)
    #expect(try await store.analysisRun(record.id)?.filenameReview?.acceptedFilename != nil)
    _ = try await store.approve(record.id,fields: human,expectedRevision: analyzed.revision.id)
    await #expect(throws: LibraryError.self) { try await InboxProcessor(store: store,provider: NamingStub(initial: "Different name.pdf")).process(record.id) }
    #expect(try await store.document(record.id).approved?.filename == human.filename)
    #expect(try Data(contentsOf: await store.documentURL(record.id)) == original)
    await store.close()
}

@Test func weakQuickNameExpandsUsefulOmittedPagesOnceWithoutCreditingUnseenPages() async throws {
    var pages = (1...12).map { SourceTextPage(number: $0,text: "Fictional reference appendix") }
    for index in 2...7 { pages[index] = .init(number: index+1,text: "Product: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026") }
    let provider = NamingStub(initial: "Order Summary 2026.pdf")
    let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: .init(pages: pages),documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
    #expect(run.filenameExpansionPages == [5,6,7,8])
    #expect(run.chunks.count == 2); #expect(run.selectedPages.count == 9)
    #expect(run.coverage.omittedPages == [9,10,11]); #expect(run.requestCount == 3)
    #expect(await provider.refinements == 1)
}

@Test func filenameRefinementEvidenceRetainsOCRProvenance() async throws {
    let extraction = DocumentExtractionResult(pages: namingSource.pages.map { .init(number: $0.number,text: $0.text,method: .ocr) })
    let run = try await LongDocumentAnalyzer(provider: NamingStub(initial: "Order Summary 2026.pdf")).analyze(extraction: extraction,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
    #expect(run.filenameReview?.evidence.first?.validation?.sourceMethods == [.ocr])
}

@Test func conflictingDateOmissionRetainsAnAuditableSpecificAIName() async throws {
    let extraction = DocumentExtractionResult(pages: [.init(number: 1,text: "Product: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026\nPurchase date: June 14, 2026")])
    let provider = NamingStub(initial: "MeadowBot M240 Mower Purchase May 2026.pdf")
    let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: extraction,documentID: UUID(),sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text")
    #expect(run.filenameReview?.dateOmissionApplied == true)
    #expect(run.filing?.filename == "MeadowBot M240 Mower Purchase.pdf")
    #expect(run.filenameReview?.proposedFilename?.contains("May 2026") == true)
    #expect(run.requestCount == 2); #expect(run.filenameAssessment?.isGrounded == true)
}
