import Foundation
import Testing
@testable import DocVaultCore

@Test func notebookNamesSupportUnicodeAndDisplayPunctuation() throws {
    var catalog = NotebookCatalog()
    let value = try catalog.create(name: "  Café / 家族: Bill's Papers?  ")
    #expect(value.name == "Café / 家族: Bill's Papers?")
    #expect(catalog.resolve("CAFÉ / 家族: BILL'S PAPERS?") == value.id)
    for name in ["", "  ", "Bad\nName", "Bad\u{0000}Name", String(repeating: "a", count: 101)] {
        #expect(throws: NotebookError.invalidName) { try catalog.create(name: name) }
    }
    #expect(throws: NotebookError.duplicateName) { try catalog.create(name: "cafe\u{301} / 家族: bill's papers?") }
}

@Test func notebookRenamePreservesIdentityAndHistoricalVersions() throws {
    let now = Date(timeIntervalSince1970: 1000)
    var catalog = NotebookCatalog()
    let original = try catalog.create(name: "Original", now: now)
    let catalogRevision = catalog.revision.id
    try catalog.rename(id: original.id, name: "Renamed", now: now.addingTimeInterval(60))
    let renamed = try #require(catalog.notebooks.first)
    #expect(renamed.id == original.id && renamed.createdAt == original.createdAt)
    #expect(renamed.revision.parentID == original.revision.id && renamed.revision.number == 2)
    #expect(catalog.revision.id != catalogRevision && catalog.history.map(\.name) == ["Original", "Renamed"])
    _ = try catalog.create(name: "Other")
    #expect(throws: NotebookError.duplicateName) { try catalog.rename(id: original.id, name: "other") }
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    let decoded = try decoder.decode(NotebookCatalog.self, from: encoder.encode(catalog))
    try decoded.validate()
    #expect(decoded.choices == catalog.choices)
}

@Test func legacyDuplicateNotebookNamesAreNotMergedOrResolvedAmbiguously() throws {
    let a = NotebookChoice(id: UUID(), name: "Bills"), b = NotebookChoice(id: UUID(), name: "bills")
    var catalog = NotebookCatalog(legacy: [a,b]); try catalog.validate()
    #expect(catalog.notebooks.count == 2 && catalog.resolve("Bills") == nil)
    try catalog.rename(id: b.id, name: "Receipts")
    #expect(catalog.resolve("Bills") == a.id && catalog.resolve("Receipts") == b.id)
}

@Test func notebookCountsIncludeSavedAndPendingButExcludeCancelled() {
    let id = UUID()
    func record(_ status: ProcessingStatus) -> DocumentMetadata {
        var d = DocumentMetadata(originalFilename: "Fictional.pdf", sourceFormat: "pdf", fileSize: 1, sha256: String(repeating: "a", count: 64), importSource: "test")
        d.status = status; d.reviewDraft = .init(filename: "Fictional.pdf", notebookID: id)
        if status == .approved { d.approved = d.reviewDraft }
        return d
    }
    #expect(NotebookCatalog.documentCounts([record(.approved),record(.awaitingReview),record(.cancelled)])[id] == 2)
    #expect(NotebookCatalog.documentCounts([]).isEmpty)
}

@Test func unknownAndAmbiguousAIClassificationDoesNotCreateNotebooks() {
    let a = NotebookChoice(id: UUID(), name: "Fictional Health")
    let pages: [SourceTextPage] = [.init(number: 1, text: "Fictional health reference")]
    func run(_ name: String, choices: [NotebookChoice]) -> AnalysisRun {
        let extraction = DocumentExtractionResult(pages: pages)
        var run = AnalysisRun(documentID: UUID(), mode: .quick, sourceSHA256: "a", extractionArtifact: "text.json", extractionSHA256: "b", policyVersion: "test", provider: "test", budget: .init(contextTokens: 4000, instructionTokens: 100, schemaTokens: 100, outputTokens: 100, marginTokens: 100, countingMethod: "test"), extraction: extraction, selectedPages: [1], chunks: [])
        var chunk = AnalysisChunk(index: 0, slices: [.init(page: 1, start: 0, count: pages[0].text.count)], promptTokens: 20)
        chunk.status = .completed; chunk.result = .init(identified: true, filename: "Fictional health reference.pdf", notebook: name, summary: "Fictional reference")
        run.chunks = [chunk]; run.notebookCatalog = choices
        AnalysisConsolidation.consolidate(&run, pages: pages); return run
    }
    #expect(run("fictional health", choices: [a]).filing?.notebookID == a.id)
    #expect(run("Invented", choices: [a]).filing?.notebookID == nil)
    #expect(run("Fictional Health", choices: [a,.init(id: UUID(), name: a.name)]).filing?.notebookID == nil)
    #expect(run(a.name, choices: []).warnings.contains { $0.contains("notebook suggestion is unavailable") })
}
