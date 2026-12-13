import Foundation
import Testing
import CoreGraphics
import DocVaultCore
@testable import DocVaultServices

private var simpleFixture:URL {
    URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
}
private func configure(_ service:ENEXMigrationWizardService,source:URL,notebook:UUID,skip:Bool=false,restore:Bool=false) async throws -> ENEXWizardPlan {
    try await service.addSources([source])
    var plan=await service.currentPlan(); plan.notebooks=[]; plan.exports[0].targetNotebookID=notebook; plan.exports[0].tagPolicy = .preserveDistinctSpellings
    if skip { plan.exports[0].decisions.skipOrdinals=Set(plan.exports[0].preview?.notes.map(\.id) ?? []) }
    if restore {
        let entry=plan.exports[0]
        let choices=try await service.deletedNoteOptions()[entry.id] ?? []
        plan.exports[0].decisions.deletedNotes=Dictionary(uniqueKeysWithValues:choices.filter { $0.state == .trashed }.map { ($0.id,MigrationDeletedDecision($0)) })
    }
    try await service.updateDraft(plan); _ = try await service.review(); try await service.confirm(destinationLibraryID:plan.libraryID)
    return await service.currentPlan()
}
private func selection(_ store:LocalLibraryStore,_ id:UUID) async throws -> DocumentTrashSelection {
    let snapshot=try await store.snapshot(), record=try await store.document(id)
    return .init(id:id,metadataRevision:record.revision.id,trashRevision:snapshot.trashRevisions[id])
}
@Test func simpleImportAllowsIndependentCopiesTrashRestoreAndPermanentReimport() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), state=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.open(at:root,fault:nil,localState:state)
    let first=try await store.createNotebook(name:"First"), second=try await store.createNotebook(name:"Second")
    let sourceBefore=try Data(contentsOf:simpleFixture)
    var ids:[UUID]=[]
    for target in [first.id,first.id,second.id] {
        let service=try await ENEXMigrationWizardService.activeImport(store:store)
        let plan=try await configure(service,source:simpleFixture,notebook:target)
        #expect(plan.simpleImport == true)
        let result=try await service.execute()
        #expect(result.exports[0].counts?.imported == 1 && result.exports[0].counts?.skipped == 0)
        #expect(result.exports[0].notes[0].verifiedAttachments == 1)
        ids.append(result.exports[0].notes[0].documentID)
        await service.close()
    }
    #expect(Set(ids).count == 3)
    #expect(try await store.snapshot().documents.count == 3)
    let original=try await store.document(ids[0])
    #expect(original.createdAt == OriginalNoteDates.parse("20260101T120000Z"))
    #expect(original.modifiedAt == OriginalNoteDates.parse("20260102T120000Z"))
    #expect(original.importedAt > original.createdAt)
    try await store.moveApprovedDocument(original.id,to:second.id,expectedRevision:original.revision.id)
    let moved=try await store.document(original.id)
    #expect(moved.createdAt == original.createdAt && moved.modifiedAt == original.modifiedAt)
    _ = try await store.performTrashAction(.moveToTrash,selections:[selection(store,ids[0])])
    _ = try await store.performTrashAction(.deletePermanently,selections:[selection(store,ids[0])])
    let tombstoneBefore=try Data(contentsOf:root.appendingPathComponent("trash-state.json"))
    let reimport=try await ENEXMigrationWizardService.activeImport(store:store)
    _ = try await configure(reimport,source:simpleFixture,notebook:first.id)
    let again=try await reimport.execute(); let newID=again.exports[0].notes[0].documentID
    #expect(again.exports[0].counts?.imported == 1 && !ids.contains(newID))
    #expect(try Data(contentsOf:root.appendingPathComponent("trash-state.json")) == tombstoneBefore)
    await reimport.close()
    _ = try await store.performTrashAction(.moveToTrash,selections:[selection(store,ids[1])])
    let copy=try await ENEXMigrationWizardService.activeImport(store:store)
    _ = try await configure(copy,source:simpleFixture,notebook:first.id)
    #expect(try await copy.execute().exports[0].counts?.imported == 1)
    #expect(try await store.document(ids[1]).status == .trashed)
    await copy.close()
    let restore=try await ENEXMigrationWizardService.activeImport(store:store)
    _ = try await configure(restore,source:simpleFixture,notebook:second.id,restore:true)
    #expect(try await restore.execute().exports[0].counts?.imported == 1)
    #expect(try await store.document(ids[1]).status == .approved)
    #expect(try await store.document(ids[1]).approved?.notebookID == first.id)
    await restore.close()
    let skip=try await ENEXMigrationWizardService.activeImport(store:store)
    _ = try await configure(skip,source:simpleFixture,notebook:first.id,skip:true)
    #expect(try await skip.execute().exports[0].counts?.skipped == 1)
    await skip.close()
    let snapshot=try await store.snapshot()
    #expect(snapshot.documents.count == 4)
    #expect(try await store.search("recipe").count == 4)
    for record in snapshot.documents {
        #expect(record.migration?.sourceCreated == "20260101T120000Z")
        let attachment=try await store.attachmentURL(record.id,index:0)
        #expect(try LocalLibraryStore.checksum(of:attachment) == record.migration?.resources[0].file?.sha256)
    }
    #expect(try Data(contentsOf:simpleFixture) == sourceBefore)
    // Historical V1 plans keep their original checkpoint namespace and can be
    // adopted internally; opening a legacy plan does not make intentional new copies.
    let legacy=try await ENEXMigrationWizardService.production(store:store,destinationLibraryID:snapshot.libraryID)
    let legacyPlan=try await configure(legacy,source:simpleFixture,notebook:first.id)
    #expect(legacyPlan.simpleImport == nil)
    _ = try await legacy.execute(); await legacy.close()
    let adopted=try await ENEXMigrationWizardService.activeImport(store:store,resume:legacyPlan.id)
    #expect(await adopted.currentPlan().simpleImport == nil)
    #expect(try await adopted.execute().exports[0].counts?.alreadyImported == 1)
    #expect(try await store.snapshot().documents.count == 4)
    await adopted.close()
    #expect(try LibraryStorageService.descriptor(at:root).kind == .sharedProduction)
    await store.close()
}

