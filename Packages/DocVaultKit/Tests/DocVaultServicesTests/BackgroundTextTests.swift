import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private actor DeterministicBackgroundExtractor:BackgroundTextExtracting {
    var calls:[Int]=[]
    func page(_ input:BackgroundPageInput,number:Int,cancellation:ExtractionCancellation,progress:@escaping @Sendable(ExtractionProgress)->Void) async throws -> BackgroundPageOutput {
        calls.append(number)
        return .init(page:.init(number:number,text:"backgroundquartz page \(number)",method:.ocr,status:.completed),totalPages:2)
    }
}
@Test func backgroundTextResumesDeduplicatesRebuildsAndPreservesAuthority() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),pdf=try makePDF(["",""])
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:pdf) }
    var store=try await LocalLibraryStore.open(at:root)
    let first=try await store.importPDF(from:pdf),second=try await store.importPDF(from:pdf,retainDuplicate:true)
    let original=try Data(contentsOf:await store.documentURL(first.id)),before=try MetadataCodec.encode(await store.document(first.id))
    let worker=DeterministicBackgroundExtractor()
    #expect(try await store.backgroundTextStatus().paused)
    try await store.setBackgroundTextPaused(false)
    _ = try await store.runBackgroundTextStep(extractor:worker)
    #expect(await worker.calls == [1])
    try await store.setBackgroundTextPaused(true)
    _ = try await store.runBackgroundTextStep(extractor:worker)
    #expect(await worker.calls == [1])
    await store.close();store=try await LocalLibraryStore.open(at:root)
    #expect(try await store.backgroundTextStatus().paused)
    try await store.setBackgroundTextPaused(false)
    _ = try await store.runBackgroundTextStep(extractor:worker)
    #expect(await worker.calls == [1,2])
    #expect(try await store.backgroundTextStatus().completed == 1)
    #expect(try await store.search("backgroundquartz") == Set([first.id,second.id]))
    try await store.synchronizeSearchIndex(rebuild:true)
    _ = try await store.runBackgroundTextStep(extractor:worker)
    #expect(await worker.calls == [1,2])
    #expect(try await store.search("backgroundquartz").count == 2)
    #expect(try Data(contentsOf:await store.documentURL(first.id)) == original)
    #expect(try MetadataCodec.encode(await store.document(first.id)) == before)
    await store.close()
}
@Test func backgroundTextRecognitionAndPortablePreferences() throws {
    let xml="<recoIndex objID='abc'><item><t w='30'>wrong</t><t w='90'>quartz</t></item><item><t>recipe</t></item></recoIndex>"
    #expect(EvernoteRecognitionText.read(xml,resourceMD5:"ABC") == "quartz recipe")
    #expect(EvernoteRecognitionText.read(xml,resourceMD5:"other") == nil)
    #expect(EvernoteRecognitionText.read("<!DOCTYPE recoIndex SYSTEM 'file:///secret'>"+xml,resourceMD5:"abc") == nil)
    #expect(EvernoteRecognitionText.read("<recoIndex><item>",resourceMD5:nil) == nil)
    let pref=NotebookListPreference(sort:.modified,display:"compact")
    #expect(try JSONDecoder().decode(NotebookListPreference.self,from:JSONEncoder().encode(pref)) == pref)
    #expect(!NotebookListPreference(sort:.title,display:"unknown").valid)
    #expect(NotebookListPreference.key(library:UUID(),notebook:UUID()) != NotebookListPreference.key(library:UUID(),notebook:UUID()))
}
private struct FailingBackgroundExtractor:BackgroundTextExtracting {
    func page(_ input:BackgroundPageInput,number:Int,cancellation:ExtractionCancellation,progress:@escaping @Sendable(ExtractionProgress)->Void) async throws -> BackgroundPageOutput { throw PDFExtractionError.unreadable }
}
@Test func backgroundTextWaitsRetriesAndIndexesNativeTextWithoutOCR() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),pdf=try makePDF(["",""]),native=try makePDF(["This fictional document contains nativeamethyst searchable text with enough meaningful words to pass quality assessment."])
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:pdf);try? FileManager.default.removeItem(at:native) }
    let store=try await LocalLibraryStore.open(at:root),record=try await store.importPDF(from:pdf),nativeRecord=try await store.importPDF(from:native)
    #expect(try await store.search("nativeamethyst") == [nativeRecord.id])
    let path=try await store.documentURL(record.id),saved=path.appendingPathExtension("held")
    try FileManager.default.moveItem(at:path,to:saved)
    try await store.setBackgroundTextPaused(false)
    _ = try await store.runBackgroundTextStep(extractor:FailingBackgroundExtractor())
    #expect(try await store.backgroundTextStatus().waiting == 1)
    try FileManager.default.moveItem(at:saved,to:path)
    try await store.retryBackgroundTextFailures()
    _ = try await store.runBackgroundTextStep(extractor:FailingBackgroundExtractor())
    #expect(try await store.backgroundTextStatus().failed == 1)
    let worker=DeterministicBackgroundExtractor()
    _ = try await store.runBackgroundTextStep(extractor:worker)
    #expect(await worker.calls.isEmpty)
    try await store.retryBackgroundTextFailures()
    _ = try await store.runBackgroundTextStep(extractor:worker)
    _ = try await store.runBackgroundTextStep(extractor:worker)
    #expect(await worker.calls == [1,2])
    let a=DocumentMetadata(originalFilename:"Zebra",sourceFormat:"txt",fileSize:0,sha256:"a",importSource:"synthetic",originalCreatedAt:Date(timeIntervalSince1970:1))
    let b=DocumentMetadata(originalFilename:"Alpha",sourceFormat:"txt",fileSize:0,sha256:"b",importSource:"synthetic",originalCreatedAt:Date(timeIntervalSince1970:2))
    #expect(DocumentSortOrder.created.sorted([a,b]).map(\.id) == [b.id,a.id])
    #expect(DocumentSortOrder.title.sorted([a,b]).map(\.id) == [b.id,a.id])
    await store.close()
}
