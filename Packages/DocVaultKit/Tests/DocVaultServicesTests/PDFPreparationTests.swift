import Foundation
import PDFKit
import AppKit
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test @MainActor func pdfPreparationRotationOrderingRemovalMergeAndSplit() throws {
    let first = try makePDF(["Fictional page A","Fictional page B",""]), second = try makePDF(["Fictional page C"])
    defer { try? FileManager.default.removeItem(at:first); try? FileManager.default.removeItem(at:second) }
    let original = try Data(contentsOf:first), other = try Data(contentsOf:second), session = try PDFPreparationSession()
    defer { session.close() }
    try session.add(first); try session.add(second)
    #expect(session.pages.count == 4)
    let a = session.pages[0].id, b = session.pages[1].id, blank = session.pages[2].id
    #expect(try session.blankIndicator(session.pages[2]))
    try session.rotate([a],degrees:90); session.move([b],offset:-1)
    #expect(session.pages.first?.id == b)
    #expect(try session.page(session.pages[1]).rotation == 90)
    try session.remove([blank]); #expect(session.pages.count == 3)
    #expect(throws:LibraryError.self) { try session.remove(Set(session.pages.map(\.id))) }
    let merged = try session.prepare()
    #expect(PDFDocument(url:merged.url)?.pageCount == 3)
    #expect(merged.provenance.pages[1].rotation == 90)
    #expect(PDFDocument(url:merged.url)?.page(at:0)?.string?.contains("page B") == true)
    let split = try session.prepare(selection:[a])
    #expect(PDFDocument(url:split.url)?.pageCount == 1)
    #expect(split.provenance.pages.count == 1)
    #expect(try Data(contentsOf:first) == original && Data(contentsOf:second) == other)
    let imageURL = session.directory.appendingPathComponent("Fictional-scan.png")
    let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:32,pixelsHigh:32,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
    let imageData = try #require(bitmap.representation(using:.png,properties:[:]))
    try imageData.write(to:imageURL)
    try session.add(imageURL)
    let imagePage = try #require(session.pages.last)
    let scanned = try session.prepare(selection:[imagePage.id],kind:"native-scanner")
    #expect(PDFDocument(url:scanned.url)?.pageCount == 1)
    #expect(scanned.provenance.kind == "native-scanner")
    #expect(try Data(contentsOf:imageURL) == imageData)

}
@Test @MainActor func pdfPreparationInboxArchivesProvenanceAndFreshCheckpoints() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), pdf = try makePDF(["Fictional source record preserved."])
    defer { try? FileManager.default.removeItem(at:root); try? FileManager.default.removeItem(at:pdf) }
    let original = try Data(contentsOf:pdf), store = try await LocalLibraryStore.open(at:root), imported = try await store.importPDF(from:pdf)
    var fields = FilingMetadata(filename:"Manually approved source.pdf",tags:[],summary:"Preserve manual metadata")
    let approved = try await store.approve(imported.id,fields:fields,expectedRevision:imported.revision.id)
    let originalRecord = try await store.document(approved.id)
    let session = try PDFPreparationSession(); defer { session.close() }
    try session.add(try await store.documentURL(approved.id),documentID:approved.id)
    try session.rotate(Set(session.pages.map(\.id)),degrees:180)
    let prepared = try session.prepare(), derived = try await store.importPreparedPDF(prepared)
    #expect(derived.id != approved.id && derived.status == .readyForAnalysis)
    #expect(derived.preparation?.sources[0].documentID == approved.id)
    #expect(derived.extractedTextPath == nil && derived.analysisPath == nil && derived.approved == nil && derived.reviewDraft == nil)
    #expect(try await store.document(approved.id) == originalRecord)
    fields.filename = "Prepared derivative.pdf"; let filed = try await store.approve(derived.id,fields:fields,expectedRevision:derived.revision.id)
    let archived = root.appendingPathComponent("documents/\(filed.id)/\(prepared.provenance.sources[0].archivePath)")
    #expect(try Data(contentsOf:archived) == original)
    await store.close()
    let reopened = try await LocalLibraryStore.open(at:root)
    let restored = try await reopened.document(filed.id)
    #expect(restored.preparation?.sessionID == derived.preparation?.sessionID)
    #expect(restored.preparation?.sources == derived.preparation?.sources && restored.preparation?.pages == derived.preparation?.pages)
    #expect(try Data(contentsOf:pdf) == original)
    await reopened.close()
}
@Test @MainActor func pdfPreparationRejectsTamperedSourceAndProfilesPersist() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), pdf = try makePDF(["Fictional tamper fixture"])
    defer { try? FileManager.default.removeItem(at:root); try? FileManager.default.removeItem(at:pdf) }
    let session = try PDFPreparationSession(); defer { session.close() }; try session.add(pdf)
    let prepared = try session.prepare(), store = try await LocalLibraryStore.open(at:root.appendingPathComponent("library"))
    let source = try #require(prepared.sourceURLs.values.first); try Data("changed".utf8).write(to:source)
    do { _ = try await store.importPreparedPDF(prepared); Issue.record("Modified source accepted") } catch { }
    #expect(try await store.snapshot().documents.allSatisfy { $0.status == .failed })
    await store.close()
    let recovered = try await LocalLibraryStore.open(at:root.appendingPathComponent("library"))
    #expect(try await recovered.snapshot().documents.allSatisfy { $0.status == .failed })
    await recovered.close()
    let path = root.appendingPathComponent("profiles.json")
    let profile = NativeScanProfile(name:"Feeder duplex",unit:3,resolution:300,pixelDataType:2,duplex:true)
    try NativeScanProfileStore.save([profile],to:path)
    #expect(try NativeScanProfileStore.load(from:path) == [profile])
    var invalid = profile; invalid.resolution = 0
    #expect(throws:LibraryError.self) { try NativeScanProfileStore.save([invalid],to:path) }
    #expect(try NativeScanProfileStore.load(from:path) == [profile])
    await store.close()
}
