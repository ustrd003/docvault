import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func hierarchyMovesPreventCyclesOrphansAndCascadeDeletion() throws {
    var catalog = NotebookCatalog()
    let home = try catalog.createGroup(name: "Household"), bills = try catalog.createGroup(name: "Bills", parent: home.id)
    let book = try catalog.create(name: "Utilities", parentGroupID: bills.id)
    let original = catalog
    #expect(throws: NotebookError.circularGroup) { try catalog.move(home.id, isGroup: true, parent: bills.id) }
    #expect(catalog == original)
    #expect(throws: NotebookError.invalidParent) { try catalog.move(book.id, isGroup: false, parent: UUID()) }
    #expect(throws: NotebookError.groupNotEmpty) { try catalog.deleteEmptyGroup(home.id) }
    #expect(throws: NotebookError.groupNotEmpty) { try catalog.deleteEmptyGroup(bills.id) }
    try catalog.move(book.id, isGroup: false, parent: nil)
    try catalog.move(bills.id, isGroup: true, parent: nil)
    try catalog.deleteEmptyGroup(home.id)
    #expect(catalog.notebooks.first?.id == book.id && catalog.notebooks.first?.parentGroupID == nil)
    #expect(catalog.groupHistory.contains { $0.id == home.id && $0.deleted })
    try catalog.validate()
    var orphan = catalog; orphan.notebooks[0].parentGroupID = UUID()
    #expect(throws: NotebookError.invalidParent) { try orphan.validate() }
}
@Test func hierarchyOrderingPathsAndClassificationRemainUUIDBased() throws {
    var catalog = NotebookCatalog()
    let personal = try catalog.createGroup(name: "Personal"), work = try catalog.createGroup(name: "Work")
    let first = try catalog.create(name: "Receipts", parentGroupID: personal.id)
    let second = try catalog.create(name: "Receipts", parentGroupID: work.id)
    #expect(catalog.resolve("Receipts") == nil)
    #expect(catalog.resolve("Personal / Receipts") == first.id)
    #expect(catalog.resolve("Work / Receipts") == second.id)
    #expect(catalog.resolve("Work") == nil)
    let prompt = try AppleLocalAIProvider.pagePrompt(slices: [], pages: [], mode: .quick, notebooks: catalog.choices)
    let encoded = String(decoding: try JSONEncoder().encode(catalog.choices.map(\.classificationName)), as: UTF8.self)
    #expect(prompt.contains(encoded))
    let previousContext = catalog.choices, revision = catalog.revision
    try catalog.renameGroup(work.id, name: "Business")
    #expect(catalog.choices != previousContext && catalog.revision != revision)
    #expect(catalog.resolve("Business / Receipts") == second.id)
    try catalog.reorder(work.id, offset: 1)
    #expect(catalog.ordering == .manual && catalog.children(of: nil).first?.id == personal.id)
    catalog.setOrdering(.alphabetical)
    #expect(catalog.children(of: nil).first?.name == "Business")
    let sameNamedRoot = try catalog.create(name: "Business / Receipts")
    let labels = catalog.choices.map(\.classificationName)
    #expect(Set(labels).count == labels.count)
    #expect(catalog.resolve(catalog.choices.first { $0.id == sameNamedRoot.id }!.classificationName) == sameNamedRoot.id)
}
@Test func hierarchyCountsFollowExistingAssignmentRules() throws {
    var catalog = NotebookCatalog()
    let root = try catalog.createGroup(name: "Home"), nested = try catalog.createGroup(name: "Annual", parent: root.id)
    let first = try catalog.create(name: "Bills", parentGroupID: root.id), second = try catalog.create(name: "Policies", parentGroupID: nested.id)
    func document(_ notebook: UUID, status: ProcessingStatus) -> DocumentMetadata {
        var record = DocumentMetadata(originalFilename: "Fictional.pdf", sourceFormat: "pdf", fileSize: 1, sha256: String(repeating: "a", count: 64), importSource: "fictional test")
        record.status = status; record.reviewDraft = .init(filename: "Fictional.pdf", notebookID: notebook)
        if status == .approved { record.approved = record.reviewDraft }
        return record
    }
    let records = [document(first.id, status: .approved), document(second.id, status: .awaitingReview), document(second.id, status: .cancelled)]
    let counts = catalog.groupCounts(notebookCounts: NotebookCatalog.documentCounts(records))
    #expect(counts[root.id] == 2 && counts[nested.id] == 1)
    #expect(catalog.descendantNotebookIDs(of: root.id) == [first.id, second.id])
    #expect(catalog.descendantNotebookIDs(of: nested.id) == [second.id])
}
@Test func hierarchyMigrationPersistenceAndOriginalIntegrity() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let pdf = try makePDF(["Fictional catalog hierarchy integrity test. No personal information."])
    defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: pdf) }
    let initial = try await LocalLibraryStore.open(at: root)
    let notebook = try await initial.createNotebook(name: "Original root notebook")
    let imported = try await initial.importPDF(from: pdf)
    _ = try await initial.approve(imported.id, fields: .init(filename: "Human approved.pdf", notebookID: notebook.id), expectedRevision: imported.revision.id)
    await initial.close()
    let catalogURL = root.appendingPathComponent("notebooks.json")
    var json = try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as! [String: Any]
    json["schemaVersion"] = 1; json.removeValue(forKey: "groups"); json.removeValue(forKey: "groupHistory"); json.removeValue(forKey: "ordering")
    try JSONSerialization.data(withJSONObject: json, options: .sortedKeys).write(to: catalogURL)
    let legacyBytes = try Data(contentsOf: catalogURL), manifest = try Data(contentsOf: root.appendingPathComponent("library.json"))
    struct Failure: Error { }
    await #expect(throws: Failure.self) { try await LocalLibraryStore.open(at: root, fault: nil, notebookFault: { throw Failure() }) }
    #expect(try Data(contentsOf: catalogURL) == legacyBytes)
    let store = try await LocalLibraryStore.open(at: root)
    let migrated = try await store.snapshot()
    #expect(migrated.notebookCatalog.schemaVersion == 2 && migrated.notebookCatalog.notebooks.first?.parentGroupID == nil)
    #expect(migrated.notebookCatalog.notebooks.first?.id == notebook.id)
    let before = try await store.document(imported.id)
    try await store.organizeNotebooks(.createGroup(name: "Household", parent: nil))
    let group = try #require(await store.snapshot().notebookCatalog.groups.first)
    try await store.organizeNotebooks(.move(notebook.id, isGroup: false, parent: group.id, before: nil))
    try await store.organizeNotebooks(.renameGroup(group.id, name: "Home"))
    #expect(try await store.document(imported.id) == before)
    #expect(try Data(contentsOf: await store.documentURL(imported.id)) == Data(contentsOf: pdf))
    #expect(try Data(contentsOf: root.appendingPathComponent("library.json")) == manifest)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: root)
    #expect(try await reopened.snapshot().notebookCatalog.notebooks.first?.parentGroupID == group.id)
    #expect(try await reopened.snapshot().notebooks.first?.classificationName == "Home / Original root notebook")
    await reopened.close()
}
