import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private enum WarningTestInterruption:Error { case stop }
private func warningStore(_ base:URL,fault:(@Sendable(SaveCheckpoint)throws->Void)? = nil) async throws -> LocalLibraryStore {
    let root = base.appendingPathComponent("library")
    if !FileManager.default.fileExists(atPath:root.path) { try LibraryStorageService.create(at:root,kind:.sharedProduction) }
    return try await LocalLibraryStore.open(at:root,fault:fault,localState:base.appendingPathComponent("device"))
}
@Test func completedTransactionsDoNotWarnButInvalidAndIncompleteTransactionsRemainVisible() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("WarningTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let store = try await warningStore(base)
    let note = try await store.createNote(title:"Synthetic saved note",text:"Preserved original")
    let saved = try await store.approve(note.id,fields:note.editableFields,expectedRevision:note.revision.id)
    let identity = try await store.snapshot().libraryID
    let transactions = base.appendingPathComponent("device/work/\(identity)/transactions")
    let transaction = try #require(FileManager.default.contentsOfDirectory(at:transactions,includingPropertiesForKeys:nil).first)
    let before = try LibraryBackupService.inventory(store.root)
    await store.close()
    let reopened = try await warningStore(base)
    #expect(try await reopened.snapshot().warnings.isEmpty)
    #expect(FileManager.default.fileExists(atPath:transaction.path))
    #expect(try await reopened.document(saved.id).revision.id == saved.revision.id)
    #expect(try LibraryBackupService.inventory(reopened.root) == before)
    await reopened.close()
    try Data("invalid completion marker".utf8).write(to:transaction.appendingPathComponent("publication-complete.json"),options:.atomic)
    let invalid = try await warningStore(base)
    #expect(try await invalid.snapshot().warnings.contains { $0.contains("transaction") && ($0.contains("review") || $0.contains("verified")) })
    #expect(try await invalid.noteContent(saved.id).text == "Preserved original")
    #expect(try LibraryBackupService.inventory(invalid.root) == before)
    await invalid.close()
    let other = base.appendingPathComponent("incomplete")
    let fault:@Sendable(SaveCheckpoint)throws->Void = { if case .beforePublication = $0 { throw WarningTestInterruption.stop } }
    let interrupted = try await warningStore(other,fault:fault)
    let pending = try await interrupted.createNote(title:"Unfinished",text:"Retained unfinished original")
    do { _ = try await interrupted.approve(pending.id,fields:pending.editableFields,expectedRevision:pending.revision.id); Issue.record("Expected interruption") } catch WarningTestInterruption.stop { }
    await interrupted.close()
    let unrecovered = try await warningStore(other,fault:fault)
    #expect(try await unrecovered.snapshot().warnings.contains { $0.contains("Unfinished local save transaction") })
    #expect(try await unrecovered.document(pending.id).status != .approved)
    #expect(try await unrecovered.noteContent(pending.id).text == "Retained unfinished original")
    await unrecovered.close()
}
@Test func notebookMoveSelectionRejectsForeignStaleAndPendingRecordsAndPreservesOriginals() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("NotebookMove-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let store = try await warningStore(base), notebook = try await store.createNotebook(name:"Target")
    var saved:[DocumentMetadata] = []
    for index in 1...2 {
        let note = try await store.createNote(title:"Synthetic \(index)",text:"Unchanged original \(index)")
        saved.append(try await store.approve(note.id,fields:note.editableFields,expectedRevision:note.revision.id))
    }
    let snapshot = try await store.snapshot()
    let request = NotebookDocumentMove(libraryID:snapshot.libraryID,items:saved.map { .init(id:$0.id,revision:$0.revision.id) })
    let decoded = try NotebookDocumentMove.decode(request.encode())
    #expect(decoded.isValid(libraryID:snapshot.libraryID,documents:snapshot.documents))
    #expect(!decoded.isValid(libraryID:UUID(),documents:snapshot.documents))
    var pending = saved[0]; pending.status = .awaitingReview
    #expect(!decoded.isValid(libraryID:snapshot.libraryID,documents:[pending,saved[1]]))
    let duplicate = NotebookDocumentMove(libraryID:snapshot.libraryID,items:[request.items[0],request.items[0]])
    #expect(throws:NotebookError.self) { try NotebookDocumentMove.decode(duplicate.encode()) }
    for item in request.items {
        let old = try await store.documentURL(item.id), hash = try LocalLibraryStore.checksum(of:old)
        try await store.moveApprovedDocument(item.id,to:notebook.id,expectedRevision:item.revision)
        #expect(try await store.documentURL(item.id) == old)
        #expect(try LocalLibraryStore.checksum(of:old) == hash)
        #expect(try await store.document(item.id).approved?.notebookID == notebook.id)
    }
    #expect(try await !request.isValid(libraryID:snapshot.libraryID,documents:store.snapshot().documents))
    do { try await store.moveApprovedDocument(saved[0].id,to:nil,expectedRevision:saved[0].revision.id); Issue.record("Stale move allowed") } catch LibraryError.staleRevision { }
    await store.close()
}
