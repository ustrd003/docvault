import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private struct NotebookFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("NotebookTests-" + UUID().uuidString)
    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Test func notebookCreateRenameAndEmptyCatalogSurviveRelaunch() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let store = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await store.snapshot().notebooks.isEmpty)
    let created = try await store.createNotebook(name: "家族 / Bill's Papers")
    try await store.renameNotebook(created.id, name: "Café receipts")
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.snapshot().notebooks == [.init(id: created.id, name: "Café receipts")])
    #expect(try await reopened.snapshot().documents.isEmpty)
    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    let catalog = try decoder.decode(NotebookCatalog.self, from: Data(contentsOf: fixture.root.appendingPathComponent("notebooks.json")))
    #expect(catalog.history.map(\.name) == [created.name, "Café receipts"])
    await reopened.close()
}

@Test func legacyNotebookMigrationIsIdempotentAndPreservesUnresolvedAssignments() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let source = try makePDF(["Fictional legacy document"]); defer { try? FileManager.default.removeItem(at: source) }
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let imported = try await store.importPDF(from: source)
    let known = NotebookChoice(id: UUID(), name: "Legacy / 家族")
    let unknown = UUID()
    try await store.saveDraft(imported.id, draft: .init(filename: "My unchanged draft.pdf", notebookID: unknown))
    await store.close()
    let manifest = fixture.root.appendingPathComponent("library.json")
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
    json["notebooks"] = [["id": known.id.uuidString, "name": known.name]]
    let legacy = try JSONSerialization.data(withJSONObject: json); try legacy.write(to: manifest)
    try FileManager.default.removeItem(at: fixture.root.appendingPathComponent("notebooks.json"))
    let metadata = fixture.root.appendingPathComponent("staging/\(imported.id.uuidString)/metadata.json")
    let before = try Data(contentsOf: metadata)
    let migrated = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await migrated.snapshot().notebooks == [known])
    #expect(try await migrated.document(imported.id).reviewDraft?.notebookID == unknown)
    #expect(try Data(contentsOf: metadata) == before && Data(contentsOf: manifest) == legacy)
    let catalogBytes = try Data(contentsOf: fixture.root.appendingPathComponent("notebooks.json"))
    await migrated.close()
    let again = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try Data(contentsOf: fixture.root.appendingPathComponent("notebooks.json")) == catalogBytes)
    #expect(try await LocalLibraryStore.checksum(of: again.documentURL(imported.id)) == imported.sha256)
    await again.close()
}

@Test func approvedMoveUpdatesOnlyNotebookAndRecordsProvenance() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let source = try makePDF(["Fictional notebook move"]); defer { try? FileManager.default.removeItem(at: source) }
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let first = try await store.createNotebook(name: "First"), second = try await store.createNotebook(name: "Second")
    let imported = try await store.importPDF(from: source)
    let draft = FilingMetadata(filename: "Original approved filename.pdf", title: "Retained title", notebookID: first.id, tags: ["Keep"], summary: "Keep summary")
    try await store.saveDraft(imported.id, draft: draft)
    let current = try await store.document(imported.id)
    let approved = try await store.approve(imported.id, fields: draft, expectedRevision: current.revision.id)
    let url = try await store.documentURL(imported.id), bytes = try Data(contentsOf: url)
    try await store.renameNotebook(first.id, name: "First renamed")
    #expect(try await store.document(imported.id) == approved)
    try await store.moveApprovedDocument(imported.id, to: second.id, expectedRevision: approved.revision.id)
    let moved = try await store.document(imported.id)
    var expected = approved.approved; expected?.notebookID = second.id
    #expect(moved.approved == expected && moved.reviewDraft == approved.reviewDraft && moved.storedFilePath == approved.storedFilePath)
    #expect(moved.notebookAssignmentHistory?.last?.from == first.id && moved.notebookAssignmentHistory?.last?.to == second.id)
    #expect(moved.revision.parentID == approved.revision.id)
    #expect(try await store.documentURL(imported.id) == url && Data(contentsOf: url) == bytes)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await reopened.document(imported.id).approved?.notebookID == second.id)
    #expect(try await LocalLibraryStore.checksum(of: reopened.documentURL(imported.id)) == imported.sha256)
    await reopened.close()
}

@Test func failedNotebookPersistencePreservesPreviousNameAndCanRetry() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let initial = try await LocalLibraryStore.open(at: fixture.root)
    let notebook = try await initial.createNotebook(name: "Original")
    await initial.close()
    struct Failure: Error {}
    let failing = try await LocalLibraryStore.open(at: fixture.root, fault: nil, notebookFault: { throw Failure() })
    await #expect(throws: Failure.self) { try await failing.renameNotebook(notebook.id, name: "Not published") }
    await #expect(throws: Failure.self) { try await failing.createNotebook(name: "Not created") }
    #expect(try await failing.snapshot().notebooks == [notebook])
    await failing.close()
    let retry = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await retry.snapshot().notebooks == [notebook])
    try await retry.renameNotebook(notebook.id, name: "Retry succeeded")
    await retry.close()
}

