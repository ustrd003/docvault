import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private struct LibraryFixture {
    let base: URL
    var root: URL { base.appendingPathComponent("library") }
    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }
    func source(_ text: String = "Fictional bill for June 2026", folder: String = "source") throws -> URL {
        let directory = base.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Scan_0001.pdf")
        let generated = try makePDF([text])
        defer { try? FileManager.default.removeItem(at: generated) }
        try FileManager.default.copyItem(at: generated, to: url)
        return url
    }
    func remove() { try? FileManager.default.removeItem(at: base) }
}

private struct TestProvider: LocalAIProvider {
    enum Mode: Sendable { case success, unavailable, failure, badEvidence }
    let mode: Mode
    func readiness() async -> ModelReadiness { .init(isAvailable: mode != .unavailable, message: "Synthetic test provider") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { await analyze(.init(text: "", allowedNotebooks: [])) }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport {
        let ready = await readiness()
        if mode == .unavailable { return .init(readiness: ready, outcome: "Unavailable") }
        if mode == .failure { return .init(readiness: ready, outcome: "Synthetic failure") }
        let value = MetadataSuggestion(filename: "An AI chosen descriptive title.pdf", documentType: "Bill", billingPeriod: "2026-06",
            notebook: "Bills 2026", tags: ["Utilities"], summary: "Fictional bill.",
            billingPeriodEvidence: mode == .badEvidence ? "Unsupported invented excerpt" : "June 2026")
        return .init(readiness: ready, suggestion: value, durationSeconds: 0.01, outcome: "Synthetic response")
    }
}

@Test func inboxPersistsDraftAndOriginalFilenameAcrossRestart() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let original = try Data(contentsOf: source)
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let imported = try await store.importPDF(from: source)
    #expect(imported.status == .readyForAnalysis)
    #expect(imported.originalFilename == "Scan_0001.pdf")
    try await store.saveDraft(imported.id, draft: .init(filename: "My edited filing name.pdf", title: "Human title"))
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    let restored = try await reopened.document(imported.id)
    #expect(restored.id == imported.id && restored.reviewDraft?.title == "Human title")
    #expect(try Data(contentsOf: await reopened.documentURL(imported.id)) == original)
    #expect(try Data(contentsOf: source) == original)
    await reopened.close()
}

@Test func exactDuplicatesRequireChoiceAndDifferentFilesKeepSameName() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let other = try fixture.source("A different fictional statement", folder: "other")
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let first = try await store.importPDF(from: source)
    do {
        _ = try await store.importPDF(from: source)
        Issue.record("Expected duplicate choice")
    } catch LibraryError.duplicate(let matches) { #expect(matches.count == 1 && matches[0].id == first.id) }
    #expect(try await store.snapshot().documents.count == 1)
    let retained = try await store.importPDF(from: source, retainDuplicate: true)
    let different = try await store.importPDF(from: other)
    #expect(retained.id != first.id && retained.sha256 == first.sha256)
    #expect(different.sha256 != first.sha256 && different.originalFilename == first.originalFilename)
    #expect(try await store.snapshot().documents.count == 3)
    await store.close()
}

@Test func manualFilingWithoutAIUsesSafeNameAndReopensSavedBytes() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let before = try Data(contentsOf: source)
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    try await InboxProcessor(store: store, provider: TestProvider(mode: .unavailable)).process(record.id)
    let review = try await store.document(record.id)
    #expect(review.status == .awaitingReview && review.suggested == nil)
    let approved = try await store.approve(record.id, fields: .init(filename: "../../An appropriate: title.pdf", title: "Reviewed title"), expectedRevision: review.revision.id)
    #expect(approved.status == .approved && approved.originalFilename == "Scan_0001.pdf")
    #expect(approved.approved?.filename == "An appropriate- title.pdf")
    #expect(approved.suggested == nil)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    let savedURL = try await reopened.documentURL(record.id)
    #expect(savedURL.path.contains("/documents/"))
    #expect(try Data(contentsOf: savedURL) == before)
    #expect(try Data(contentsOf: source) == before)
    #expect(try await reopened.document(record.id).status == .approved)
    await reopened.close()
}

