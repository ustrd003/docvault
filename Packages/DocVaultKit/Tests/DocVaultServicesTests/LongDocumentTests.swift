import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private actor RunRecorder {
    var runs: [AnalysisRun] = []
    func add(_ run: AnalysisRun) { runs.append(run) }
    func last() -> AnalysisRun? { runs.last }
}
private actor PageStub: PageAnalysisProvider {
    nonisolated let analysisProviderID = "deterministic-page-test"
    var requests = 0
    let fail: Bool
    let publicationFailureStore: LocalLibraryStore?
    let identifyAt: Int
    init(fail: Bool = false, identifyAt: Int = 1, publicationFailureStore:LocalLibraryStore? = nil) { self.fail = fail; self.identifyAt = identifyAt; self.publicationFailureStore = publicationFailureStore }
    func readiness() -> ModelReadiness { .init(isAvailable: true, message: "Test") }
    func runSyntheticDiagnostic() -> DiagnosticReport { .init(readiness: readiness(), outcome: "Test") }
    func analyze(_ input: DocumentAnalysisInput) -> DiagnosticReport { runSyntheticDiagnostic() }
    func analysisBudget() -> AnalysisBudget { .init(contextTokens: 600, instructionTokens: 50, schemaTokens: 50, outputTokens: 100, marginTokens: 50, countingMethod: "test characters") }
    func countAnalysisPrompt(slices: [AnalysisSlice], pages: [SourceTextPage], mode: AnalysisMode) throws -> Int { try slices.reduce(20) { try $0 + $1.text(in: pages).count + 10 } }
    func analyzeChunk(slices: [AnalysisSlice], pages: [SourceTextPage], mode: AnalysisMode) async throws -> ChunkFindings {
        requests += 1
        if let publicationFailureStore { await publicationFailureStore.failNextProductionPublicationForTesting() }
        if fail { throw AnalysisError.invalidOutput }
        let identified = slices.contains { $0.page == identifyAt }
        return .init(identified: identified, filename: identified ? "Fictional reference.pdf" : nil, documentType: "Manual", summary: "Fictional reference material.")
    }
}
private func source(_ count: Int = 12) -> DocumentExtractionResult {
    .init(pages: (1...count).map { .init(number: $0, text: "Page \($0) " + String(repeating: "reference material ", count: 14)) })
}
@Test func boundedChunksPreserveEveryCharacterAndReference() async throws {
    let extraction = DocumentExtractionResult(pages: source(3).pages.map { .init(number: $0.number, text: $0.text + String(repeating: "oversized page text ", count: 100)) }); let stub = PageStub(); let budget = await stub.analysisBudget()
    let chunks = try await AnalysisChunkPlanner.plan(pages: extraction.pages, selected: [1,2,3], budget: budget) {
        try await stub.countAnalysisPrompt(slices: $0, pages: extraction.pages, mode: .deep)
    }
    #expect(chunks.allSatisfy { $0.promptTokens <= budget.maximumPromptTokens })
    for page in extraction.pages {
        let slices = chunks.flatMap(\.slices).filter { $0.page == page.number }.sorted { $0.start < $1.start }
        #expect(try slices.map { try $0.text(in: extraction.pages) }.joined() == page.text)
        #expect(slices.first?.start == 0); #expect(slices.count > 1)
    }
}
@Test func quickIncludesLastPageAndExpandsWhenUnidentified() async throws {
    let extraction = source()
    #expect(AnalysisSelection.initialPages(extraction.pages, mode: .quick).contains(12))
    let stub = PageStub(identifyAt: 9)
    let run = try await LongDocumentAnalyzer(provider: stub).analyze(extraction: extraction, documentID: UUID(), sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived")
    #expect(run.coverage.analyzedPages.contains(9))
    #expect(run.selectedPages.count > 5)
    #expect(run.filing?.filename == "Fictional reference.pdf")
}
@Test func deepCoversAllExtractedTextAndRecordsMissingPages() async throws {
    var pages = source(4).pages; pages[2].status = .failed
    let run = try await LongDocumentAnalyzer(provider: PageStub()).analyze(extraction: .init(pages: pages), documentID: UUID(), sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived", mode: .deep)
    #expect(run.coverage.analyzedPages == [1,2,4]); #expect(run.coverage.failedExtractionPages == [3])
    #expect(run.status == .partial); #expect(run.coverage.coversAllAvailableText)
}
@Test func failedRequestsAreNotCountedAsAnalyzed() async throws {
    let run = try await LongDocumentAnalyzer(provider: PageStub(fail: true)).analyze(extraction: source(2), documentID: UUID(), sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived", mode: .deep)
    #expect(run.coverage.analyzedPages.isEmpty); #expect(run.coverage.submittedPages == [1,2]); #expect(run.status == .partial)
}
@Test func checkpointCancellationAndResumeReuseCompletedChunks() async throws {
    let recorder = RunRecorder(); let cancellation = ExtractionCancellation(); let id = UUID(); let extraction = source(6); let stub = PageStub()
    let first = try await LongDocumentAnalyzer(provider: stub).analyze(extraction: extraction, documentID: id, sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived", mode: .deep, cancellation: cancellation, checkpoint: { run in
        await recorder.add(run)
        if run.chunks.contains(where: { $0.status == .completed }) { cancellation.cancel() }
    })
    #expect(first.status == .cancelled)
    let completed = first.chunks.filter { $0.status == .completed }.count
    let retried = try await LongDocumentAnalyzer(provider: stub).analyze(extraction: extraction, documentID: id, sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived", mode: .deep, resume: first)
    #expect(retried.status == .completed); #expect(retried.coverage.analyzedPages.count == 6)
    #expect(retried.requestCount == retried.chunks.count)
    #expect(completed > 0)
}
@Test func consolidationFlagsConflictsAndRejectsWrongPageEvidence() {
    let pages: [SourceTextPage] = [.init(number: 1, text: "Amount USD 42.75. Date 2026-07-02."), .init(number: 2, text: "Amount USD 84.50. Date 2026-08-02.")]
    var chunk = AnalysisChunk(index: 0, slices: [.init(page: 1, start: 0, count: pages[0].text.count), .init(page: 2, start: 0, count: pages[1].text.count)], promptTokens: 80)
    chunk.status = .completed
    chunk.result = .init(identified: true, filename: "Example bill.pdf", summary: "Two conflicting panels.", findings: [
        .init(field: "amount", value: "42.75", page: 1, excerpt: "Amount USD 42.75"),
        .init(field: "amount", value: "84.50", page: 2, excerpt: "Amount USD 84.50"),
        .init(field: "merchant", value: "Invented", page: 2, excerpt: "Date 2026-07-02"),
        .init(field: "documentDate", value: "2026-07-02", page: 1, excerpt: "Date   2026-07-02")])
    var run = AnalysisRun(documentID: UUID(), mode: .deep, sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived", policyVersion: "test", provider: "test", budget: .init(), extraction: .init(pages: pages), selectedPages: [1,2], chunks: [chunk])
    AnalysisConsolidation.consolidate(&run, pages: pages)
    #expect(run.conflicts.first?.field == "amount"); #expect(run.filing?.amount == nil); #expect(run.filing?.merchant == nil)
    #expect(run.chunks[0].result?.findings[3].validation?.match == .whitespaceNormalized)
    #expect(run.chunks[0].result?.findings[2].validation?.isSourceMatched == false)
}
@Test func persistentAnalysisPreservesDraftAndApprovalProvenance() async throws {
    let pdf = try makePDF(["Fictional bill with enough useful text to extract."])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: pdf); try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root)
    let record = try await store.importPDF(from: pdf)
    let draft = FilingMetadata(filename: "My edited name.pdf", title: "Manual title")
    try await store.saveDraft(record.id, draft: draft)
    try await InboxProcessor(store: store, provider: PageStub()).process(record.id)
    // Approval after re-extraction must retain the older AI basis as well as the current extraction.
    for _ in 0..<5 { try await InboxProcessor(store: store, provider: PageStub()).process(record.id, extractOnly: true) }
    let basis = try #require(await store.analysisRun(record.id)).extractionArtifact
    let cleanup = try await store.cleanupPreview()
    #expect(!cleanup.candidates.isEmpty)
    #expect(!cleanup.candidates.contains { $0.path.hasSuffix(basis) })
    let processed = try await store.document(record.id)
    #expect(processed.reviewDraft == draft); #expect(processed.analysisCoverage?.analyzedPages == [1])
    #expect(try await store.analysisRun(record.id)?.filing != nil)
    _ = try await store.approve(record.id, fields: draft, expectedRevision: processed.revision.id)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: root)
    #expect(try await reopened.analysisRun(record.id)?.coverage.analyzedPages == [1])
    #expect(try Data(contentsOf: await reopened.documentURL(record.id)) == Data(contentsOf: pdf))
    await reopened.close()
}
@Test func cleanupPreviewRetainsCurrentCancelledUnknownAndRecoveryArtifacts() async throws {
    let pdf = try makePDF(["Fictional extraction checkpoint retention test."])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: pdf); try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root); let record = try await store.importPDF(from: pdf)
    var token = try await store.beginProcessing(record.id)
    let extraction = try await PDFTextExtractor.extract(from: pdf, documentID: record.id)
    for _ in 0..<6 { token = try await store.saveExtraction(record.id, extraction: extraction, token: token) }
    #expect(try await store.cleanupPreview().candidates.isEmpty)
    try await store.finishExtractionOnly(record.id, token: token)
    let before = try FileManager.default.subpathsOfDirectory(atPath: root.path)
    let preview = try await store.cleanupPreview()
    #expect(preview.candidates.count == 3)
    for path in before { #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)) }
    #expect(!preview.candidates.contains { $0.path.contains("original") || $0.path.contains("metadata") })
    let future = root.appendingPathComponent("staging/\(record.id.uuidString)/extraction-\(UUID().uuidString).json")
    try Data("{\"schemaVersion\":999}".utf8).write(to: future)
    let unknown = try await store.cleanupPreview()
    #expect(unknown.candidates.isEmpty); #expect(!unknown.warnings.isEmpty)
    #expect(FileManager.default.fileExists(atPath: future.path))
    try await store.cancel(record.id)
    #expect(try await store.cleanupPreview().candidates.isEmpty)
    await store.close()
}