private struct NotebookSuggestionProvider: LocalAIProvider {
    let name: String
    func readiness() async -> ModelReadiness { .init(isAvailable: true, message: "Fictional notebook provider") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { .init(readiness: await readiness(), outcome: "Test") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport {
        // Ensure the actual catalog, not demonstration-only choices, reaches the provider.
        let validContext = input.allowedNotebooks.contains("Fictional Medical") && !input.allowedNotebooks.contains("Bills 2026")
        return .init(readiness: await readiness(), suggestion: .init(filename: "Fictional medical statement.pdf", documentType: "Statement", billingPeriod: nil, notebook: validContext ? name : "Wrong context", tags: [], summary: "Fictional statement", billingPeriodEvidence: nil), outcome: "Test")
    }
}

@Test func realCatalogAIResolutionPreservesManualAssignmentDuringReanalysis() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let source = try makePDF(["Fictional medical statement for December 2026. Health service and payment information for fictional household review."])
    defer { try? FileManager.default.removeItem(at: source) }
    let store = try await LocalLibraryStore.open(at: fixture.root)
    let medical = try await store.createNotebook(name: "Fictional Medical"), manual = try await store.createNotebook(name: "Fictional Household")
    let record = try await store.importPDF(from: source)
    let draft = FilingMetadata(filename: "My human filename.pdf", notebookID: manual.id, tags: ["Keep"])
    try await store.saveDraft(record.id, draft: draft)
    try await InboxProcessor(store: store, provider: NotebookSuggestionProvider(name: medical.name)).process(record.id)
    let analyzed = try await store.document(record.id)
    #expect(analyzed.suggested?.notebookID == medical.id && analyzed.reviewDraft == draft)
    try await InboxProcessor(store: store, provider: NotebookSuggestionProvider(name: "Not a real notebook")).process(record.id)
    let invalid = try await store.document(record.id)
    #expect(invalid.suggested?.notebookID == nil && invalid.reviewDraft == draft)
    #expect(invalid.reviewWarnings.contains { $0.contains("notebook suggestion is unavailable") })
    #expect(try await store.snapshot().notebooks.count == 2)
    #expect(try await LocalLibraryStore.checksum(of: store.documentURL(record.id)) == record.sha256)
    await store.close()
}

@Test func interruptedCatalogMigrationCanRetryWithoutRewritingDocuments() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let initial = try await LocalLibraryStore.open(at: fixture.root); await initial.close()
    let marker = fixture.root.appendingPathComponent("library.json"), before = try Data(contentsOf: marker)
    try FileManager.default.removeItem(at: fixture.root.appendingPathComponent("notebooks.json"))
    struct Failure: Error {}
    await #expect(throws: Failure.self) { try await LocalLibraryStore.open(at: fixture.root, fault: nil, notebookFault: { throw Failure() }) }
    #expect(try Data(contentsOf: marker) == before)
    #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("notebooks.json").path))
    let recovered = try await LocalLibraryStore.open(at: fixture.root)
    #expect(try await recovered.snapshot().notebooks.isEmpty)
    await recovered.close()
}

@Test func failedApprovedMoveAndInvalidTargetsPreserveCanonicalMetadata() async throws {
    let fixture = NotebookFixture(); defer { fixture.remove() }
    let source = try makePDF(["Fictional approved notebook movement safety check"]); defer { try? FileManager.default.removeItem(at: source) }
    let initial = try await LocalLibraryStore.open(at: fixture.root)
    let notebook = try await initial.createNotebook(name: "Destination")
    let imported = try await initial.importPDF(from: source)
    let approved = try await initial.approve(imported.id, fields: .init(filename: "Unchanged original.pdf", tags: ["Keep"]), expectedRevision: imported.revision.id)
    await #expect(throws: NotebookError.missingNotebook) { try await initial.moveApprovedDocument(imported.id, to: UUID(), expectedRevision: approved.revision.id) }
    await #expect(throws: LibraryError.staleRevision) { try await initial.moveApprovedDocument(imported.id, to: notebook.id, expectedRevision: UUID()) }
    await initial.close()
    let metadata = fixture.root.appendingPathComponent("documents/\(imported.id.uuidString)/metadata.json"), before = try Data(contentsOf: fixture.root.appendingPathComponent("documents/\(imported.id.uuidString)/metadata.json"))
    struct Failure: Error {}
    let failed = try await LocalLibraryStore.open(at: fixture.root, fault: { _ in throw Failure() })
    await #expect(throws: Failure.self) { try await failed.moveApprovedDocument(imported.id, to: notebook.id, expectedRevision: approved.revision.id) }
    #expect(try Data(contentsOf: metadata) == before)
    #expect(try await failed.document(imported.id).approved?.notebookID == nil)
    #expect(try await LocalLibraryStore.checksum(of: failed.documentURL(imported.id)) == imported.sha256)
    await failed.close()
}
