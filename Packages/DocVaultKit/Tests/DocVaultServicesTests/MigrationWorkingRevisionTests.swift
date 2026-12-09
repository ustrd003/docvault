import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func sharedMigrationReimportDoesNotBranchOnReusedWorkingMetadata() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("SharedLibrary"), device=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
    var store=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    try await store.authorizeProductionMigration(destinationLibraryID:store.snapshot().libraryID)
    let notebook=try await store.createNotebook(name:"Synthetic recipes"), mapping=ENEXMigrationMapping(notebookID:notebook.id)
    #expect(try await store.migrateENEX(from:source,mapping:mapping).imported == 1)
    let original=try #require(await store.snapshot().documents.first)
    let originalBytes=try MetadataCodec.encode(original)
    var snapshot=try await store.snapshot()
    _ = try await store.performTrashAction(.moveToTrash,selections:[.init(id:original.id,metadataRevision:original.revision.id,trashRevision:snapshot.trashRevisions[original.id])])
    snapshot=try await store.snapshot()
    _ = try await store.performTrashAction(.deletePermanently,selections:[.init(id:original.id,metadataRevision:original.revision.id,trashRevision:snapshot.trashRevisions[original.id])])
    await store.close()
    store=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    try await store.authorizeProductionMigration(destinationLibraryID:store.snapshot().libraryID)
    let (hash,preview)=try await store.prepareWizardExport(from:source,originalFilename:"recipe.enex")
    let deleted=try #require(await store.deletedMigrationNotes(hash:hash,notes:preview.notes).first)
    var decision=ENEXMigrationDecisions(); decision.deletedNotes=[deleted.id:.init(deleted)]
    // Model remnants from the previous binary: two valid UUIDs at the reused
    // staging path, both published from a missing physical file. No production data.
    let choice=try #require(decision.deletedNotes?[deleted.id])
    var object=try #require(JSONSerialization.jsonObject(with:originalBytes) as? [String:Any])
    object["id"]=choice.replacementID.uuidString
    var candidate=try MetadataCodec.decode(JSONSerialization.data(withJSONObject:object)); candidate.recordRevision()
    let candidateBytes=try MetadataCodec.encode(candidate), workPath="migrations/\(hash)/work/1/metadata.json"
    let revisions=root.appendingPathComponent("revisions")
    var retained:[URL:Data]=[:]
    for bytes in [originalBytes,candidateBytes] {
        let receipt=LibraryRevisionCopy(id:UUID(),device:UUID(),path:workPath,parent:"missing",sha256:ProductionLibraryFiles.hash(bytes),data:bytes)
        let url=revisions.appendingPathComponent("\(receipt.id).json"), encoded=try JSONEncoder().encode(receipt)
        try encoded.write(to:url); retained[url]=encoded
    }
    let checkpointURL=root.appendingPathComponent("migrations/\(hash)/checkpoint.json")
    var checkpoint=try #require(JSONSerialization.jsonObject(with:Data(contentsOf:checkpointURL)) as? [String:Any])
    var entries=try #require(checkpoint["entries"] as? [[String:Any]])
    entries[0]["id"]=candidate.id.uuidString; entries[0]["record"]=try JSONSerialization.jsonObject(with:candidateBytes); entries[0]["state"]="failed"
    checkpoint["entries"]=entries
    try JSONSerialization.data(withJSONObject:checkpoint).write(to:checkpointURL,options:.atomic)
    let tombstone=try Data(contentsOf:root.appendingPathComponent("trash-state.json"))
    await store.close()
    store=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    try await store.authorizeProductionMigration(destinationLibraryID:store.snapshot().libraryID)
    let result=try await store.resumeENEXMigration(exportSHA256:hash,decisions:decision)
    #expect(result.imported == 1 && result.failed == 0 && result.skipped == 0)
    #expect(try await store.document(candidate.id).revision == candidate.revision)
    #expect(try await store.search("recipe").contains(candidate.id))
    #expect(try Data(contentsOf:root.appendingPathComponent("trash-state.json")) == tombstone)
    for (url,bytes) in retained { #expect(try Data(contentsOf:url) == bytes) }
    for (index,resource) in (candidate.migration?.resources ?? []).enumerated() {
        #expect(try LocalLibraryStore.checksum(of:await store.attachmentURL(candidate.id,index:index)) == resource.file?.sha256)
    }
    // Reuse work again on the same live store, and interrupt before publication.
    snapshot=try await store.snapshot()
    _ = try await store.performTrashAction(.moveToTrash,selections:[.init(id:candidate.id,metadataRevision:candidate.revision.id,trashRevision:snapshot.trashRevisions[candidate.id])])
    snapshot=try await store.snapshot()
    _ = try await store.performTrashAction(.deletePermanently,selections:[.init(id:candidate.id,metadataRevision:candidate.revision.id,trashRevision:snapshot.trashRevisions[candidate.id])])
    let next=try #require(await store.deletedMigrationNotes(hash:hash,notes:preview.notes).first)
    decision.deletedNotes=[next.id:.init(next)]
    let interrupted=try await store.migrateENEX(from:source,mapping:mapping,decisions:decision,fault:{ if case .beforePublication = $0 { throw WorkingRevisionStop.interrupted } })
    #expect(interrupted.failed == 1)
    #expect(try await store.resumeENEXMigration(exportSHA256:hash,decisions:decision).imported == 1)
    #expect(try await store.resumeENEXMigration(exportSHA256:hash).alreadyImported == 1)
    #expect(try await store.snapshot().documents.count == 1)
    await store.close()
}

