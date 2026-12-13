import Foundation
import CryptoKit
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func bufferedENEXDecodingPreservesBytesHashesAndRejectsBadPadding() throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:base) }
    let bytes=Data((0..<262145).map { UInt8($0 % 251) })
    let md5=Insecure.MD5.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
    let source=base.appendingPathComponent("Synthetic.enex")
    let encoded=bytes.base64EncodedString(options:.lineLength64Characters)
    let xml="<en-export><note><title>Synthetic</title><content><![CDATA[<en-note>Attachment</en-note>]]></content><resource><data encoding='base64' hash='\(md5)'>\(encoded)</data><mime>application/octet-stream</mime></resource></note></en-export>"
    try Data(xml.utf8).write(to:source)
    let work=base.appendingPathComponent("work"); try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    let parsed=try ENEXMigrationParser.parse(source,into:work,cancelled:{false})
    #expect(!parsed.notes[0].invalid)
    #expect(parsed.attachmentWriteCount == 4)
    #expect(try Data(contentsOf:work.appendingPathComponent("1/resources/1.bin")) == bytes)
    #expect(parsed.notes[0].resources[0].md5 == md5)
    let inspection=try ENEXInspector.inspect(source); defer { inspection.removeTemporaryResults() }
    let resource=try inspection.note(0).resources[0]
    #expect(resource.decodedBytes == bytes.count && resource.decodedMD5 == md5)
    #expect(try Data(contentsOf:source) == Data(xml.utf8))
    let bad=base.appendingPathComponent("bad.enex")
    try Data(xml.replacingOccurrences(of:encoded,with:encoded+"AAAA").utf8).write(to:bad)
    let badWork=base.appendingPathComponent("bad-work"); try FileManager.default.createDirectory(at:badWork,withIntermediateDirectories:true)
    #expect(try ENEXMigrationParser.parse(bad,into:badWork,cancelled:{false}).notes[0].invalid)
}

@Test func batchSimpleImportPreservesEditedMappingsAndResumesEachExport() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), state=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.open(at:root,fault:nil,localState:state)
    let sources=try ["One","Two"].map { name -> URL in
        let url=base.appendingPathComponent(name+".enex")
        try Data("<en-export><note><title>\(name)</title><content><![CDATA[<en-note>Fictional \(name)</en-note>]]></content></note></en-export>".utf8).write(to:url)
        return url
    }
    let originals=try sources.map { try Data(contentsOf:$0) }
    let service=try await ENEXMigrationWizardService.activeImport(store:store)
    try await service.addSources(sources)
    var plan=await service.currentPlan()
    #expect(plan.notebooks.map(\.name) == ["One","Two"])
    plan.notebooks[0].name="Edited One"; plan.notebooks[1].name="Edited Two"
    for i in plan.exports.indices { plan.exports[i].tagPolicy = .preserveDistinctSpellings }
    try await service.updateDraft(plan); _ = try await service.review(); try await service.confirm(destinationLibraryID:plan.libraryID)
    let paused=try await service.execute(retryFailed:true,cancelled:{true})
    #expect(paused.exports.count == 2)
    await service.close()
    let resumed=try await ENEXMigrationWizardService.activeImport(store:store,resume:plan.id)
    let done=try await resumed.execute(retryFailed:true)
    #expect(done.exports.allSatisfy { $0.error == nil && $0.counts?.imported == 1 })
    let snapshot=try await store.snapshot()
    #expect(snapshot.documents.count == 2)
    for i in plan.exports.indices {
        #expect(snapshot.notebooks.contains { $0.id == plan.exports[i].targetNotebookID && $0.name == "Edited \(i == 0 ? "One" : "Two")" })
        #expect(snapshot.documents.contains { $0.approved?.notebookID == plan.exports[i].targetNotebookID })
    }
    #expect(try await resumed.execute(retryFailed:true).exports.allSatisfy { $0.counts?.imported == 0 })
    #expect(try await store.snapshot().documents.count == 2)
    #expect(try sources.map { try Data(contentsOf:$0) } == originals)
    await resumed.close()
}

@Test func inspectionBatchBoundariesPreserveWhitespacePaddingAndDiagnostics() throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:base) }
    for size in [1,2,3,49151,49152,49153] {
        let bytes=Data(repeating:123,count:size)
        let md5=Insecure.MD5.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
        let encoded=bytes.base64EncodedString(options:.lineLength64Characters).replacingOccurrences(of:"\r\n",with:"\n\u{2003}")
        let url=base.appendingPathComponent("synthetic.enex")
        func inspect(_ data:String) throws -> ENEXResource {
            try Data("<en-export><note><title>Synthetic</title><content><![CDATA[<en-note>Test</en-note>]]></content><resource><data encoding='base64'>\(data)</data><mime>application/octet-stream</mime></resource></note></en-export>".utf8).write(to:url)
            let report=try ENEXInspector.inspect(url); defer { report.removeTemporaryResults() }
            return try report.note(0).resources[0]
        }
        let valid=try inspect(encoded)
        #expect(valid.decodedBytes == size && valid.decodedMD5 == md5)
        #expect(valid.warnings.isEmpty)
        if size == 1 {
            let bad=try inspect(encoded+"AAAA")
            #expect(bad.warnings.contains("Malformed base64 resource."))
            #expect(bad.decodedMD5 == nil)
        }
    }
}
