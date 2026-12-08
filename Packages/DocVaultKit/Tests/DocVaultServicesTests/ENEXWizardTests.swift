import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func wizardBase() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("WizardTests-\(UUID())") }
private func wizardSource(_ base:URL, name:String = "Fictional", text:String = "Synthetic private body", tag:String = "", version:String = "1") throws -> URL {
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
    let url = base.appendingPathComponent("\(name).enex")
    let tags = tag.isEmpty ? "" : "<tag>\(tag)</tag>"
    try Data("<en-export version='\(version)'><note><title>Fictional title</title><created>20260101T120000Z</created><updated>20261208T120000Z</updated><content><![CDATA[<en-note>\(text)</en-note>]]></content>\(tags)</note></en-export>".utf8).write(to:url)
    return url
}
@Test func wizardExplicitMappingsCreateOnlyConfirmedTargetsAndPreserveExisting() async throws {
    let base = wizardBase(); defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("MigrationTestLibraries/\(UUID())")
    let seed = try await LocalLibraryStore.openMigrationTestLibrary(at:root), existing = try await seed.createNotebook(name:"Existing")
    _ = try await seed.performTagOperation(.create("Mapped tag"))
    let tag = try #require(await seed.snapshot().tagCatalog.active.first?.id)
    let pdf = try makePDF(["Synthetic unchanged document"]); defer { try? FileManager.default.removeItem(at:pdf) }
    let pending = try await seed.importPDF(from:pdf)
    let approved = try await seed.approve(pending.id,fields:.init(filename:"Unchanged.pdf",title:"Keep metadata"),expectedRevision:pending.revision.id)
    let originalMetadata = try Data(contentsOf:root.appendingPathComponent("documents/\(approved.id)/metadata.json")); await seed.close()
    let service = try await ENEXMigrationWizardService.create(baseDirectory:base,existingIsolatedRoot:root)
    let source = try wizardSource(base,name:"One",tag:"Source tag"), second = try wizardSource(base,name:"Two",text:"Another note")
    let original = try Data(contentsOf:source)
    try await service.addSources([base.appendingPathComponent("Missing.enex")])
    let missing = try await service.report()
    #expect(missing.exports[0].error != nil && missing.exports[0].counts == nil && missing.exports[0].sourceSHA256.isEmpty)
    var draft = await service.currentPlan(); draft.exports = []; try await service.updateDraft(draft)
    try await service.addSources([source,second]); var plan = await service.currentPlan()
    plan.groups.append(.init(name:"New group")); plan.notebooks[1].parentID = plan.groups[0].id
    plan.exports[0].targetNotebookID = existing.id; plan.exports[0].tagMappings = [.init(source:"Source tag",targetID:tag)]
    try await service.updateDraft(plan); let reviewed = try await service.review()
    #expect(try await service.catalog().notebookCatalog.groups.isEmpty)
    #expect(try await service.catalog().notebooks.count == 1)
    do { try await service.confirm(destinationLibraryID:UUID()); Issue.record("Wrong destination accepted") } catch { }
    try await service.confirm(destinationLibraryID:reviewed.libraryID)
    let report = try await service.execute()
    #expect(report.status == "complete"); #expect(report.exports.reduce(0) { $0+($1.counts?.imported ?? 0) } == 2)
    let snapshot = try await service.catalog()
    #expect(snapshot.notebooks.count == 2 && snapshot.notebookCatalog.groups.count == 1)
    let migrated = try #require(snapshot.documents.first { $0.migration?.exportSHA256 == plan.exports[0].sha256 })
    #expect(migrated.approved?.notebookID == existing.id && migrated.approved?.tagIDs?.first == tag)
    #expect(try Data(contentsOf:root.appendingPathComponent("documents/\(approved.id)/metadata.json")) == originalMetadata)
    #expect(try Data(contentsOf:source) == original)
    await service.close()
}
@Test func wizardPlansPersistCancellationAndResumeWithoutOriginalAccess() async throws {
    let base = wizardBase(); defer { try? FileManager.default.removeItem(at:base) }
    let directory = base.appendingPathComponent("exports")
    let one = try wizardSource(directory,name:"First"), two = try wizardSource(directory,name:"Second",text:"Different synthetic body")
    #expect(try ENEXMigrationWizardService.sourceFiles(in:directory).count == 2)
    let service = try await ENEXMigrationWizardService.create(baseDirectory:base)
    try await service.addSources([one,two]); let review = try await service.review(); try await service.confirm(destinationLibraryID:review.libraryID)
    let cancelled = try await service.execute(cancelled:{ true })
    #expect(cancelled.status == "cancelled" && cancelled.exports.reduce(0) { $0+($1.counts?.unresolved ?? 0) } == 2)
    let root = service.root; await service.close()
    #expect(ENEXMigrationWizardService.savedPlans(baseDirectory:base).contains { $0.id == review.id })
    // Simulate a process exit while the durable plan says running; source access is no longer needed.
    let edit = try await LocalLibraryStore.openMigrationTestLibrary(at:root); var saved = try await edit.readWizardPlan(id:review.id)
    saved.status = "running"; saved.step = 3; try await edit.saveWizardPlan(saved); await edit.close()
    try FileManager.default.removeItem(at:one); try FileManager.default.removeItem(at:two)
    let resumed = try await ENEXMigrationWizardService.resume(root:root,id:review.id)
    #expect(await resumed.currentPlan().status == "interrupted")
    let completed = try await resumed.execute(); #expect(completed.status == "complete")
    #expect(completed.exports.reduce(0) { $0+($1.counts?.imported ?? 0) } == 2)
    let data = try await resumed.portableReport(), text = String(decoding:data,as:UTF8.self)
    #expect(!text.contains("Synthetic private body") && !text.contains("Different synthetic body"))
    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    #expect(try decoder.decode(ENEXWizardReport.self,from:data).schemaVersion == 1)
    let gitFolder = base.appendingPathComponent("checkout"); try FileManager.default.createDirectory(at:gitFolder.appendingPathComponent(".git"),withIntermediateDirectories:true)
    do { try await resumed.exportReport(to:gitFolder.appendingPathComponent("report.json")); Issue.record("Report saved in Git") } catch { }
    try await resumed.exportReport(to:base.appendingPathComponent("reconciliation.json"))
    #expect(FileManager.default.fileExists(atPath:base.appendingPathComponent("reconciliation.json").path)); await resumed.close()
}
@Test func wizardFailedNoteRetryRebuildsOnlyUnpublishedSourceWithSameIdentity() async throws {
    let base = wizardBase(); defer { try? FileManager.default.removeItem(at:base) }
    let source = try wizardSource(base)
    let original = try Data(contentsOf:source)
    let service = try await ENEXMigrationWizardService.create(baseDirectory:base)
    try await service.addSources([source]); let plan = try await service.review(); try await service.confirm(destinationLibraryID:plan.libraryID)
    let root = service.root, hash = plan.exports[0].sha256
    try Data("Altered staged data".utf8).write(to:root.appendingPathComponent("migrations/\(hash)/work/1/content.enml"))
    let failed = try await service.execute(); #expect(failed.exports[0].counts?.failed == 1)
    let identity = try #require(failed.exports[0].notes.first?.documentID); await service.close()
    let resumed = try await ENEXMigrationWizardService.resume(root:root,id:plan.id)
    let retried = try await resumed.execute(retryFailed:true)
    #expect(retried.status == "complete" && retried.exports[0].counts?.imported == 1)
    #expect(retried.exports[0].notes[0].documentID == identity)
    #expect(try Data(contentsOf:source) == original)
    #expect(try String(contentsOf:root.appendingPathComponent("documents/\(identity)/content.enml"),encoding:.utf8) == "<en-note>Synthetic private body</en-note>")
    await resumed.close()
}
@Test func wizardOverlapsRemainUnresolvedUntilExplicitRetainDecision() async throws {
    let base = wizardBase(); defer { try? FileManager.default.removeItem(at:base) }
    let first = try wizardSource(base,name:"First",version:"1"), second = try wizardSource(base,name:"Second",version:"2")
    let service = try await ENEXMigrationWizardService.create(baseDirectory:base)
    try await service.addSources([first,second]); let plan = try await service.review()
    #expect(plan.exports.allSatisfy { $0.preview?.crossExportOverlapOrdinals == [1] })
    try await service.confirm(destinationLibraryID:plan.libraryID)
    let initial = try await service.execute()
    #expect(initial.exports.reduce(0) { $0+($1.counts?.imported ?? 0) } == 1)
    #expect(initial.exports.reduce(0) { $0+($1.counts?.unresolved ?? 0) } == 1)
    try await service.updateDecisions(exportID:plan.exports[1].id,decisions:.init(retainOverlapOrdinals:[1]))
    let retained = try await service.execute(retryFailed:true)
    #expect(retained.status == "complete"); #expect(try await service.catalog().documents.count == 2)
    #expect(retained.exports.flatMap(\.notes).allSatisfy { !$0.fingerprint.isEmpty })
    await service.close()
}

