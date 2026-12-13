import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func productionFixture(_ base:URL,kind:LibraryStorageKind = .privateProduction) async throws -> LocalLibraryStore {
    let root = base.appendingPathComponent("library")
    try LibraryStorageService.create(at:root,kind:kind)
    return try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("device"))
}
@Test func productionStorageSeparatesAuthorityFromDeviceStateAndRejectsAdoption() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let store = try await productionFixture(base,kind:.sharedProduction)
    let record = try await store.createNote(title:"Synthetic production record",text:"Storage integrity fixture")
    #expect(try await store.snapshot().kind == .sharedProduction)
    let original = try Data(contentsOf:await store.documentURL(record.id))
    try await store.synchronizeSearchIndex()
    #expect(FileManager.default.fileExists(atPath:base.appendingPathComponent("device/cache/search.sqlite").path))
    #expect(!FileManager.default.fileExists(atPath:base.appendingPathComponent("library/cache/search.sqlite").path))
    var capture = try await store.loadFolderCaptureState(); capture.revision += 1; try await store.saveFolderCaptureState(capture)
    #expect(FileManager.default.fileExists(atPath:base.appendingPathComponent("device/capture/state.json").path))
    #expect(!FileManager.default.fileExists(atPath:base.appendingPathComponent("library/capture/state.json").path))
    #expect(throws:(any Error).self) { try LibraryStorageService.create(at:base.appendingPathComponent("library"),kind:.privateProduction) }
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    await store.close()
}
@Test func productionStorageRejectsStaleWritersAndReloadsExternalRevisions() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let first = try await productionFixture(base), record = try await first.createNote(title:"Concurrent fixture",text:"Immutable original")
    let second = try await LocalLibraryStore.openProduction(at:base.appendingPathComponent("library"),localState:base.appendingPathComponent("second-device"))
    var left = record.editableFields; left.summary = "Mac A change"
    try await first.saveDraft(record.id,draft:left,expectedRevision:record.revision.id)
    var right = record.editableFields; right.summary = "Mac B conflicting draft"
    do { try await second.saveDraft(record.id,draft:right,expectedRevision:record.revision.id); Issue.record("Stale writer overwrote metadata") } catch LibraryStorageError.conflict {}
    #expect(try await first.document(record.id).reviewDraft?.summary == "Mac A change")
    #expect(try FileManager.default.contentsOfDirectory(atPath:base.appendingPathComponent("second-device/conflicts").path).count == 1)
    _ = try await second.reloadSynchronizedChanges(adoptForWriting:true)
    let refreshed = try await second.document(record.id)
    #expect(refreshed.reviewDraft?.summary == "Mac A change")
    try await second.saveDraft(record.id,draft:right,expectedRevision:refreshed.revision.id)
    await second.close(); await first.close()
}
@Test func productionStorageDetectsOfflineBranchesWithoutDiscardingEitherVersion() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let store = try await productionFixture(base), record = try await store.createNote(title:"Offline branches",text:"Original stays intact")
    await store.close()
    let a = base.appendingPathComponent("library"), b = base.appendingPathComponent("replica")
    try FileManager.default.copyItem(at:a,to:b)
    let first = try ProductionLibraryFiles(root:a,localState:base.appendingPathComponent("a-state")), second = try ProductionLibraryFiles(root:b,localState:base.appendingPathComponent("b-state"))
    try first.seed(); try second.seed()
    var left = record, right = record
    left.reviewDraft?.summary = "offline A"; left.recordRevision(); right.reviewDraft?.summary = "offline B"; right.recordRevision()
    let path = "staging/\(record.id)/metadata.json"
    try first.write(MetadataCodec.encode(left),to:a.appendingPathComponent(path)); try second.write(MetadataCodec.encode(right),to:b.appendingPathComponent(path))
    for file in try FileManager.default.contentsOfDirectory(at:b.appendingPathComponent("revisions"),includingPropertiesForKeys:nil) {
        let target = a.appendingPathComponent("revisions/\(file.lastPathComponent)")
        if !FileManager.default.fileExists(atPath:target.path) { try FileManager.default.copyItem(at:file,to:target) }
    }
    #expect(throws:LibraryStorageError.self) { try first.checkConflicts() }
    #expect(try MetadataCodec.decode(Data(contentsOf:a.appendingPathComponent(path))).reviewDraft?.summary == "offline A")
    #expect(try MetadataCodec.decode(Data(contentsOf:b.appendingPathComponent(path))).reviewDraft?.summary == "offline B")
}
@Test func productionStorageVersionedBackupRestorePreservesAllRequiredBytesAndRejectsOverwrite() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), backups = base.appendingPathComponent("backups")
    defer { try? FileManager.default.removeItem(at:base) }
    let store = try await productionFixture(base), record = try await store.createNote(title:"Backup fixture",text:"Preserved initial source")
    _ = try await store.saveNote(record.id,text:"Current note revision",expectedRevision:record.revision.id)
    try FileManager.default.createDirectory(at:backups,withIntermediateDirectories:true)
    let one = try await store.backup(to:backups), two = try await store.backup(to:backups)
    #expect(one != two)
    let manifest = try LibraryBackupService.verify(one)
    #expect(manifest.files.contains { $0.path.hasSuffix("original.txt") })
    #expect(manifest.files.filter { $0.path.contains("/notes/") }.count == 2)
    #expect(!manifest.files.contains { $0.path.hasPrefix("cache/") || $0.path.hasPrefix("capture/") })
    let target = base.appendingPathComponent("restored")
    _ = try LibraryBackupService.restore(one,toNewLibrary:target)
    let restored = try await LocalLibraryStore.openProduction(at:target,localState:base.appendingPathComponent("restored-device"))
    #expect(try await restored.noteContent(record.id).text == "Current note revision")
    #expect(try await restored.document(record.id).sha256 == record.sha256)
    #expect(throws:LibraryStorageError.self) { try LibraryBackupService.restore(one,toNewLibrary:store.root) }
    let corrupt = try #require(manifest.files.first)
    try Data("corrupt backup bytes".utf8).write(to:one.appendingPathComponent("library/\(corrupt.path)"))
    #expect(throws:(any Error).self) { try LibraryBackupService.verify(one) }
    #expect(try await store.noteContent(record.id).text == "Current note revision")
    await restored.close(); await store.close()
}
private final class PendingBackupAvailability: CaptureAvailabilityChecking, @unchecked Sendable {
    func inspect(_ url:URL) throws -> CaptureAvailability { .waiting("Synthetic pending iCloud file",requestDownload:true) }
    func requestDownload(_ url:URL) throws {}
}
@Test func productionStoragePendingDownloadsAndExplicitTestTransfer() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), backups = base.appendingPathComponent("backups")
    defer { try? FileManager.default.removeItem(at:base) }
    let source = try await LocalLibraryStore.open(at:base.appendingPathComponent("test")), record = try await source.createNote(title:"Explicit transfer",text:"Synthetic only; no personal library")
    try FileManager.default.createDirectory(at:backups,withIntermediateDirectories:true)
    #expect(throws:LibraryStorageError.self) { try LibraryBackupService.create(source:source.root,destination:backups,availability:PendingBackupAvailability()) }
    #expect(try FileManager.default.contentsOfDirectory(atPath:backups.path).isEmpty)
    let target = base.appendingPathComponent("production-copy")
    _ = try await source.copyTestLibrary(toNewProduction:target,kind:.privateProduction)
    let copy = try await LocalLibraryStore.openProduction(at:target,localState:base.appendingPathComponent("copy-device"))
    #expect(try await copy.document(record.id).sha256 == record.sha256)
    #expect(try await source.document(record.id).sha256 == record.sha256)
    let copiedID = try await copy.snapshot().libraryID, sourceID = try await source.snapshot().libraryID
    #expect(copiedID != sourceID)
    await copy.close(); await source.close()
}