@Test func durableCancelledAnalysisResumesAfterStoreRestart() async throws {
    let pdf = try makePDF((1...6).map { "Fictional recovery page \($0): " + String(repeating: "reference ", count: 30) })
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: pdf); try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.open(at: root); let record = try await store.importPDF(from: pdf)
    let cancellation = ExtractionCancellation()
    try await InboxProcessor(store: store, provider: PageStub()).process(record.id, analysisMode: .deep,
        analysisProgress: { if $0.completedChunks > 0 { cancellation.cancel() } }, cancellation: cancellation)
    let previous = try #require(await store.analysisRun(record.id))
    #expect(previous.status == .cancelled); #expect(previous.coverage.analyzedPages.count > 0)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: root)
    try await InboxProcessor(store: reopened, provider: PageStub()).process(record.id, analysisMode: .deep)
    let resumed = try #require(await reopened.analysisRun(record.id))
    #expect(resumed.id == previous.id); #expect(resumed.status == .completed)
    #expect(resumed.requestCount == resumed.chunks.count)
    #expect(resumed.coverage.analyzedPages.count == 6)
    await reopened.close()
}
@Test func tinyBudgetRejectsRatherThanTruncates() async throws {
    await #expect(throws: AnalysisError.self) {
        try await AnalysisChunkPlanner.plan(pages: source(1).pages, selected: [1], budget: .init(contextTokens: 100)) { _ in 100 }
    }
}

