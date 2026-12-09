import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private enum ReimportStop:Error { case interrupted }
private func deletionSelection(_ store:LocalLibraryStore,_ id:UUID) async throws -> DocumentTrashSelection {
    let record=try await store.document(id), snapshot=try await store.snapshot()
    return .init(id:id,metadataRevision:record.revision.id,trashRevision:snapshot.trashRevisions[id])
}
private var recoveryFixture:URL {
    URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
}
@Test func explicitDeletedMigrationRestoresTrashAndReimportsWithDurableNewIdentity() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent("MigrationTestLibraries/\(UUID())")
    defer { try? FileManager.default.removeItem(at:root) }
    let store=try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let notebook=try await store.createNotebook(name:"Recipes"), mapping=ENEXMigrationMapping(notebookID:notebook.id)
    let sourceBefore=try Data(contentsOf:recoveryFixture)
    _ = try await store.migrateENEX(from:recoveryFixture,mapping:mapping)
    let original=try #require(await store.snapshot().documents.first)
    _ = try await store.performTrashAction(.moveToTrash,selections:[deletionSelection(store,original.id)])
    let hash=try LocalLibraryStore.checksum(of:recoveryFixture)
    let (_,preview)=try await store.prepareWizardExport(from:recoveryFixture,originalFilename:"recipe.enex")
    let blocked=try await store.resumeENEXMigration(exportSHA256:hash)
    #expect(blocked.skipped == 1 && blocked.imported == 0)
    #expect(try await store.wizardNoteResults(hash:hash).first?.status == "skipped") // Folder existence must not mask Trash.
    let trashed=try #require(await store.deletedMigrationNotes(hash:hash,notes:preview.notes).first)
    #expect(trashed.state == .trashed)
    var restore=ENEXMigrationDecisions(); restore.deletedNotes=[trashed.id:.init(trashed)]
    let restored=try await store.resumeENEXMigration(exportSHA256:hash,decisions:restore)
    #expect(restored.imported == 1 && restored.skipped == 0)
    #expect(try await store.document(original.id).approved == original.approved)
    #expect(try await store.search("recipe").contains(original.id))
    let overlap=root.appendingPathComponent("overlapping-export.enex")
    try (sourceBefore + Data("\n".utf8)).write(to:overlap)
    let overlapRun=try await store.migrateENEX(from:overlap,mapping:mapping)
    #expect(overlapRun.alreadyImported == 1 && overlapRun.imported == 0)
    #expect(try await store.wizardNoteResults(hash:LocalLibraryStore.checksum(of:overlap)).first?.status == "imported")
    #expect(try await store.snapshot().documents.count == 1)
    _ = try await store.performTrashAction(.moveToTrash,selections:[deletionSelection(store,original.id)])
    _ = try await store.performTrashAction(.deletePermanently,selections:[deletionSelection(store,original.id)])
    let tombstoneBefore=try Data(contentsOf:root.appendingPathComponent("trash-state.json"))
    let deleted=try #require(await store.deletedMigrationNotes(hash:hash,notes:preview.notes).first)
    #expect(deleted.state == .purged)
    var decision=ENEXMigrationDecisions(); let choice=MigrationDeletedDecision(deleted); decision.deletedNotes=[deleted.id:choice]
    // Durable plan decisions survive serialization/restart; legacy plans remain decodable.
    let encoded=try JSONEncoder().encode(decision)
    decision=try JSONDecoder().decode(ENEXMigrationDecisions.self,from:encoded)
    _ = try JSONDecoder().decode(ENEXMigrationDecisions.self,from:Data("{\"skipOrdinals\":[],\"retainOverlapOrdinals\":[],\"retrySkippedOrdinals\":[]}".utf8))
    do {
        _ = try await store.migrateENEX(from:recoveryFixture,mapping:mapping,decisions:decision,fault:{ if case .afterPublication = $0 { throw ReimportStop.interrupted } })
        Issue.record("Expected synthetic interruption")
    } catch ReimportStop.interrupted { }
    await store.close()
    let reopened=try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let resumed=try await reopened.resumeENEXMigration(exportSHA256:hash,decisions:decision)
    #expect(resumed.alreadyImported == 1 && resumed.skipped == 0)
    let replacement=try #require(await reopened.snapshot().documents.first)
    #expect(replacement.id == choice.replacementID && replacement.id != original.id)
    #expect(try await reopened.snapshot().documents.count == 1)
    #expect(try Data(contentsOf:root.appendingPathComponent("trash-state.json")) == tombstoneBefore)
    for (i,resource) in (replacement.migration?.resources ?? []).enumerated() {
        let attachment=try await reopened.attachmentURL(replacement.id,index:i)
        #expect(try LocalLibraryStore.checksum(of:attachment) == resource.file?.sha256)
    }
    #expect(try await reopened.search("recipe").contains(replacement.id))
    #expect(try await reopened.resumeENEXMigration(exportSHA256:hash).alreadyImported == 1)
    // A new deletion consumes the old authorization; neither old plan nor automatic retry resurrects it.
    _ = try await reopened.performTrashAction(.moveToTrash,selections:[deletionSelection(reopened,replacement.id)])
    _ = try await reopened.performTrashAction(.deletePermanently,selections:[deletionSelection(reopened,replacement.id)])
    #expect(try await reopened.resumeENEXMigration(exportSHA256:hash,decisions:decision).skipped == 1)
    #expect(try await reopened.snapshot().documents.isEmpty)
    #expect(try Data(contentsOf:recoveryFixture) == sourceBefore)
    await reopened.close()
}

