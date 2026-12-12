import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func sharedBulkReimportSnapshotAgreesWithReportWithoutExternalChangeEvent() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), device=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let fixture=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
    let original=try String(contentsOf:fixture,encoding:.utf8)
    let start=try #require(original.range(of:"<note>")), end=try #require(original.range(of:"</note>"))
    let note=String(original[start.lowerBound..<end.upperBound])
    let source=base.appendingPathComponent("synthetic-three-notes.enex")
    let bytes=Data(("<en-export>" + (1...3).map { note.replacingOccurrences(of:"Synthetic Garden Soup",with:"Synthetic recipe \($0)") }.joined() + "</en-export>").utf8)
    try bytes.write(to:source)
    var store=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    try await store.authorizeProductionMigration(destinationLibraryID:store.snapshot().libraryID)
    let notebook=try await store.createNotebook(name:"Synthetic bulk"), mapping=ENEXMigrationMapping(notebookID:notebook.id)
    #expect(try await store.migrateENEX(from:source,mapping:mapping).imported == 3)
    for record in try await store.snapshot().documents where record.migration?.noteOrdinal != 1 {
        var snapshot=try await store.snapshot()
        _ = try await store.performTrashAction(.moveToTrash,selections:[.init(id:record.id,metadataRevision:record.revision.id,trashRevision:snapshot.trashRevisions[record.id])])
        snapshot=try await store.snapshot()
        _ = try await store.performTrashAction(.deletePermanently,selections:[.init(id:record.id,metadataRevision:record.revision.id,trashRevision:snapshot.trashRevisions[record.id])])
    }
    let staleDisplay=try await store.snapshot()
    #expect(staleDisplay.documents.count == 1)
    let (hash,preview)=try await store.prepareWizardExport(from:source,originalFilename:source.lastPathComponent)
    let candidates=try await store.deletedMigrationNotes(hash:hash,notes:preview.notes)
    var decisions=ENEXMigrationDecisions(); decisions.deletedNotes=Dictionary(uniqueKeysWithValues:candidates.map { ($0.id,MigrationDeletedDecision($0)) })
    let result=try await store.resumeENEXMigration(exportSHA256:hash,decisions:decisions)
    #expect(result.imported == 2 && result.alreadyImported == 1)
    // Own publications intentionally are not remote changes. UI must explicitly take
    // a fresh snapshot after migration, even though polling returns false.
    #expect(try await store.reloadSynchronizedChanges() == false)
    let refreshed=try await store.snapshot()
    #expect(refreshed.documents.count == 3)
    #expect(NotebookCatalog.documentCounts(refreshed.documents)[notebook.id] == 3)
    #expect(try await store.search("recipe").count == 3)
    let published=try FileManager.default.contentsOfDirectory(at:root.appendingPathComponent("documents"),includingPropertiesForKeys:nil)
    #expect(published.count == 3)
    for record in refreshed.documents {
        #expect(FileManager.default.fileExists(atPath:root.appendingPathComponent("documents/\(record.id)/metadata.json").path))
        _ = try await store.documentURL(record.id)
        for (index,resource) in (record.migration?.resources ?? []).enumerated() {
            #expect(try LocalLibraryStore.checksum(of:await store.attachmentURL(record.id,index:index)) == resource.file?.sha256)
        }
    }
    #expect(try Data(contentsOf:source) == bytes)
    await store.close()
    store=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    #expect(try await store.snapshot().documents.count == 3)
    await store.close()
}
