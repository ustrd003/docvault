import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func v2LargeLibraryPerformance() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent("DocVaultV2Performance-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), device=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let setup=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    let notebook=try await setup.createNotebook(name:"Synthetic 10000")
    await setup.close()
    let payload=Data("Synthetic performance content".utf8), hash=ProductionLibraryFiles.hash(payload)
    let count=Int(ProcessInfo.processInfo.environment["DOCVAULT_PERFORMANCE_NOTES"] ?? "10000") ?? 10000
    for i in 0..<count {
        var record=DocumentMetadata(originalFilename:"Synthetic \(i).txt",sourceFormat:"txt",fileSize:Int64(payload.count),sha256:hash,importSource:"synthetic performance")
        record.status = .approved; record.storedFilePath="original.txt"
        record.approved = .init(filename:"Synthetic \(i).txt",title:"Synthetic note \(i)",notebookID:notebook.id,tags:[],summary:"benchmarkneedle")
        let bodyID=UUID(), path="notes/\(bodyID).json"
        let body=try JSONSerialization.data(withJSONObject:["schemaVersion":1,"id":bodyID.uuidString,"modifiedAt":"2026-12-12T12:00:00Z","text":"Synthetic performance content"],options:.sortedKeys)
        record.note = .init(id:bodyID,parentID:nil,path:path,sha256:ProductionLibraryFiles.hash(body))
        let folder=root.appendingPathComponent("documents/\(record.id)")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        try FileManager.default.createDirectory(at:folder.appendingPathComponent("notes"),withIntermediateDirectories:false)
        try body.write(to:folder.appendingPathComponent(path))
        try payload.write(to:folder.appendingPathComponent("original.txt")); try MetadataCodec.encode(record).write(to:folder.appendingPathComponent("metadata.json"))
    }
    let coldBegin=Date()
    var store=try await LocalLibraryStore.openIndexed(at:root,localState:device)
    let coldOpen=Date().timeIntervalSince(coldBegin)
    let populationBegin=Date(); _ = await store.reconcileIndexed()
    let population=Date().timeIntervalSince(populationBegin)
    let diagnostic=try await store.snapshot()
    #expect(diagnostic.documents.count == count)
    await store.close()
    let begin=Date()
    store=try await LocalLibraryStore.openIndexed(at:root,localState:device)
    let opened=Date().timeIntervalSince(begin)
    let snapshotBegin=Date(), snapshot=try await store.snapshot(), snapshotSeconds=Date().timeIntervalSince(snapshotBegin)
    let searchBegin=Date(); #expect(try await store.search("benchmarkneedle").count == count)
    let searchSeconds=Date().timeIntervalSince(searchBegin)
    let warmBegin=Date(); #expect(try await store.search("benchmarkneedle").count == count)
    let warmSeconds=Date().timeIntervalSince(warmBegin)
    let filterBegin=Date(); #expect(snapshot.documents.filter { $0.approved?.notebookID == notebook.id }.count == count)
    let filterSeconds=Date().timeIntervalSince(filterBegin)
    let pollBegin=Date(); _ = await store.reconcileIndexed(); let pollSeconds=Date().timeIntervalSince(pollBegin)
    #expect(snapshot.documents.count == count)
    #expect(try await store.snapshot().synchronization.metadataReads == 0)
    let result:[String:Double]=["notes":Double(count),"coldOpenSeconds":coldOpen,"initialBackgroundSeconds":population,"openSeconds":opened,"snapshotSeconds":snapshotSeconds,"firstSearchSeconds":searchSeconds,"warmSearchSeconds":warmSeconds,"notebookFilterSeconds":filterSeconds,"pollSeconds":pollSeconds]
    print("V2_PERFORMANCE_AFTER \(result)")
    let repo=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:repo.appendingPathComponent(".local/v2-performance-after.json"))
    await store.close()
}
