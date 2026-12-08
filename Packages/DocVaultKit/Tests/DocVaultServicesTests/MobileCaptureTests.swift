import Foundation
import AppKit
import Testing
import DocVaultCore
@testable import DocVaultServices

private final class MobileAvailability: CaptureAvailabilityChecking, @unchecked Sendable {
    private let lock = NSLock()
    private var current = false, count = 0
    func ready(_ value:Bool) { lock.withLock { current = value } }
    var requests:Int { lock.withLock { count } }
    func inspect(_ url:URL) throws -> CaptureAvailability { lock.withLock { current ? .ready : .waiting("Waiting for synthetic iCloud download.",requestDownload:true) } }
    func requestDownload(_ url:URL) throws { lock.withLock { count += 1 } }
}
private enum MobileInterruption: Error { case copied }
@Test func mobileCaptureWaitsForCurrentStableDownloadAcrossRestartAndDuplicateEvents() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), folder = root.appendingPathComponent("shared-capture")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true); defer { try? FileManager.default.removeItem(at:root) }
    let source = try makePDF(["Fictional iPad Files scan. Preserve original bytes."])
    defer { try? FileManager.default.removeItem(at:source) }
    let incoming = folder.appendingPathComponent("Mobile.pdf"), original = try Data(contentsOf:source)
    let placeholder = folder.appendingPathComponent(".Mobile.pdf.icloud")
    try Data().write(to:placeholder)
    let availability = MobileAvailability(), now = Date(), store = try await LocalLibraryStore.open(at:root.appendingPathComponent("library"))
    let service = try await FolderCaptureService.open(store:store,fault:nil,availability:availability)
    try await service.addFolder(name:"Shared iCloud capture",url:folder)
    _ = try await service.scan(now:now); _ = try await service.scan(now:now.addingTimeInterval(1))
    #expect(availability.requests == 1)
    let pending = try #require(await service.snapshot().state.history.first)
    #expect(pending.state == "waiting" && pending.documentID == nil && pending.synchronization != nil)
    #expect(try await store.snapshot().documents.isEmpty)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at:root.appendingPathComponent("library")), resumed = try await FolderCaptureService.open(store:reopened,fault:nil,availability:availability)
    _ = try await resumed.scan(now:now.addingTimeInterval(3))
    #expect(await resumed.snapshot().state.history.first?.id == pending.id)
    try FileManager.default.removeItem(at:placeholder); try original.write(to:incoming)
    availability.ready(true); _ = try await resumed.scan(now:now.addingTimeInterval(5))
    availability.ready(false); _ = try await resumed.scan(now:now.addingTimeInterval(9))
    #expect(try await reopened.snapshot().documents.isEmpty)
    availability.ready(true); _ = try await resumed.scan(now:now.addingTimeInterval(10)); _ = try await resumed.scan(now:now.addingTimeInterval(14))
    _ = try await resumed.scan(now:now.addingTimeInterval(15)); _ = try await resumed.scan(now:now.addingTimeInterval(19),forceVerification:true)
    let record = try #require(await reopened.snapshot().documents.first)
    #expect(try await reopened.snapshot().documents.count == 1)
    #expect(record.id == pending.id && record.approved == nil)
    #expect(await resumed.snapshot().state.history.count == 1)
    #expect(try Data(contentsOf:incoming) == original)
    let copied = try await reopened.documentURL(record.id)
    #expect(try Data(contentsOf:copied) == original)
    try original.write(to:folder.appendingPathComponent("Renamed-sync-event.pdf"))
    _ = try await resumed.scan(now:now.addingTimeInterval(20)); _ = try await resumed.scan(now:now.addingTimeInterval(24))
    #expect(try await reopened.snapshot().documents.count == 1)
    #expect(await resumed.snapshot().state.history.last?.state == "duplicate")
    await reopened.close()
}
@Test func mobileCaptureRecoversVerifiedCopyWhileSourceBecomesUnavailable() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), folder = root.appendingPathComponent("capture")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true); defer { try? FileManager.default.removeItem(at:root) }
    let source = try makePDF(["Fictional interrupted mobile capture"]); defer { try? FileManager.default.removeItem(at:source) }
    let bytes = try Data(contentsOf:source); try bytes.write(to:folder.appendingPathComponent("Scan.pdf"))
    let probe = MobileAvailability(); probe.ready(true)
    let store = try await LocalLibraryStore.open(at:root.appendingPathComponent("library")), now = Date()
    let capture = try await FolderCaptureService.open(store:store,fault:{ if case .copied = $0 { throw MobileInterruption.copied } },availability:probe)
    try await capture.addFolder(name:"Mobile",url:folder); _ = try await capture.scan(now:now)
    do { _ = try await capture.scan(now:now.addingTimeInterval(4)); Issue.record("Interruption not reached") } catch MobileInterruption.copied {}
    let id = try #require(await store.snapshot().documents.first?.id); await store.close(); probe.ready(false)
    let reopened = try await LocalLibraryStore.open(at:root.appendingPathComponent("library")), recovered = try await FolderCaptureService.open(store:reopened,fault:nil,availability:probe)
    _ = try await recovered.scan(now:now.addingTimeInterval(8))
    #expect(try await reopened.snapshot().documents.count == 1)
    #expect(await recovered.snapshot().state.history.first?.state == "captured")
    #expect(try Data(contentsOf:await reopened.documentURL(id)) == bytes)
    await reopened.close()
}
@Test func mobileCaptureAvailabilityRejectsStaleUploadingConflictAndLegacyPlaceholder() {
    func state(current:Bool = true,uploading:Bool = false,downloading:Bool = false,conflict:Bool = false,placeholder:Bool = false,uploaded:Bool? = true) -> CaptureAvailability {
        ICloudCaptureAvailability.evaluate(placeholder:placeholder,current:current,downloading:downloading,uploading:uploading,uploaded:uploaded,conflict:conflict,excluded:false,transferError:false)
    }
    #expect(state() == .ready)
    #expect(state(current:false) != .ready)
    #expect(state(uploading:true) != .ready && state(downloading:true) != .ready)
    #expect(state(conflict:true) != .ready && state(placeholder:true) != .ready && state(uploaded:false) != .ready)
    #expect(ICloudCaptureAvailability.logicalPDFName(URL(fileURLWithPath:"/tmp/.Scan.pdf.icloud")) == "Scan.pdf")
    #expect(ICloudCaptureAvailability.logicalPDFName(URL(fileURLWithPath:"/tmp/.private.pdf")) == nil)
}
@Test @MainActor func mobileCaptureContinuityPDFPayloadPreservesMultipageBytesAndRejectsInvalidData() throws {
    let source = try makePDF(["Synthetic Continuity page one","Synthetic Continuity page two"]); defer { try? FileManager.default.removeItem(at:source) }
    let bytes = try Data(contentsOf:source), board = NSPasteboard.withUniqueName(), session = try ContinuityCaptureSession()
    defer { board.releaseGlobally(); session.close() }
    board.declareTypes([.pdf],owner:nil); board.setData(bytes,forType:.pdf)
    let received = try session.receive(board)
    #expect(received.count == 1 && session.files.count == 1)
    #expect(try Data(contentsOf:received[0]) == bytes)
    board.clearContents(); board.declareTypes([.pdf],owner:nil); board.setData(Data("not a PDF".utf8),forType:.pdf)
    #expect(throws:PDFExtractionError.self) { try session.receive(board) }
    #expect(session.files.count == 1)
    #expect(try Data(contentsOf:source) == bytes)
}
