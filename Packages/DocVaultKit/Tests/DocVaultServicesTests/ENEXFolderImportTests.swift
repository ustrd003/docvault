import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func folderImportReplicatesHierarchyAdoptsExistingPlanAndRerunsSafely() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let source=base.appendingPathComponent("exports"),root=base.appendingPathComponent("library")
    let nested=source.appendingPathComponent("Group/Nested")
    try FileManager.default.createDirectory(at:nested,withIntermediateDirectories:true)
    let files=[source.appendingPathComponent(".Existing.enex"),nested.appendingPathComponent("New.ENEX")]
    for (i,url) in files.enumerated() {
        try Data("<en-export><note><title>Synthetic \(i)</title><content><![CDATA[<en-note>Original \(i)</en-note>]]></content></note></en-export>".utf8).write(to:url)
    }
    let before=try files.map { try Data(contentsOf:$0) }
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.open(at:root,fault:nil,localState:base.appendingPathComponent("device"))
    let seed=try await ENEXMigrationWizardService.activeImport(store:store)
    try await seed.addSources([files[0]])
    var plan=await seed.currentPlan();plan.exports[0].tagPolicy = .preserveDistinctSpellings
    try await seed.updateDraft(plan);_ = try await seed.review();try await seed.confirm(destinationLibraryID:plan.libraryID)
    let seeded=try await seed.execute(retryFailed:true); #expect(seeded.exports[0].error == nil); #expect(seeded.exports[0].counts?.imported == 1); #expect(seeded.exports[0].counts?.indexPending != true); #expect(seeded.continuation == .complete)
    var stale=await seed.currentPlan();stale.status="needsAttention";stale.exports[0].latestRun?.indexPending=true
    try await store.saveWizardPlan(stale)
    await seed.close()
    let checkpoint=root.appendingPathComponent("migrations/\(stale.exports[0].sha256)/sessions/\(stale.id)/checkpoint.json")
    let checkpointBefore=try Data(contentsOf:checkpoint)
    let existingID=try #require(await store.snapshot().documents.first?.id)
    let ledger=base.appendingPathComponent("run/ledger.json")
    try await ENEXFolderImport.run(sourceRoot:source,store:store,ledgerURL:ledger)
    #expect(try Data(contentsOf:checkpoint) == checkpointBefore)
    let snapshot=try await store.snapshot()
    #expect(snapshot.documents.count == 2 && snapshot.documents.contains { $0.id == existingID })
    #expect(snapshot.notebookCatalog.groups.count == 2)
    let notebook=try #require(snapshot.notebookCatalog.notebooks.first { $0.name == "New" })
    #expect(snapshot.notebookCatalog.path(to:notebook.parentGroupID).map(\.name) == ["Group","Nested"])
    let ids=Set(snapshot.documents.map(\.id))
    try await ENEXFolderImport.run(sourceRoot:source,store:store,ledgerURL:ledger)
    #expect(try await Set(store.snapshot().documents.map(\.id)) == ids)
    #expect(try files.map { try Data(contentsOf:$0) } == before)
    let duplicate=source.appendingPathComponent("Duplicate.enex")
    try before[0].write(to:duplicate)
    do { try await ENEXFolderImport.run(sourceRoot:source,store:store,ledgerURL:ledger);Issue.record("Duplicate source paths accepted without mapping review") } catch { }
    try FileManager.default.removeItem(at:duplicate)
    #expect(try await Set(store.snapshot().documents.map(\.id)) == ids)
    try FileManager.default.createSymbolicLink(at:source.appendingPathComponent("link.enex"),withDestinationURL:files[0])
    #expect(throws:(any Error).self) { try ENEXFolderImport.discover(source) }
    await store.close()
}