@Test func failedAIIsRetryableAndReanalysisPreservesHumanDraft() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    try await InboxProcessor(store: store, provider: TestProvider(mode: .failure)).process(record.id)
    #expect(try await store.document(record.id).status == .failed)
    #expect(try await store.document(record.id).aiProvider?.generatedAt == nil)
    try await store.saveDraft(record.id, draft: .init(filename: "Human selected name.pdf", tags: ["Human tag"]))
    try await InboxProcessor(store: store, provider: TestProvider(mode: .success)).process(record.id)
    var review = try await store.document(record.id)
    #expect(review.status == .awaitingReview)
    #expect(review.reviewDraft?.filename == "Human selected name.pdf")
    #expect(review.suggested?.filename == "An AI chosen descriptive title.pdf")
    #expect(try await store.extractedText(record.id)?.text.contains("June 2026") == true)
    let approved = try await store.approve(record.id, fields: review.reviewDraft!, expectedRevision: review.revision.id)
    #expect(approved.suggested?.tags == ["Utilities"] && approved.approved?.tags == ["Human tag"])
    #expect(approved.suggested?.filename != approved.approved?.filename)
    review = try await store.document(record.id)
    #expect(review.status == .approved)
    await store.close()
}

@Test func interruptedProcessingReturnsToRetryableInbox() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    _ = try await store.beginProcessing(record.id)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.document(record.id).status == .readyForAnalysis)
    try await InboxProcessor(store: reopened, provider: TestProvider(mode: .success)).process(record.id)
    #expect(try await reopened.document(record.id).status == .awaitingReview)
    await reopened.close()
}

private enum SimulatedCrash: Error { case interruption }

@Test(arguments: [SaveCheckpoint.beforePublication, SaveCheckpoint.afterPublication])
func interruptedApprovedSaveRecoversWithoutPartialPublication(_ checkpoint: SaveCheckpoint) async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root, fault: { point in
        switch (checkpoint, point) {
        case (.beforePublication, .beforePublication), (.afterPublication, .afterPublication): throw SimulatedCrash.interruption
        default: break
        }
    })
    let record = try await store.importPDF(from: source)
    await #expect(throws: SimulatedCrash.self) {
        try await store.approve(record.id, fields: .init(filename: "A reviewed title.pdf"), expectedRevision: record.revision.id)
    }
    if case .beforePublication = checkpoint {
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("documents").path).isEmpty)
    }
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    let saved = try await reopened.document(record.id)
    #expect(saved.status == .approved && saved.approved?.filename == "A reviewed title.pdf")
    #expect(try LocalLibraryStore.checksum(of: await reopened.documentURL(record.id)) == record.sha256)
    #expect(try await reopened.snapshot().documents.count == 1)
    await reopened.close()
}

@Test func incompleteTransactionCannotAppearAsSaved() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    await store.close()
    let incomplete = fixture.root.appendingPathComponent("transactions/" + UUID().uuidString)
    try FileManager.default.createDirectory(at: incomplete, withIntermediateDirectories: true)
    try Data("partial".utf8).write(to: incomplete.appendingPathComponent("partial.pdf"))
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.snapshot().documents.allSatisfy { $0.status != .approved })
    #expect(try await reopened.snapshot().warnings.count == 1)
    #expect(FileManager.default.fileExists(atPath: incomplete.appendingPathComponent("partial.pdf").path))
    let review = try await reopened.document(record.id)
    _ = try await reopened.approve(record.id, fields: .init(filename: "Later review.pdf"), expectedRevision: review.revision.id)
    await reopened.close()
}

@Test func corruptStagingAndExistingDestinationNeverOverwrite() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let before = try Data(contentsOf: source)
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    let destination = fixture.root.appendingPathComponent("documents/" + record.id.uuidString)
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    let sentinel = destination.appendingPathComponent("keep.pdf")
    try Data("do not overwrite".utf8).write(to: sentinel)
    await #expect(throws: LibraryError.destinationExists) {
        try await store.approve(record.id, fields: .init(filename: "keep.pdf"), expectedRevision: record.revision.id)
    }
    #expect(try Data(contentsOf: sentinel) == Data("do not overwrite".utf8))
    let staged = try await store.documentURL(record.id)
    try Data("corrupted".utf8).write(to: staged)
    await #expect(throws: LibraryError.integrityFailure) { try await store.documentURL(record.id) }
    #expect(try Data(contentsOf: source) == before)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.document(record.id).status == .failed)
    #expect(FileManager.default.fileExists(atPath: staged.path))
    await reopened.close()
}

