import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func captureBase() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaptureTests-\(UUID())")
    try FileManager.default.createDirectory(at:root.appendingPathComponent("scanner"),withIntermediateDirectories:true); return root
}
private func sourcePDF(_ base:URL, name:String = "scan.pdf") throws -> URL {
    let generated = try makePDF(["Synthetic scanner output. Preserve original bytes and require manual approval."])
    defer { try? FileManager.default.removeItem(at:generated) }
    let file = base.appendingPathComponent("scanner/\(name)"); try FileManager.default.copyItem(at:generated,to:file); return file
}
private enum CaptureInterruption: Error { case simulated, unavailable }
@Test func captureWaitsForStableCompletePDFAndAtomicRename() async throws {
    let base = try captureBase(); defer { try? FileManager.default.removeItem(at:base) }
    let store = try await LocalLibraryStore.open(at:base.appendingPathComponent("library")), service = try await FolderCaptureService.open(store:store)
    try await service.addFolder(name:"Scanner",url:base.appendingPathComponent("scanner"))
    let complete = try sourcePDF(base,name:"temporary.partial.pdf"), original = try Data(contentsOf:complete)
    let incoming = base.appendingPathComponent("scanner/incoming.pdf"), now = Date()
    try Data("%PDF-1.7\nunfinished".utf8).write(to:incoming)
    _ = try await service.scan(now:now); _ = try await service.scan(now:now.addingTimeInterval(4))
    #expect(try await store.snapshot().documents.isEmpty)
    try FileManager.default.removeItem(at:incoming); try FileManager.default.moveItem(at:complete,to:incoming)
    _ = try await service.scan(now:now.addingTimeInterval(8)); _ = try await service.scan(now:now.addingTimeInterval(9))
    #expect(try await store.snapshot().documents.isEmpty)
    _ = try await service.scan(now:now.addingTimeInterval(12))
    let record = try #require(await store.snapshot().documents.first)
    #expect(record.status == .readyForAnalysis && record.approved == nil)
    #expect(try Data(contentsOf:incoming) == original)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    await store.close()
}
@Test func captureRestartRecoversCopiedIntentAndDeduplicatesRenamedFiles() async throws {
    let base = try captureBase(); defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("library"), source = try sourcePDF(base), original = try Data(contentsOf:source), now = Date()
    let store = try await LocalLibraryStore.open(at:root)
    let service = try await FolderCaptureService.open(store:store,fault:{ point in if case .copied = point { throw CaptureInterruption.simulated } })
    try await service.addFolder(name:"Scanner",url:base.appendingPathComponent("scanner"))
    _ = try await service.scan(now:now)
    do { _ = try await service.scan(now:now.addingTimeInterval(4)); Issue.record("Expected interruption") } catch CaptureInterruption.simulated { }
    let id = try #require(await store.snapshot().documents.first?.id)
    #expect(await service.snapshot().state.history[0].state == "importing"); await store.close()
    let reopened = try await LocalLibraryStore.open(at:root), resumed = try await FolderCaptureService.open(store:reopened)
    _ = try await resumed.scan(now:now.addingTimeInterval(8))
    #expect(await resumed.snapshot().state.history[0].state == "captured")
    try FileManager.default.copyItem(at:source,to:base.appendingPathComponent("scanner/renamed.pdf"))
    _ = try await resumed.scan(now:now.addingTimeInterval(12)); _ = try await resumed.scan(now:now.addingTimeInterval(16))
    #expect(try await reopened.snapshot().documents.count == 1)
    #expect(try await reopened.snapshot().documents.first?.id == id)
    #expect(await resumed.snapshot().state.history.contains { $0.state == "duplicate" })
    #expect(try Data(contentsOf:source) == original); await reopened.close()
}
@Test func captureFailedImportIsRecoverableAndFolderControlsPersist() async throws {
    let base = try captureBase(); defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("library"), source = try sourcePDF(base), original = try Data(contentsOf:source), now = Date()
    let store = try await LocalLibraryStore.open(at:root), service = try await FolderCaptureService.open(store:store)
    try await service.addFolder(name:"Scanner",url:base.appendingPathComponent("scanner"))
    let folder = try #require(await service.snapshot().state.folders.first?.id)
    try await service.setOption(folderID:folder,option:.paused(true)); _ = try await service.scan(now:now)
    #expect(await service.snapshot().state.history.isEmpty)
    try await service.setOption(folderID:folder,option:.paused(false)); _ = try await service.scan(now:now)
    try FileManager.default.removeItem(at:root.appendingPathComponent("staging")); try Data("blocked staging".utf8).write(to:root.appendingPathComponent("staging"))
    _ = try await service.scan(now:now.addingTimeInterval(4))
    let capture = try #require(await service.snapshot().state.history.first)
    #expect(capture.state == "failed" && capture.documentID == nil)
    #expect(try Data(contentsOf:source) == original)
    try FileManager.default.removeItem(at:root.appendingPathComponent("staging")); try FileManager.default.createDirectory(at:root.appendingPathComponent("staging"),withIntermediateDirectories:false)
    try await service.retryCapture(capture.id); _ = try await service.scan(now:now.addingTimeInterval(8)); _ = try await service.scan(now:now.addingTimeInterval(12))
    #expect(try await store.snapshot().documents.first?.id == capture.id)
    try await service.setOption(folderID:folder,option:.enabled(false)); await store.close()
    let reopened = try await LocalLibraryStore.open(at:root), loaded = try await FolderCaptureService.open(store:reopened)
    #expect(await loaded.snapshot().state.folders[0].enabled == false)
    try await loaded.removeFolder(folder); #expect(await loaded.snapshot().state.folders.isEmpty)
    #expect(await loaded.snapshot().state.history.count == 1)
    let stale = await loaded.snapshot().state; var newer = stale; newer.revision += 1
    try await reopened.saveFolderCaptureState(newer); try await reopened.saveFolderCaptureState(stale)
    #expect(try await reopened.loadFolderCaptureState().revision == newer.revision)
    await reopened.close()
}
@Test func captureProcessedMoveRecoversAndRejectsMonitoringLoops() async throws {
    let base = try captureBase(); defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("library"), source = try sourcePDF(base), original = try Data(contentsOf:source), now = Date()
    let store = try await LocalLibraryStore.open(at:root)
    let service = try await FolderCaptureService.open(store:store,fault:{ point in if case .moved = point { throw CaptureInterruption.simulated } })
    try await service.addFolder(name:"Scanner",url:base.appendingPathComponent("scanner")); let folder = try #require(await service.snapshot().state.folders.first?.id)
    try await service.setOption(folderID:folder,option:.processed(true)); _ = try await service.scan(now:now)
    do { _ = try await service.scan(now:now.addingTimeInterval(4)); Issue.record("Expected move interruption") } catch CaptureInterruption.simulated { }
    let id = try #require(await service.snapshot().state.history.first?.id); await store.close()
    let reopened = try await LocalLibraryStore.open(at:root), resumed = try await FolderCaptureService.open(store:reopened)
    _ = try await resumed.scan(now:now.addingTimeInterval(8))
    #expect(await resumed.snapshot().state.history[0].move == "completed")
    #expect(!FileManager.default.fileExists(atPath:source.path))
    #expect(try Data(contentsOf:base.appendingPathComponent("scanner/Processed/\(id).pdf")) == original)
    do { try await resumed.addFolder(name:"Loop",url:base.appendingPathComponent("scanner/Processed")); Issue.record("Nested watch accepted") } catch { }
    do { try await resumed.addFolder(name:"Library",url:root); Issue.record("Library watch accepted") } catch { }
    _ = try await resumed.scan(now:now.addingTimeInterval(12)); #expect(try await reopened.snapshot().documents.count == 1)
    await reopened.close()
}
@Test func captureOptionalProcessingFailureNeverBlocksCaptureOrApprovesDocuments() async throws {
    let base = try captureBase(); defer { try? FileManager.default.removeItem(at:base) }
    let source = try sourcePDF(base), original = try Data(contentsOf:source), now = Date()
    let store = try await LocalLibraryStore.open(at:base.appendingPathComponent("library"))
    let service = try await FolderCaptureService.open(store:store,processor:{ _,_,_ in throw CaptureInterruption.unavailable })
    try await service.addFolder(name:"Scanner",url:base.appendingPathComponent("scanner")); let folder = try #require(await service.snapshot().state.folders.first?.id)
    try await service.setOption(folderID:folder,option:.ai(true))
    _ = try await service.scan(now:now); _ = try await service.scan(now:now.addingTimeInterval(4))
    await service.waitForAutomaticProcessing()
    let entry = try #require(await service.snapshot().state.history.first), record = try #require(await store.snapshot().documents.first)
    #expect(entry.state == "captured" && entry.processing == "failed")
    #expect(record.status == .readyForAnalysis && record.approved == nil && record.aiProvider == nil)
    #expect(try Data(contentsOf:source) == original); await store.close()
}
@Test func captureChangedPendingSourceGetsSeparateIdentity() async throws {
    let base = try captureBase(); defer { try? FileManager.default.removeItem(at:base) }
    let root = base.appendingPathComponent("library"), source = try sourcePDF(base), now = Date()
    let store = try await LocalLibraryStore.open(at:root)
    let service = try await FolderCaptureService.open(store:store,fault:{ point in if case .intent = point { throw CaptureInterruption.simulated } })
    try await service.addFolder(name:"Scanner",url:base.appendingPathComponent("scanner")); _ = try await service.scan(now:now)
    do { _ = try await service.scan(now:now.addingTimeInterval(4)); Issue.record("Expected intent interruption") } catch CaptureInterruption.simulated { }
    let oldID = try #require(await service.snapshot().state.history.first?.id)
    let changed = try makePDF(["A distinct changed scanner document with preserved source identity."]); defer { try? FileManager.default.removeItem(at:changed) }
    let bytes = try Data(contentsOf:changed); try bytes.write(to:source,options:.atomic); await store.close()
    let reopened = try await LocalLibraryStore.open(at:root), resumed = try await FolderCaptureService.open(store:reopened)
    _ = try await resumed.scan(now:now.addingTimeInterval(8)); _ = try await resumed.scan(now:now.addingTimeInterval(12))
    let record = try #require(await reopened.snapshot().documents.first)
    let currentHash = try LocalLibraryStore.checksum(of:source)
    #expect(record.id != oldID && record.sha256 == currentHash)
    #expect(await resumed.snapshot().state.history.count == 2)
    #expect(try Data(contentsOf:source) == bytes); await reopened.close()
}