@Test func simpleImportResumesInternallyWithoutDuplicatingOrRedirectingAndPreservesLegacyData() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("ordinary-test-library")
    var store=try await LocalLibraryStore.open(at:root)
    let notebook=try await store.createNotebook(name:"Resume"), existing=try await store.createNote(title:"Existing draft",text:"Keep my original draft")
    let draftBytes=try Data(contentsOf:await store.documentURL(existing.id))
    let raw=try String(contentsOf:simpleFixture,encoding:.utf8)
    let start=try #require(raw.range(of:"<note>")), end=try #require(raw.range(of:"</note>"))
    let note=String(raw[start.lowerBound..<end.upperBound])
    let source=base.appendingPathComponent("two-notes.enex")
    try ("<en-export>"+note+note.replacingOccurrences(of:"Synthetic Garden Soup",with:"Synthetic Second Recipe")+"</en-export>").write(to:source,atomically:true,encoding:.utf8)
    let service=try await ENEXMigrationWizardService.activeImport(store:store)
    let plan=try await configure(service,source:source,notebook:notebook.id)
    let cancellation=ExtractionCancellation()
    let stopped=try await service.execute(cancelled:{ cancellation.isCancelled },progress:{ if $0.stage == "Importing notes", $0.completed == 1 { cancellation.cancel() } })
    #expect(stopped.exports[0].counts?.cancelled == true)
    #expect(stopped.exports[0].counts?.imported == 1)
    let firstID=try #require(stopped.exports[0].notes.first(where:{$0.status == "imported"})?.documentID)
    await service.close(); await store.close()
    store=try await LocalLibraryStore.open(at:root)
    let resumed=try await ENEXMigrationWizardService.activeImport(store:store,resume:plan.id)
    let result=try await resumed.execute(retryFailed:true)
    #expect((result.exports[0].counts?.imported ?? 0)+(result.exports[0].counts?.alreadyImported ?? 0) == 2)
    #expect(result.exports[0].notes.contains { $0.documentID == firstID })
    #expect(result.exports[0].notes.allSatisfy { $0.status == "imported" && $0.verifiedAttachments == 1 })
    #expect(try await store.snapshot().documents.count == 3)
    #expect(try Data(contentsOf:await store.documentURL(existing.id)) == draftBytes)
    #expect(try await store.document(existing.id).reviewDraft?.title == "Existing draft")
    await resumed.close(); await store.close()
    // Legacy source dates are displayed without rewriting the old portable metadata.
    var legacy=DocumentMetadata(originalFilename:"old.enml",sourceFormat:"enml",fileSize:0,sha256:String(repeating:"a",count:64),importSource:"legacy")
    legacy.migration = .init(exportSHA256:String(repeating:"b",count:64),archivePath:"archive",noteOrdinal:1,fingerprint:"legacy",kind:.richNote,sourceCreated:"20200102T030405Z",sourceUpdated:"20210203T040506Z",sourceTags:[],sourceAttributes:[:],resources:[],files:[],potentialDuplicateIDs:[])
    let bytes=try MetadataCodec.encode(legacy)
    #expect(legacy.contentCreatedAt == OriginalNoteDates.parse("20200102T030405Z"))
    #expect(legacy.contentModifiedAt == OriginalNoteDates.parse("20210203T040506Z"))
    #expect(try MetadataCodec.encode(legacy) == bytes)
    #expect(OriginalNoteDates.parse("20260231T120000Z") == nil)
}