@Test func pathsSymlinksAndConcurrentWritersAreRejected() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let store = try await LocalLibraryStore.open(at: fixture.root)
    for path in ["../escape", "/absolute", "staging/../../escape", "staging//file", "staging/evil\\path", "staging/./file"] {
        await #expect(throws: LibraryError.unsafePath) { try await store.safeURL(path) }
    }
    let symlink = fixture.root.appendingPathComponent("staging/link")
    try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: fixture.base)
    await #expect(throws: LibraryError.unsafePath) { try await store.safeURL("staging/link/escape") }
    await #expect(throws: LibraryError.alreadyOpen) { try await LocalLibraryStore.open(at: fixture.root) }
    await store.close()
}

@Test func futureSchemaIsPreservedAndReportedInsteadOfOverwritten() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    await store.close()
    let metadata = fixture.root.appendingPathComponent("staging/\(record.id.uuidString)/metadata.json")
    let future = Data(#"{"schemaVersion":999,"futureField":"preserve me"}"#.utf8)
    try future.write(to: metadata)
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.snapshot().documents.isEmpty)
    #expect(try await reopened.snapshot().warnings.count == 1)
    #expect(try Data(contentsOf: metadata) == future)
    await reopened.close()
}

@Test func badEvidenceWarnsWithoutBlockingImportReviewOrApproval() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    try await InboxProcessor(store: store, provider: TestProvider(mode: .badEvidence)).process(record.id)
    let review = try await store.document(record.id)
    #expect(review.status == .awaitingReview)
    #expect(review.evidence.first?.validation.match == .unverified)
    _ = try await store.approve(record.id, fields: review.editableFields, expectedRevision: review.revision.id)
    #expect(try await store.document(record.id).status == .approved)
    await store.close()
}

@Test func cancelledDocumentsRemainRecoverableAndRestorable() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    try await store.cancel(record.id)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.document(record.id).status == .cancelled)
    #expect(try LocalLibraryStore.checksum(of: await reopened.documentURL(record.id)) == record.sha256)
    try await reopened.restore(record.id)
    #expect(try await reopened.document(record.id).status == .readyForAnalysis)
    await reopened.close()
}

@Test func sameApprovedFilenamesAreSeparatedByUUIDWithoutOverwrite() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let other = try fixture.source("Different fictional document", folder: "other")
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let first = try await store.importPDF(from: source)
    let second = try await store.importPDF(from: other)
    let fields = FilingMetadata(filename: "A shared descriptive name.pdf")
    _ = try await store.approve(first.id, fields: fields, expectedRevision: first.revision.id)
    _ = try await store.approve(second.id, fields: fields, expectedRevision: second.revision.id)
    let firstURL = try await store.documentURL(first.id)
    let secondURL = try await store.documentURL(second.id)
    #expect(firstURL.lastPathComponent == secondURL.lastPathComponent && firstURL != secondURL)
    #expect(try LocalLibraryStore.checksum(of: firstURL) == first.sha256)
    #expect(try LocalLibraryStore.checksum(of: secondURL) == second.sha256)
    await store.close()
}

@Test func interruptedImportRetainsPartialCopyAndReportsFailure() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    var record = try await store.importPDF(from: source)
    await store.close()
    let staging = fixture.root.appendingPathComponent("staging/" + record.id.uuidString)
    record.status = .pendingImport
    try MetadataCodec.encode(record).write(to: staging.appendingPathComponent("metadata.json"), options: [.atomic])
    try FileManager.default.removeItem(at: staging.appendingPathComponent("original.pdf"))
    let partial = staging.appendingPathComponent("incoming.pdf")
    try Data("partial copied data".utf8).write(to: partial)
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.document(record.id).status == .failed)
    #expect(try Data(contentsOf: partial) == Data("partial copied data".utf8))
    #expect(FileManager.default.fileExists(atPath: source.path))
    await reopened.close()
}

@Test func staleProcessingResultAndApprovalAreRejected() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    let token = try await store.beginProcessing(record.id)
    let newer = try await store.saveExtraction(record.id, extraction: .init(pages: [.init(number: 1, text: "Fictional text")]), token: token)
    let report = DiagnosticReport(readiness: .init(isAvailable: false, message: "Unavailable"), outcome: "Manual")
    await #expect(throws: LibraryError.staleRevision) { try await store.finishProcessing(record.id, report: report, token: token) }
    try await store.finishProcessing(record.id, report: report, token: newer)
    await #expect(throws: LibraryError.staleRevision) {
        try await store.approve(record.id, fields: .init(filename: "Name.pdf"), expectedRevision: record.revision.id)
    }
    await store.close()
}

@Test func checksumMatchesPublishedSHA256Vector() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("abc".utf8).write(to: url)
    #expect(try LocalLibraryStore.checksum(of: url) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}