@Test func consolidationDeduplicatesEquivalentValuesButKeepsInferencesOutOfFiling() {
    let pages: [SourceTextPage] = [.init(number: 1, text: "Example Market. Date 2026-07-02. USD 42.75."), .init(number: 2, text: "Example Market. Date 2026-08-02.")]
    var chunk = AnalysisChunk(index: 0, slices: pages.map { .init(page: $0.number, start: 0, count: $0.text.count) }, promptTokens: 80)
    chunk.status = .completed
    chunk.result = .init(identified: true, filename: "A freely chosen description.pdf", summary: "Example record.", findings: [
        .init(field: "merchant", value: "Example Market", page: 1, excerpt: "Example Market"),
        .init(field: "merchant", value: "example   market", page: 2, excerpt: "Example Market"),
        .init(field: "documentDate", value: "2026-07-02", page: 1, excerpt: "Date 2026-07-02"),
        .init(field: "documentDate", value: "2026-08-02", page: 2, excerpt: "Date 2026-08-02"),
        .init(field: "amount", value: "42.75", page: 1, excerpt: "USD 42.75", disposition: .inferred)])
    var run = AnalysisRun(documentID: UUID(), mode: .deep, sourceSHA256: "hash", extractionArtifact: "extraction", extractionSHA256: "derived", policyVersion: "test", provider: "test", budget: .init(), extraction: .init(pages: pages), selectedPages: [1,2], chunks: [chunk])
    AnalysisConsolidation.consolidate(&run, pages: pages)
    #expect(run.conflicts.count == 1); #expect(run.conflicts.first?.field == "documentdate")
    #expect(run.filing?.documentDate == nil); #expect(run.filing?.amount == nil)
    #expect(run.filing?.merchant == "Example Market")
}