@Test func duplicatePDFsAndNoteTitlesRemainAdvisoryWhileCaptureRetriesAreIdempotent() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let store=try await LocalLibraryStore.open(at:base.appendingPathComponent("library"))
    let first=try await store.createNote(title:"Identical title",text:"Same text")
    let second=try await store.createNote(title:"Identical title",text:"Same text")
    #expect(first.id != second.id && first.originalFilename == second.originalFilename)
    _ = try await store.approve(first.id,fields:first.editableFields,expectedRevision:first.revision.id)
    _ = try await store.approve(second.id,fields:second.editableFields,expectedRevision:second.revision.id)
    let data=NSMutableData(), consumer=try #require(CGDataConsumer(data:data))
    var box=CGRect(x:0,y:0,width:100,height:100)
    let context=try #require(CGContext(consumer:consumer,mediaBox:&box,nil)); context.beginPDFPage(nil); context.endPDFPage(); context.closePDF()
    let source=base.appendingPathComponent("same.pdf"); try (data as Data).write(to:source)
    let a=try await store.importPDF(from:source)
    await #expect(throws:(any Error).self) { _ = try await store.importPDF(from:source) } // advisory is dismissible via retainDuplicate.
    let b=try await store.importPDF(from:source,retainDuplicate:true)
    #expect(a.id != b.id && a.originalFilename == b.originalFilename)
    let hash=try LocalLibraryStore.checksum(of:source), captureID=UUID()
    let captured=try await store.capturePDF(from:source,captureID:captureID,expectedSHA256:hash)
    #expect(try await store.capturePDF(from:source,captureID:captureID,expectedSHA256:hash).id == captured.id)
    #expect(try await store.capturePDF(from:source,captureID:UUID(),expectedSHA256:hash).id != captured.id)
    #expect(try Data(contentsOf:source) == data as Data)
    await store.close()
}