@Test func evidenceVerificationIsRecomputedAndCorruptDerivedTextIsNotTrusted() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    try await InboxProcessor(store: store, provider: TestProvider(mode: .success)).process(record.id)
    #expect(try await store.document(record.id).evidence.first?.validation.isSourceMatched == true)
    let artifactPath = try #require(await store.document(record.id).extractedTextPath)
    await store.close()
    let extracted = fixture.root.appendingPathComponent("staging/\(record.id.uuidString)/\(artifactPath)")
    try Data(#"{"pages":[{"number":1,"text":"Tampered derived text"}]}"#.utf8).write(to: extracted)
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    let recovered = try await reopened.document(record.id)
    #expect(recovered.evidence.first?.validation.isSourceMatched == false)
    #expect(!recovered.reviewWarnings.isEmpty)
    // Corrupt derived text does not make the intact original inaccessible.
    #expect(try LocalLibraryStore.checksum(of: await reopened.documentURL(record.id)) == record.sha256)
    await reopened.close()
}

@Test func unrelatedFoldersAreNeverAdoptedAsTestLibraries() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: true)
    let sentinel = fixture.root.appendingPathComponent("unrelated.txt")
    try Data("preserve unrelated data".utf8).write(to: sentinel)
    await #expect(throws: LibraryError.unsuitableRoot) { try await LocalLibraryStore.open(at: fixture.root) }
    #expect(try Data(contentsOf: sentinel) == Data("preserve unrelated data".utf8))
    #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("library.json").path))
}

@Test func awaitingReviewRestoresExtractedTextSuggestionsEvidenceAndHumanDraft() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let record = try await store.importPDF(from: source)
    try await InboxProcessor(store: store, provider: TestProvider(mode: .success)).process(record.id)
    try await store.saveDraft(record.id, draft: .init(filename: "Human review in progress.pdf", merchant: "Fictional organization"))
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    let restored = try await reopened.document(record.id)
    #expect(restored.status == .awaitingReview && restored.approved == nil)
    #expect(restored.suggested?.filename == "An AI chosen descriptive title.pdf")
    #expect(restored.reviewDraft?.filename == "Human review in progress.pdf")
    #expect(restored.evidence.first?.validation.isSourceMatched == true)
    #expect(try await reopened.extractedText(record.id)?.text.contains("June 2026") == true)
    await reopened.close()
}

@Test func corruptApprovalTransactionCannotBePublishedDuringRecovery() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let source = try fixture.source()
    let store = try await LocalLibraryStore.open(at: fixture.root, fault: { checkpoint in
        if case .beforePublication = checkpoint { throw SimulatedCrash.interruption }
    })
    let record = try await store.importPDF(from: source)
    await #expect(throws: SimulatedCrash.self) {
        try await store.approve(record.id, fields: .init(filename: "Reviewed synthetic title.pdf"), expectedRevision: record.revision.id)
    }
    await store.close()
    let transactions = fixture.root.appendingPathComponent("transactions")
    let transaction = try #require(FileManager.default.contentsOfDirectory(at: transactions, includingPropertiesForKeys: nil).first)
    let damagedCopy = transaction.appendingPathComponent("Reviewed synthetic title.pdf")
    try Data("partial or corrupt".utf8).write(to: damagedCopy)
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.document(record.id).status != .approved)
    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("documents").path).isEmpty)
    #expect(FileManager.default.fileExists(atPath: damagedCopy.path))
    #expect(try await reopened.snapshot().warnings.count == 1)
    await reopened.close()
}

@Test func workspaceReadsExistingNotebookCatalogWithoutReplacingIt() async throws {
    let fixture = try LibraryFixture(); defer { fixture.remove() }
    let first = try await LocalLibraryStore.open(at: fixture.root)
    await first.close()
    // Recreate a pre-Increment-2 library: no portable catalog has been published yet.
    try FileManager.default.removeItem(at: fixture.root.appendingPathComponent("notebooks.json"))
    let marker = fixture.root.appendingPathComponent("library.json")
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: marker)) as? [String: Any])
    let customID = UUID()
    json["notebooks"] = [["id": customID.uuidString, "name": "Fictional existing notebook"]]
    let before = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
    try before.write(to: marker)
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    let catalog = try await reopened.snapshot().notebooks
    #expect(catalog == [.init(id: customID, name: "Fictional existing notebook")])
    #expect(try Data(contentsOf: marker) == before)
    await reopened.close()
}