@Test func syntheticMissingPageFixtureRetainsGenuineBlankPage() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    let url = root.appendingPathComponent("TestFixtures/Analysis/Generated/missing-extraction.pdf")
    let hash = try LocalLibraryStore.checksum(of: url)
    let result = try await PDFTextExtractor.extract(from: url)
    #expect(result.pages.count == 3); #expect(result.pages[1].status == .blank)
    #expect(try LocalLibraryStore.checksum(of: url) == hash)
}

@Test func notebookCatalogIdentityAndRevisionGateCheckpointReuse() async throws {
    let extraction = source(3), provider = PageStub(), id = UUID(), revision = UUID()
    let choices = [NotebookChoice(id: UUID(), name: "Fictional Reference")]
    let analyzer = LongDocumentAnalyzer(provider: provider)
    let first = try await analyzer.analyze(extraction: extraction, documentID: id, sourceSHA256: "source", extractionArtifact: "extraction.json", extractionSHA256: "text", notebooks: choices, notebookCatalogRevision: revision)
    let same = try await analyzer.analyze(extraction: extraction, documentID: id, sourceSHA256: "source", extractionArtifact: "extraction.json", extractionSHA256: "text", resume: first, notebooks: choices, notebookCatalogRevision: revision)
    #expect(same.id == first.id && same.requestCount == first.requestCount)
    let changed = try await analyzer.analyze(extraction: extraction, documentID: id, sourceSHA256: "source", extractionArtifact: "extraction.json", extractionSHA256: "text", resume: same, notebooks: choices, notebookCatalogRevision: UUID())
    #expect(changed.id != first.id && changed.notebookCatalog == choices)
    var legacy = first; legacy.notebookCatalog = nil; legacy.notebookCatalogRevision = nil
    let fresh = try await analyzer.analyze(extraction: extraction, documentID: id, sourceSHA256: "source", extractionArtifact: "extraction.json", extractionSHA256: "text", resume: legacy, notebooks: choices, notebookCatalogRevision: revision)
    #expect(fresh.id != legacy.id)
}

@Test func productionDeepAnalysisWithPollingRetainsRecoverableState() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("ProductionAnalysis-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("library")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store = try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("device"))
    let pdf = try makePDF(["Synthetic bill page one. Amount due 42 dollars.","Synthetic bill page two. Billing details."])
    defer { try? FileManager.default.removeItem(at:pdf) }
    let record = try await store.importPDF(from:pdf)
    let polling = Task { for _ in 0..<30 { #expect(try await !store.reloadSynchronizedChanges()); try await Task.sleep(for:.milliseconds(5)) } }
    do { try await InboxProcessor(store:store,provider:PageStub()).process(record.id,analysisMode:.deep) }
    catch { Issue.record("Underlying processing error: \(String(reflecting:error))") }
    try await polling.value
    let result = try await store.document(record.id)
    #expect(result.status != .processing)
    #expect(try await store.analysisRun(record.id)?.coverage.analyzedPages == [1,2])
    #expect(try LocalLibraryStore.checksum(of:await store.documentURL(record.id)) == record.sha256)
    await store.close()
}

@Test func productionCheckpointWriteFailureDoesNotCreateConflictOrStrandProcessing() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("ProductionFailure-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("library")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store = try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("device"))
    let pdf = try makePDF(["Synthetic first page of a bill.","Synthetic second page of a bill."])
    defer { try? FileManager.default.removeItem(at:pdf) }
    let record = try await store.importPDF(from:pdf)
    var draft = record.editableFields; draft.summary = "Manual draft must survive"
    try await store.saveDraft(record.id,draft:draft)
    let savedDraft = try await store.document(record.id).reviewDraft
    do {
        try await InboxProcessor(store:store,provider:PageStub(publicationFailureStore:store)).process(record.id,analysisMode:.deep)
        Issue.record("Injected checkpoint publication failure was not reported")
    } catch { #expect((error as NSError).code == NSFileWriteNoPermissionError) }
    let failed = try await store.document(record.id)
    #expect(failed.status == .failed)
    #expect(failed.reviewDraft == savedDraft)
    #expect(try await store.extractedText(record.id)?.pages.count == 2)
    #expect(try await !store.reloadSynchronizedChanges())
    #expect(try LocalLibraryStore.checksum(of:await store.documentURL(record.id)) == record.sha256)
    await store.close()
    let reopened = try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("device"))
    #expect(try await reopened.document(record.id).status == .failed)
    try await InboxProcessor(store:reopened,provider:PageStub()).process(record.id,analysisMode:.deep)
    #expect(try await reopened.document(record.id).status == .awaitingReview)
    #expect(try await reopened.document(record.id).reviewDraft == savedDraft)
    #expect(try await reopened.analysisRun(record.id)?.coverage.analyzedPages == [1,2])
    await reopened.close()
}
