import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func indexedStartupRetainsOfflineRecordsAndReconcilesOnlyChanges() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), state=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    var store=try await LocalLibraryStore.open(at:root,fault:nil,localState:state)
    let notebook=try await store.createNotebook(name:"Indexed"), draft=try await store.createNote(title:"Cached note",text:"offlinecacheword")
    let note=try await store.approve(draft.id,fields:draft.editableFields,expectedRevision:draft.revision.id)
    try await store.moveApprovedDocument(note.id,to:notebook.id,expectedRevision:note.revision.id)
    try await store.checkpointLocalIndex(); await store.close()
    store=try await LocalLibraryStore.openIndexed(at:root,localState:state)
    #expect(try await store.snapshot().documents.count == 1)
    await #expect(throws:(any Error).self) { _ = try await store.createNote(title:"Blocked provisional write",text:"untouched") }
    _ = try await store.reconcileIndexed()
    #expect(try await store.snapshot().synchronization.writable)
    #expect(try await store.search("offlinecacheword").contains(note.id))
    _ = try await store.reconcileIndexed()
    #expect(try await store.snapshot().synchronization.metadataReads == 0)
    let original=try Data(contentsOf:await store.documentURL(note.id))
    // Synthetic delayed package: no zero-note flash and other local reads remain usable.
    let package=root.appendingPathComponent("documents/\(note.id)"), retained=base.appendingPathComponent("delayed-package")
    try FileManager.default.moveItem(at:package,to:retained)
    _ = try await store.reconcileIndexed()
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try await store.snapshot().synchronization.pending > 0)
    try FileManager.default.moveItem(at:retained,to:package)
    _ = try await store.reconcileIndexed()
    #expect(try Data(contentsOf:await store.documentURL(note.id)) == original)
    let external=try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("other-device"))
    _ = try await external.renameNotebook(notebook.id,name:"Remote renamed")
    await external.close()
    _ = await store.reconcileIndexed()
    #expect(try await store.snapshot().notebooks.first?.name == "Remote renamed")
    await #expect(throws:(any Error).self) { _ = try await store.renameNotebook(notebook.id,name:"Stale writer") }
    _ = await store.reconcileIndexed(adoptForWriting:true)
    _ = try await store.renameNotebook(notebook.id,name:"Explicitly adopted")
    let current=try await store.document(note.id), snapshot=try await store.snapshot()
    _ = try await store.performTrashAction(.moveToTrash,selections:[.init(id:note.id,metadataRevision:current.revision.id,trashRevision:snapshot.trashRevisions[note.id])])
    let trash=try await store.snapshot()
    _ = try await store.performTrashAction(.deletePermanently,selections:[.init(id:note.id,metadataRevision:current.revision.id,trashRevision:trash.trashRevisions[note.id])])
    // Simulate interrupted cache update: old active cache must be overlaid by the local
    // deletion high-water receipt even before any iCloud metadata is read.
    await store.close()
    store=try await LocalLibraryStore.openIndexed(at:root,localState:state)
    #expect(try await store.snapshot().documents.isEmpty)
    #expect(try await store.search("offlinecacheword").isEmpty)
    _ = await store.reconcileIndexed()
    #expect(try await store.snapshot().documents.isEmpty)
    await store.close()
}

@Test func corruptLocalCacheIsRebuildableAndConflictsDoNotEraseValidProjection() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), state=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    var store=try await LocalLibraryStore.open(at:root,fault:nil,localState:state)
    let draft=try await store.createNote(title:"Cache safety",text:"Unchanged original")
    let note=try await store.approve(draft.id,fields:draft.editableFields,expectedRevision:draft.revision.id)
    try await store.checkpointLocalIndex(); await store.close()
    try Data("corrupt SQLite fixture".utf8).write(to:state.appendingPathComponent("cache/search.sqlite"),options:.atomic)
    store=try await LocalLibraryStore.openIndexed(at:root,localState:state)
    _ = await store.reconcileIndexed()
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try await store.snapshot().synchronization.writable)
    #expect(try String(contentsOf:await store.documentURL(note.id),encoding:.utf8) == "Unchanged original")
    try await store.checkpointLocalIndex(); await store.close()
    store=try await LocalLibraryStore.openIndexed(at:root,localState:state)
    let metadata=root.appendingPathComponent("documents/\(note.id)/metadata.json"), bytes=try Data(contentsOf:metadata)
    let path="documents/\(note.id)/metadata.json", revisions=root.appendingPathComponent("revisions")
    var other=try MetadataCodec.decode(bytes); other.approved?.summary="Competing edit"; other.recordRevision()
    for data in [bytes,try MetadataCodec.encode(other)] {
        let receipt=LibraryRevisionCopy(id:UUID(),device:UUID(),path:path,parent:"synthetic-shared-parent",sha256:ProductionLibraryFiles.hash(data),data:data)
        try JSONEncoder().encode(receipt).write(to:revisions.appendingPathComponent("\(receipt.id).json"))
    }
    _ = await store.reconcileIndexed()
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try await store.snapshot().synchronization.writable == false)
    #expect(try await store.snapshot().synchronization.message.contains("Conflicting"))
    await #expect(throws:(any Error).self) { _ = try await store.createNote(title:"Must not write",text:"blocked") }
    #expect(try Data(contentsOf:metadata) == bytes)
    await store.close()
}

