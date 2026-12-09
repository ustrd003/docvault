import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private enum PublicationInterruption: Error { case interrupted }
private func publicationBase() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("LocalPublication-\(UUID())") }
private func publicationStore(_ base:URL, fault:(@Sendable(SaveCheckpoint)throws->Void)? = nil) async throws -> LocalLibraryStore {
    let root = base.appendingPathComponent("library")
    if !FileManager.default.fileExists(atPath:root.path) { try LibraryStorageService.create(at:root,kind:.sharedProduction) }
    return try await LocalLibraryStore.open(at:root,fault:fault,localState:base.appendingPathComponent("device"))
}
@Test func localPublicationProcessingApprovalAndBackupPreserveDurableWork() async throws {
    let base = publicationBase(); defer { try? FileManager.default.removeItem(at:base) }
    let store = try await publicationStore(base), root = store.root
    let pdf = try makePDF(["Synthetic first page", "Synthetic second page"]); defer { try? FileManager.default.removeItem(at:pdf) }
    let imported = try await store.importPDF(from:pdf), libraryID = try await store.snapshot().libraryID
    var fields = FilingMetadata(filename:"Verified bill.pdf",title:"Synthetic",summary:"Manual review draft")
    try await store.saveDraft(imported.id,draft:fields)
    let before = try LibraryBackupService.inventory(root)
    var token = try await store.beginProcessing(imported.id,configuration:.init(mode:.existingTextOnly))
    token = try await store.saveExtraction(imported.id,extraction:.init(pages:[.init(number:1,text:"Synthetic first page"),.init(number:2,text:"Synthetic second page")]),token:token)
    try await store.finishExtractionOnly(imported.id,token:token)
    #expect(try LibraryBackupService.inventory(root) == before)
    #expect(try await !store.reloadSynchronizedChanges())
    #expect(try FileManager.default.contentsOfDirectory(atPath:root.appendingPathComponent("staging").path).isEmpty)
    var current = try await store.document(imported.id); fields = current.reviewDraft!
    let saved = try await store.approve(imported.id,fields:fields,expectedRevision:current.revision.id)
    #expect(saved.status == .approved && saved.publication != nil && saved.reviewDraft == nil)
    #expect(try LocalLibraryStore.checksum(of:await store.documentURL(saved.id)) == imported.sha256)
    let local = base.appendingPathComponent("device/work/\(libraryID)/staging/\(imported.id)")
    current = try MetadataCodec.decode(Data(contentsOf:local.appendingPathComponent("metadata.json")))
    #expect(current.reviewDraft?.summary == "Manual review draft")
    #expect(try LocalLibraryStore.checksum(of:local.appendingPathComponent("original.pdf")) == imported.sha256)
    let pending = try await store.createNote(title:"Pending retained",text:"Offline draft")
    let backups = base.appendingPathComponent("backups"); try FileManager.default.createDirectory(at:backups,withIntermediateDirectories:true)
    let backup = try await store.backup(to:backups), manifest = try LibraryBackupService.verify(backup)
    #expect(manifest.files.contains { $0.path == "staging/\(pending.id)/metadata.json" })
    let restored = try LibraryBackupService.restore(backup,toNewLibrary:base.appendingPathComponent("restored"))
    let reopened = try await LocalLibraryStore.openProduction(at:restored,localState:base.appendingPathComponent("restored-device"))
    #expect(try await reopened.snapshot().documents.filter { $0.status == .approved }.count == 1)
    try await reopened.copyLegacyInboxToLocal(pending.id)
    #expect(try await reopened.noteContent(pending.id).text == "Offline draft")
    await reopened.close(); await store.close()
}
@Test func localPublicationInterruptedPayloadIsHiddenAndResumesIdempotently() async throws {
    let base = publicationBase(); defer { try? FileManager.default.removeItem(at:base) }
    let store = try await publicationStore(base,fault:{ if case .publicationFile(1) = $0 { throw PublicationInterruption.interrupted } })
    let pending = try await store.createNote(title:"Retained original",text:"Synthetic original bytes")
    do { _ = try await store.approve(pending.id,fields:pending.editableFields,expectedRevision:pending.revision.id); Issue.record("Expected interruption") } catch PublicationInterruption.interrupted { }
    #expect(try await store.document(pending.id).status != .approved)
    let libraryID = try await store.snapshot().libraryID
    let txRoot = base.appendingPathComponent("device/work/\(libraryID)/transactions")
    let tx = try #require(FileManager.default.contentsOfDirectory(at:txRoot,includingPropertiesForKeys:nil).first)
    let receiverRoot = base.appendingPathComponent("receiver")
    try FileManager.default.copyItem(at:store.root,to:receiverRoot)
    let partial = receiverRoot.appendingPathComponent("documents/\(pending.id)")
    // Simulate iCloud delivering final metadata/marker before payload files.
    for name in ["metadata.json","publication.json"] {
        let target = partial.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath:target.path) { try FileManager.default.copyItem(at:tx.appendingPathComponent(name),to:target) }
    }
    let receiver = try await LocalLibraryStore.openProduction(at:receiverRoot,localState:base.appendingPathComponent("receiver-device"))
    #expect(try await receiver.snapshot().documents.isEmpty)
    for file in try LibraryBackupService.files(in:tx,requireCurrent:true) {
        let path = try ProductionLibraryFiles.relativePath(file,under:tx), target = try ProductionLibraryFiles.safe(path,under:partial)
        if !FileManager.default.fileExists(atPath:target.path) {
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:file,to:target)
        }
    }
    _ = try await receiver.reloadSynchronizedChanges()
    #expect(try await receiver.snapshot().documents.count == 1)
    await receiver.close(); await store.close()
    let recovered = try await publicationStore(base)
    let saved = try await recovered.document(pending.id)
    #expect(saved.status == .approved)
    #expect(try await recovered.noteContent(saved.id).text == "Synthetic original bytes")
    await recovered.close()
    let again = try await publicationStore(base)
    #expect(try await again.snapshot().documents.filter { $0.status == .approved }.count == 1)
    #expect(try await again.document(saved.id).revision.id == saved.revision.id)
    await again.close()
}
@Test func localPublicationPostCommitRecoveryDuplicateAndEditConflictsStayProtected() async throws {
    let base = publicationBase(); defer { try? FileManager.default.removeItem(at:base) }
    let pdf = try makePDF(["Synthetic publication duplicate"]); defer { try? FileManager.default.removeItem(at:pdf) }
    let store = try await publicationStore(base,fault:{ if case .afterPublication = $0 { throw PublicationInterruption.interrupted } })
    let pending = try await store.importPDF(from:pdf)
    do { _ = try await store.approve(pending.id,fields:.init(filename:"Synthetic.pdf"),expectedRevision:pending.revision.id); Issue.record("Expected post-commit interruption") } catch PublicationInterruption.interrupted { }
    await store.close()
    let recovered = try await publicationStore(base)
    #expect(try await recovered.document(pending.id).status == .approved)
    do { _ = try await recovered.importPDF(from:pdf); Issue.record("Duplicate accepted") } catch LibraryError.duplicate { }
    let metadata = recovered.root.appendingPathComponent("documents/\(pending.id)/metadata.json")
    var external = try MetadataCodec.decode(Data(contentsOf:metadata)); external.approved?.summary = "External authorized edit"; external.recordRevision()
    try MetadataCodec.encode(external).write(to:metadata,options:.atomic)
    let notebook = try await recovered.createNotebook(name:"Target")
    do { try await recovered.moveApprovedDocument(pending.id,to:notebook.id,expectedRevision:external.revision.parentID!); Issue.record("Stale approved edit accepted") } catch { }
    #expect(try MetadataCodec.decode(Data(contentsOf:metadata)).approved?.summary == "External authorized edit")
    #expect(try LocalLibraryStore.checksum(of:await recovered.documentURL(pending.id)) == pending.sha256)
    await recovered.close()
}
