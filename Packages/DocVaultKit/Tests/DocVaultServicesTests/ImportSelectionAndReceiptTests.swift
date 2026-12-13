import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func receiptCacheReusesValidationButDetectsNewBranchesAndChangedReceipts() throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("root"),dir=root.appendingPathComponent("revisions")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let files=try ProductionLibraryFiles(root:root,localState:base.appendingPathComponent("state"))
    let a=Data("one".utf8),b=Data("two".utf8)
    let first=LibraryRevisionCopy(id:UUID(),device:UUID(),path:"catalog.json",parent:"missing",sha256:ProductionLibraryFiles.hash(a),data:a)
    let url=dir.appendingPathComponent("\(first.id).json")
    try JSONEncoder().encode(first).write(to:url)
    try files.checkConflicts();let baseline=files.receiptValidations
    try files.checkConflicts();#expect(files.receiptValidations == baseline)
    let branch=LibraryRevisionCopy(id:UUID(),device:UUID(),path:"catalog.json",parent:"missing",sha256:ProductionLibraryFiles.hash(b),data:b)
    let other=dir.appendingPathComponent("\(branch.id).json")
    try JSONEncoder().encode(branch).write(to:other)
    #expect(throws:(any Error).self) { try files.checkConflicts() }
    try FileManager.default.removeItem(at:other)
    let changed=LibraryRevisionCopy(id:first.id,device:first.device,path:first.path,parent:first.parent,sha256:ProductionLibraryFiles.hash(b),data:b)
    try JSONEncoder().encode(changed).write(to:url,options:.atomic)
    #expect(throws:(any Error).self) { try files.checkConflicts() }
}

@Test func noteDatesSelectOnly2026WithoutUsingNotebookOrExportDates() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let sources=base.appendingPathComponent("exports")
    try FileManager.default.createDirectory(at:sources,withIntermediateDirectories:true)
    let definitions=[("Recent","20200101T000000Z","20261201T000000Z"),("Old","20200101T000000Z","20251201T000000Z"),("Unknown","bad","bad")]
    for (name,created,updated) in definitions {
        let url=sources.appendingPathComponent(name+".enex")
        try Data("<en-export export-date='20261213T000000Z'><note><title>Synthetic</title><created>\(created)</created><updated>\(updated)</updated><content><![CDATA[<en-note>Test</en-note>]]></content></note></en-export>".utf8).write(to:url)
        let result=try ENEXRecency.inspect(url,year:2026)
        #expect(result.recentNotes == (name == "Recent" ? 1 : 0))
    }
    let root=base.appendingPathComponent("library")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.open(at:root,fault:nil,localState:base.appendingPathComponent("device"))
    let ledger=base.appendingPathComponent("run/ledger.json")
    try await ENEXFolderImport.run(sourceRoot:sources,store:store,ledgerURL:ledger,year:2026,auditOnly:true)
    #expect(try await store.snapshot().documents.isEmpty)
    #expect(try await store.snapshot().notebooks.isEmpty)
    try await ENEXFolderImport.run(sourceRoot:sources,store:store,ledgerURL:ledger,year:2026)
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try await store.snapshot().notebooks.map(\.name) == ["Recent"])
    let decisions=try JSONSerialization.jsonObject(with:Data(contentsOf:base.appendingPathComponent("run/recency-2026.json"))) as? [[String:Any]]
    #expect(decisions?.filter { $0["selected"] as? Bool == false }.count == 2)
    await store.close()
}

@Test func filteredResumeDoesNotPublishExcludedExport() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.open(at:root,fault:nil,localState:base.appendingPathComponent("state"))
    let urls=try ["Selected","Excluded"].map { name -> URL in
        let u=base.appendingPathComponent(name+".enex")
        try Data("<en-export><note><title>\(name)</title><content><![CDATA[<en-note>\(name)</en-note>]]></content></note></en-export>".utf8).write(to:u);return u
    }
    let service=try await ENEXMigrationWizardService.activeImport(store:store)
    try await service.addSources(urls)
    var plan=await service.currentPlan()
    for i in plan.exports.indices { plan.exports[i].tagPolicy = .preserveDistinctSpellings }
    try await service.updateDraft(plan);_ = try await service.review();try await service.confirm(destinationLibraryID:plan.libraryID)
    let report=try await service.execute(retryFailed:true,selectedExportHashes:[plan.exports[0].sha256])
    #expect(report.exports[0].counts?.imported == 1)
    #expect(report.exports[1].notes.isEmpty)
    #expect(try await store.snapshot().documents.count == 1)
    #expect(try await store.snapshot().notebooks.map(\.name) == ["Selected"])
    await service.close();await store.close()
}