@Test func indexedCacheIsBoundToLibraryIdentityAndPath() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let first=base.appendingPathComponent("first"), second=base.appendingPathComponent("second"), device=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:first,kind:.sharedProduction); try LibraryStorageService.create(at:second,kind:.sharedProduction)
    var store=try await LocalLibraryStore.open(at:first,fault:nil,localState:device)
    let draft=try await store.createNote(title:"Only library one",text:"identityboundword")
    let approved=try await store.approve(draft.id,fields:draft.editableFields,expectedRevision:draft.revision.id)
    let bytes=try Data(contentsOf:await store.documentURL(approved.id))
    try await store.checkpointLocalIndex(); await store.close()
    let initialize=try await LocalLibraryStore.open(at:second,fault:nil,localState:base.appendingPathComponent("second-device")); await initialize.close()
    store=try await LocalLibraryStore.openIndexed(at:second,localState:device)
    #expect(try await store.snapshot().documents.isEmpty)
    _ = await store.reconcileIndexed(); await store.close()
    store=try await LocalLibraryStore.openIndexed(at:second,localState:device)
    #expect(try await store.snapshot().documents.isEmpty)
    #expect(try await store.search("identityboundword").isEmpty)
    #expect(try Data(contentsOf:first.appendingPathComponent("documents/\(approved.id)/\(approved.storedFilePath)")) == bytes)
    await store.close()
}

@Test func indexedApprovalPinsDescriptorAndResumesWithoutDuplicates() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let pdf=try makePDF(["Synthetic approval one","Synthetic approval two"])
    defer { try? FileManager.default.removeItem(at:base);try? FileManager.default.removeItem(at:pdf) }
    let root=base.appendingPathComponent("library"),state=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    var store=try await LocalLibraryStore.openIndexed(at:root,localState:state)
    _ = await store.reconcileIndexed()
    let note=try await store.importPDF(from:pdf)
    let fields=note.editableFields
    let marker=root.appendingPathComponent("library.json"),original=try Data(contentsOf:marker)
    var changed=try #require(JSONSerialization.jsonObject(with:original) as? [String:Any])
    changed["externalMarker"]="Different writer"
    let external=try JSONSerialization.data(withJSONObject:changed,options:.sortedKeys)
    try external.write(to:marker,options:.atomic)
    await #expect(throws:(any Error).self) { _ = try await store.approve(note.id,fields:fields,expectedRevision:note.revision.id) }
    #expect(try Data(contentsOf:marker) == external)
    #expect(try await store.document(note.id).approved == nil)
    // Synthetic owner restores exact baseline bytes. No production recovery is performed.
    try original.write(to:marker,options:.atomic)
    let saved=try await store.approve(note.id,fields:fields,expectedRevision:note.revision.id)
    #expect(saved.id == note.id && saved.status == .approved)
    #expect(try Data(contentsOf:await store.documentURL(saved.id)) == Data(contentsOf:pdf))
    #expect(try await store.snapshot().documents.filter { $0.status == .approved }.count == 1)
    await store.close()
    store=try await LocalLibraryStore.openIndexed(at:root,localState:state)
    _ = await store.reconcileIndexed()
    #expect(try await store.document(note.id).status == .approved)
    #expect(try FileManager.default.contentsOfDirectory(at:root.appendingPathComponent("documents"),includingPropertiesForKeys:nil).count == 1)
    await store.close()
}