@Test func simpleImportRetainsPublishedNotesWhenIndexingFailsAndRetriesSameIdentities() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), store=try await LocalLibraryStore.open(at:root)
    let notebook=try await store.createNotebook(name:"Index recovery")
    let cache=root.appendingPathComponent("cache"); try FileManager.default.createDirectory(at:cache,withIntermediateDirectories:true)
    try Data("synthetic invalid SQLite cache".utf8).write(to:cache.appendingPathComponent("search.sqlite"))
    let service=try await ENEXMigrationWizardService.activeImport(store:store)
    _ = try await configure(service,source:simpleFixture,notebook:notebook.id)
    let result=try await service.execute()
    #expect(result.status == "needsAttention")
    #expect(result.exports[0].counts?.indexPending == true)
    #expect(result.exports[0].counts?.imported == 1)
    let id=try #require(result.exports[0].notes.first?.documentID)
    #expect(try await store.snapshot().documents.count == 1)
    try await store.synchronizeSearchIndex(rebuild:true)
    let retried=try await service.execute(retryFailed:true)
    #expect(retried.status == "complete")
    #expect(retried.exports[0].counts?.indexPending != true)
    #expect(retried.exports[0].notes[0].documentID == id)
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try await store.search("recipe").contains(id))
    let cancellation=ExtractionCancellation()
    let paused=try await service.execute(cancelled:{ cancellation.isCancelled },progress:{ if $0.stage == "Indexing local search" { cancellation.cancel() } })
    #expect(paused.exports[0].counts?.cancelled == true && paused.exports[0].counts?.indexPending == true)
    #expect(paused.exports[0].notes[0].documentID == id)
    #expect(try await service.execute().status == "complete")
    #expect(try await store.snapshot().documents.count == 1)
    await service.close(); await store.close()
}

@Test func simpleImportUATFixtureCreatesNotebookAndPreservesTagsDatesAndFormatting() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let store=try await LocalLibraryStore.open(at:root)
    let service=try await ENEXMigrationWizardService.activeImport(store:store)
    let source=simpleFixture.deletingLastPathComponent().appendingPathComponent("v2-import-uat.enex")
    let before=try Data(contentsOf:source)
    try await service.addSources([source])
    var draft=await service.currentPlan(); draft.exports[0].tagPolicy = .preserveDistinctSpellings
    let target=try #require(draft.exports[0].targetNotebookID)
    try await service.updateDraft(draft); _ = try await service.review(); try await service.confirm(destinationLibraryID:draft.libraryID)
    let result=try await service.execute()
    #expect(result.exports[0].counts?.imported == 2)
    let snapshot=try await store.snapshot()
    #expect(snapshot.notebooks.contains { $0.id == target })
    #expect(snapshot.notebookCounts[target] == 2)
    #expect(snapshot.tagCatalog.active.count == 3)
    for record in snapshot.documents {
        #expect(record.approved?.notebookID == target)
        #expect(Set(record.approved?.tags ?? []) == ["UAT","Recipe","Package 2"])
        #expect(record.approved?.tagIDs?.compactMap { $0 }.count == 3)
        #expect(record.createdAt == record.migration.flatMap { OriginalNoteDates.parse($0.sourceCreated) })
        #expect(record.modifiedAt == record.migration.flatMap { OriginalNoteDates.parse($0.sourceUpdated) })
        #expect(record.importedAt > record.modifiedAt)
        let preview=try await store.richNotePreview(record.id)
        #expect(preview.html.contains("<table") && preview.images.count == 1)
    }
    #expect(try Data(contentsOf:source) == before)
    await service.close(); await store.close()
}

@Test func simpleImportRetryStartsWithoutCheckpointAndResumesWithoutDuplicates() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), state=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.open(at:root,fault:nil,localState:state)
    let notebook=try await store.createNotebook(name:"Synthetic import")
    let sourceBefore=try Data(contentsOf:simpleFixture)
    let service=try await ENEXMigrationWizardService.activeImport(store:store)
    let plan=try await configure(service,source:simpleFixture,notebook:notebook.id)
    let checkpoint=root.appendingPathComponent("migrations/\(plan.exports[0].sha256)/sessions/\(plan.id)/checkpoint.json")
    #expect(!FileManager.default.fileExists(atPath:checkpoint.path))
    // The real simplified UI always requests retry, including its first execution.
    let first=try await service.execute(retryFailed:true)
    #expect(first.exports[0].error == nil)
    #expect(first.exports[0].counts?.imported == 1)
    #expect(first.exports[0].notes.first?.verifiedAttachments == 1)
    let id=try #require(first.exports[0].notes.first?.documentID)
    await service.close()
    let resumed=try await ENEXMigrationWizardService.activeImport(store:store,resume:plan.id)
    let again=try await resumed.execute(retryFailed:true)
    #expect(again.exports[0].error == nil)
    #expect(again.exports[0].notes.first?.documentID == id)
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try Data(contentsOf:simpleFixture) == sourceBefore)
    await resumed.close()
}