@Test func productionWizardRequiresAuthorizationAndResumesWithoutChangingIdentity() async throws {
    let base = wizardBase(); defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("Production")
    try LibraryStorageService.create(at:root,kind:.privateProduction)
    let store = try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("Device"))
    let id = try await store.snapshot().libraryID
    let source = try wizardSource(base), original = try Data(contentsOf:source)
    do { _ = try await store.prepareWizardExport(from:source,originalFilename:source.lastPathComponent); Issue.record("Unconfirmed production access allowed") } catch { }
    do { _ = try await ENEXMigrationWizardService.production(store:store,destinationLibraryID:UUID()); Issue.record("Wrong destination allowed") } catch { }
    let service = try await ENEXMigrationWizardService.production(store:store,destinationLibraryID:id)
    try await service.addSources([source]); let plan = await service.currentPlan()
    do { _ = try await service.execute(); Issue.record("Unconfirmed execution allowed") } catch { }
    _ = try await service.review(); try await service.confirm(destinationLibraryID:id)
    let cancelled = try await service.execute(cancelled:{ true })
    #expect(cancelled.status != "complete")
    await service.close(); await store.close()
    let reopened = try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("Device"))
    let resumed = try await ENEXMigrationWizardService.production(store:reopened,destinationLibraryID:id,resume:plan.id)
    let result = try await resumed.execute()
    #expect(result.exports.reduce(0) { $0 + ($1.counts?.imported ?? 0) } == 1)
    let repeated = try await resumed.execute()
    #expect(repeated.exports.reduce(0) { $0 + ($1.counts?.alreadyImported ?? 0) } == 1)
    #expect(try LibraryStorageService.descriptor(at:root).schemaVersion == 4)
    #expect(try await reopened.snapshot().libraryID == id)
    #expect(try await reopened.snapshot().documents.count == 1)
    #expect(try Data(contentsOf:source) == original)
    await resumed.close()
    #expect(try await reopened.snapshot().libraryID == id) // borrowed store remains open
    do { _ = try await reopened.prepareWizardExport(from:source,originalFilename:source.lastPathComponent); Issue.record("Authorization survived session") } catch { }
    await reopened.close()
}