private enum WorkingRevisionStop:Error { case interrupted }

@Test func migrationWorkingReceiptsStillRejectSameDocumentBranchesAndInvalidBindings() throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), revisions=root.appendingPathComponent("revisions")
    try FileManager.default.createDirectory(at:revisions,withIntermediateDirectories:true)
    let hash=String(repeating:"a",count:64), content=String(repeating:"b",count:64), fingerprint=String(repeating:"c",count:64)
    let path="migrations/\(hash)/work/1/metadata.json"
    var record=DocumentMetadata(originalFilename:"Synthetic.enex",sourceFormat:"enml",fileSize:10,sha256:content,importSource:"Evernote ENEX migration")
    record.status = .approved; record.storedFilePath="content.enml"; record.approved = .init(filename:"content.enml",title:"Synthetic")
    record.migration = .init(exportSHA256:hash,archivePath:"migrations/\(hash)/source.enex",noteOrdinal:1,fingerprint:fingerprint,kind:.richNote,sourceCreated:"",sourceUpdated:"",sourceTags:[],sourceAttributes:[:],resources:[],files:[.init(path:"content.enml",sha256:content,bytes:10),.init(path:"source-note.xml",sha256:fingerprint,bytes:20)],potentialDuplicateIDs:[])
    func receipt(_ value:DocumentMetadata,parent:String="missing",path receiptPath:String?=nil) throws -> URL {
        let data=try MetadataCodec.encode(value), entry=LibraryRevisionCopy(id:UUID(),device:UUID(),path:receiptPath ?? path,parent:parent,sha256:ProductionLibraryFiles.hash(data),data:data)
        let url=revisions.appendingPathComponent("\(entry.id).json"); try JSONEncoder().encode(entry).write(to:url); return url
    }
    _ = try receipt(record)
    let files=try ProductionLibraryFiles(root:root,localState:base.appendingPathComponent("device"))
    try files.checkConflicts()
    var conflicting=record; conflicting.approved?.summary="Conflicting proposal"; conflicting.recordRevision()
    let conflictingURL=try receipt(conflicting)
    #expect(throws:(any Error).self) { try files.checkConflicts() }
    #expect(FileManager.default.fileExists(atPath:conflictingURL.path))
    try FileManager.default.removeItem(at:conflictingURL)
    let invalidURL=try receipt(record,path:"migrations/\(String(repeating:"d",count:64))/work/1/metadata.json")
    #expect(throws:(any Error).self) { try files.checkConflicts() }
    #expect(FileManager.default.fileExists(atPath:invalidURL.path))
    try FileManager.default.removeItem(at:invalidURL)
    // Authoritative document branches remain protected alongside legacy work receipts.
    let authoritative="documents/\(record.id)/metadata.json"
    _ = try receipt(record,parent:"shared-parent",path:authoritative)
    _ = try receipt(conflicting,parent:"shared-parent",path:authoritative)
    #expect(throws:(any Error).self) { try files.checkConflicts() }
}