@Test func newWizardPlanPersistsExplicitReimportAndIntentionalSkipCounts() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let service=try await ENEXMigrationWizardService.create(baseDirectory:base)
    try await service.addSources([recoveryFixture])
    _ = try await service.review()
    let first=await service.currentPlan()
    try await service.confirm(destinationLibraryID:first.libraryID)
    #expect(try await service.execute().exports.first?.counts?.imported == 1)
    let root=service.root
    await service.close()
    let store=try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let original=try #require(await store.snapshot().documents.first)
    _ = try await store.performTrashAction(.moveToTrash,selections:[deletionSelection(store,original.id)])
    _ = try await store.performTrashAction(.deletePermanently,selections:[deletionSelection(store,original.id)])
    await store.close()
    let fresh=try await ENEXMigrationWizardService.create(baseDirectory:base,existingIsolatedRoot:root)
    try await fresh.addSources([recoveryFixture])
    var draft=await fresh.currentPlan(); draft.notebooks[0].name="Reimport recovery"
    try await fresh.updateDraft(draft)
    var plan=try await fresh.review()
    let entry=try #require(plan.exports.first), candidate=try #require(await fresh.deletedNoteOptions()[entry.id]?.first)
    plan.exports[0].decisions.deletedNotes=[candidate.id:.init(candidate)]
    plan.exports[0].decisions.skipOrdinals=[candidate.id]
    try await fresh.updateDraft(plan)
    try await fresh.confirm(destinationLibraryID:plan.libraryID)
    let skip=try await fresh.execute()
    #expect(skip.exports.first?.counts?.skipped == 1 && skip.exports.first?.counts?.imported == 0)
    plan.exports[0].decisions.skipOrdinals=[]
    try await fresh.updateDecisions(exportID:entry.id,decisions:plan.exports[0].decisions)
    let id=plan.id
    await fresh.close()
    let resumed=try await ENEXMigrationWizardService.resume(root:root,id:id)
    let imported=try await resumed.execute()
    #expect(imported.exports.first?.counts?.imported == 1 && imported.exports.first?.counts?.skipped == 0)
    #expect(imported.exports.first?.notes.first?.verifiedAttachments == 1)
    #expect(try await resumed.catalog().documents.count == 1)
    #expect(try await resumed.deletedNoteOptions()[entry.id]?.isEmpty == true)
    await resumed.close()
}