@Test func productionStorageCoordinatesPlanDeletionAndRefusesDeletingANewerRevision() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let store = try await productionFixture(base); await store.close()
    let root = base.appendingPathComponent("library"), file = root.appendingPathComponent("tag-operation.json")
    let first = try ProductionLibraryFiles(root:root,localState:base.appendingPathComponent("first"))
    try first.seed(); try first.write(Data("first-plan".utf8),to:file); try first.remove(file)
    try first.write(Data("second-plan".utf8),to:file)
    let second = try ProductionLibraryFiles(root:root,localState:base.appendingPathComponent("second")); try second.seed()
    try first.write(Data("newer-plan".utf8),to:file)
    #expect(throws:LibraryStorageError.self) { try second.remove(file) }
    #expect(try Data(contentsOf:file) == Data("newer-plan".utf8))
    try first.checkConflicts()
}

private enum ProductionRecoveryInterruption: Error { case approved }
@Test func productionStorageRecoversOwnInterruptedJobsAndVerifiedApprovalsWithoutResettingOtherDevices() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), pdf = try makePDF(["Synthetic recovery document"])
    defer { try? FileManager.default.removeItem(at:base); try? FileManager.default.removeItem(at:pdf) }
    let first = try await productionFixture(base), imported = try await first.importPDF(from:pdf)
    _ = try await first.beginProcessing(imported.id,configuration:.init(mode:.existingTextOnly))
    let second = try await LocalLibraryStore.openProduction(at:first.root,localState:base.appendingPathComponent("other-device"))
    #expect(try await second.document(imported.id).status == .processing)
    let backups = base.appendingPathComponent("snapshots"); try FileManager.default.createDirectory(at:backups,withIntermediateDirectories:true)
    let snapshot = try LibraryBackupService.create(source:first.root,destination:backups)
    let target = base.appendingPathComponent("restored-interruption")
    _ = try LibraryBackupService.restore(snapshot,toNewLibrary:target)
    let restored = try await LocalLibraryStore.openProduction(at:target,localState:base.appendingPathComponent("restored-state"))
    #expect(try await restored.document(imported.id).status == .readyForAnalysis)
    #expect(try await first.document(imported.id).status == .processing)
    _ = try LibraryBackupService.verify(snapshot)
    await restored.close(); await second.close(); await first.close()
    let reopened = try await LocalLibraryStore.openProduction(at:base.appendingPathComponent("library"),localState:base.appendingPathComponent("device"))
    #expect(try await reopened.document(imported.id).status == .readyForAnalysis)
    let ready = try await reopened.document(imported.id); await reopened.close()
    let interrupted = try await LocalLibraryStore.open(at:base.appendingPathComponent("library"),fault:{ if case .beforePublication = $0 { throw ProductionRecoveryInterruption.approved } },localState:base.appendingPathComponent("device"))
    do { _ = try await interrupted.approve(imported.id,fields:.init(filename:"Recovered approval.pdf"),expectedRevision:ready.revision.id); Issue.record("Approval interruption not reached") } catch ProductionRecoveryInterruption.approved {}
    await interrupted.close()
    let recovered = try await LocalLibraryStore.openProduction(at:base.appendingPathComponent("library"),localState:base.appendingPathComponent("device"))
    #expect(try await recovered.document(imported.id).status == .approved)
    #expect(try await recovered.document(imported.id).sha256 == imported.sha256)
    await recovered.close()
}

@Test func separateBlankLibraryHasNewIdentityAndLeavesExistingAuthorityUntouched() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let old=try await productionFixture(base)
    _ = try await old.createNote(title:"Existing synthetic record",text:"Retained unchanged")
    let original=try LibraryBackupService.inventory(base.appendingPathComponent("library"))
    let oldID=try await old.snapshot().libraryID
    let root=base.appendingPathComponent("Brand New Library")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let fresh=try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("new-device"))
    let snapshot=try await fresh.snapshot()
    #expect(snapshot.libraryID != oldID && snapshot.documents.isEmpty)
    #expect(snapshot.notebooks.isEmpty && snapshot.tagCatalog.active.isEmpty)
    #expect(try LibraryBackupService.inventory(base.appendingPathComponent("library")) == original)
    await fresh.close();await old.close()
}
