import Foundation
import PDFKit
import Testing
@testable import DocVaultServices

@Test func printCaptureRetainsMultipageBytesAndDeduplicatesHandoff() throws {
    let source=try makePDF(["Synthetic print one","Synthetic print two"])
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:source) }
    let original=try Data(contentsOf:source)
    let first=try PrintCaptureQueue.retain(source,in:root)
    #expect(try PrintCaptureQueue.retain(source,in:root) == first)
    #expect(try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).count == 1)
    #expect(try Data(contentsOf:first) == original && Data(contentsOf:source) == original)
    #expect(PDFDocument(url:first)?.pageCount == 2)
    let invalid=root.appendingPathComponent("invalid.txt");try Data("not a PDF".utf8).write(to:invalid)
    #expect(throws:(any Error).self) { try PrintCaptureQueue.retain(invalid,in:root.appendingPathComponent("bad")) }
    #expect(!FileManager.default.fileExists(atPath:root.appendingPathComponent("bad").path))
}

@Test func retainedPrintUsesInboxDuplicateProtection() async throws {
    let source=try makePDF(["Synthetic inbox print","Second intact page"])
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:source) }
    let retained=try PrintCaptureQueue.retain(source,in:root.appendingPathComponent("queue"))
    let store=try await LocalLibraryStore.open(at:root.appendingPathComponent("library"))
    let record=try await store.importPDF(from:retained)
    #expect(record.approved == nil)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == Data(contentsOf:source))
    await #expect(throws:(any Error).self) { _ = try await store.importPDF(from:retained) }
    #expect(FileManager.default.fileExists(atPath:retained.path))
    await store.close()
}
