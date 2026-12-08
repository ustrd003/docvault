import Foundation
import CryptoKit
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func packageOneNotesPreserveOriginalsHistoryManualMetadataAndRejectStaleSaves() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let store = try await LocalLibraryStore.open(at:root), note = try await store.createNote(title:"Fictional research",text:"oldbodyquartz")
    let original = try Data(contentsOf:await store.documentURL(note.id))
    let fields = FilingMetadata(filename:"Research.txt",title:"Manual title",tags:[],summary:"Keep manual summary")
    let approved = try await store.approve(note.id,fields:fields,expectedRevision:note.revision.id)
    let edited = try await store.saveNote(note.id,text:"newbodyzircon",expectedRevision:approved.revision.id)
    #expect(edited.approved == approved.approved && edited.sha256 == note.sha256)
    #expect(edited.note?.parentID == note.note?.id)
    #expect(try await store.noteContent(note.id).text == "newbodyzircon")
    do { _ = try await store.saveNote(note.id,text:"lost update",expectedRevision:approved.revision.id); Issue.record("Stale note save accepted") } catch LibraryError.staleRevision {}
    #expect(try Data(contentsOf:await store.documentURL(note.id)) == original)
    #expect(FileManager.default.fileExists(atPath:root.appendingPathComponent("documents/\(note.id)/\(note.note!.path)").path))
    await store.close()
    let reopened = try await LocalLibraryStore.open(at:root)
    #expect(try await reopened.noteContent(note.id).text == "newbodyzircon")
    #expect(try await reopened.document(note.id).approved == approved.approved)
    await reopened.close()
}
@Test func packageOneFTSSearchesExtractedTextTagsMetadataAndIncrementalNotesAndRebuilds() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), pdf = try makePDF(["nativepdfamethyst"])
    defer { try? FileManager.default.removeItem(at:root); try? FileManager.default.removeItem(at:pdf) }
    let store = try await LocalLibraryStore.open(at:root), record = try await store.importPDF(from:pdf)
    #expect(try await store.search("nativepdfamethyst") == [record.id])
    let configuration = ExtractionConfiguration(mode:.existingTextOnly)
    let token = try await store.beginProcessing(record.id,configuration:configuration)
    let extraction = DocumentExtractionResult(documentID:record.id,sourceSHA256:record.sha256,configuration:configuration,engine:"deterministic fixture",pages:[.init(number:1,text:"insidepdfopal")],startedAt:Date(),durationSeconds:0,status:.completed,warnings:[])
    let next = try await store.saveExtraction(record.id,extraction:extraction,token:token); try await store.finishExtractionOnly(record.id,token:next)
    try await store.saveDraft(record.id,draft:.init(filename:"Utility statement.pdf",title:"Electricity title",tags:["FictionalUtilities"],merchant:"FictionalCo",amount:.init(value:"123.45",currency:"USD")))
    let note = try await store.createNote(title:"Research journal",text:"Café oldbodyquartz")
    #expect(try await store.search("insidepdfopal") == [record.id])
    #expect(try await store.search("FictionalUtilities") == [record.id])
    #expect(try await store.search("FictionalCo 123") == [record.id])
    #expect(try await store.search("Electricity") == [record.id])
    #expect(try await store.search("cafe") == [note.id])
    _ = try await store.saveNote(note.id,text:"newbodyzircon",expectedRevision:note.revision.id)
    #expect(try await store.search("oldbodyquartz").isEmpty)
    #expect(try await store.search("newbodyzircon") == [note.id])
    #expect(try await store.search("\"; DROP TABLE documents;--").isEmpty)
    try await store.synchronizeSearchIndex(rebuild:true)
    #expect(try await store.search("insidepdfopal") == [record.id])
    await store.close()
    let reopened = try await LocalLibraryStore.open(at:root)
    #expect(try await reopened.search("newbodyzircon") == [note.id])
    await reopened.close()
}
@Test func packageOneSafeRichNoteRenderingRejectsEntitiesAndActiveContent() {
    let xml = """
      <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE en-note SYSTEM "https://example.invalid/never-fetch.dtd">
    <en-note><div>Hello <b>bold</b> <i>italic</i> &amp; text</div><script>secretactivecode</script><img src="https://example.invalid/never-fetch.png"/><en-crypt>ciphertext</en-crypt><a href="javascript:run()">passive label</a></en-note>
    """
    let content = SafeNoteReader.readENML(xml)
    #expect(content.text.contains("Hello") && content.text.contains("passive label"))
    #expect(content.runs.contains { $0.bold && $0.text == "bold" })
    #expect(content.runs.contains { $0.italic && $0.text == "italic" })
    #expect(!content.text.contains("secretactivecode") && !content.text.contains("ciphertext"))
    let entity = SafeNoteReader.readENML("<!DOCTYPE en-note [<!ENTITY e SYSTEM 'file:///private/secret'>]><en-note>&e;</en-note>")
    #expect(entity.warnings.contains { $0.contains("entity") })
}
@Test func packageOneMigratedNoteSearchEditingAndOriginalAttachmentAccess() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let seed = try await LocalLibraryStore.open(at:root); await seed.close()
    let id = UUID(), directory = root.appendingPathComponent("documents/\(id)"), enml = Data("<en-note><b>Migrated rich words</b><div>bodyberyl</div><en-media type=\"text/plain\" hash=\"test\"/></en-note>".utf8), attachment = Data("Fictional original attachment".utf8), archive = Data("Synthetic source archive".utf8)
    func hash(_ data:Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }
    let archiveHash = hash(archive), archivePath = "migrations/\(archiveHash)/source.enex"
    try FileManager.default.createDirectory(at:directory.appendingPathComponent("resources"),withIntermediateDirectories:true)
    try FileManager.default.createDirectory(at:root.appendingPathComponent("migrations/\(archiveHash)"),withIntermediateDirectories:true)
    try archive.write(to:root.appendingPathComponent(archivePath)); try enml.write(to:directory.appendingPathComponent("content.enml")); try attachment.write(to:directory.appendingPathComponent("resources/0.bin"))
    let resource = MigratedFile(path:"resources/0.bin",sha256:hash(attachment),bytes:Int64(attachment.count))
    var record = DocumentMetadata(id:id,originalFilename:"Fictional.enex",sourceFormat:"enml",fileSize:Int64(enml.count),sha256:hash(enml),importSource:"Evernote ENEX migration")
    record.status = .approved; record.storedFilePath = "content.enml"; record.approved = .init(filename:"content.enml",title:"Migrated note")
    record.migration = .init(exportSHA256:archiveHash,archivePath:archivePath,noteOrdinal:1,fingerprint:hash(enml),kind:.richNote,sourceCreated:"20261201T000000Z",sourceUpdated:"20261202T000000Z",sourceTags:["LegacyTag"],sourceAttributes:["source-url":"https://example.invalid/fictional"],resources:[.init(file:resource,mime:"text/plain",originalFilename:"../../Unsafe.txt",md5:nil,attributes:[:])],files:[.init(path:"content.enml",sha256:hash(enml),bytes:Int64(enml.count)),resource],potentialDuplicateIDs:[])
    try MetadataCodec.encode(record).write(to:directory.appendingPathComponent("metadata.json"))
    let store = try await LocalLibraryStore.open(at:root)
    #expect(try await store.noteContent(id).runs.contains { $0.bold })
    #expect(try await store.search("bodyberyl LegacyTag") == [id])
    let original = try await store.attachmentURL(id,index:0), exported = try await store.exportAttachment(id,index:0)
    defer { try? FileManager.default.removeItem(at:exported.deletingLastPathComponent()) }
    #expect(try Data(contentsOf:exported) == attachment)
    #expect(exported.deletingLastPathComponent().lastPathComponent.hasPrefix("DocVault-Attachment-"))
    try Data("edited external copy".utf8).write(to:exported)
    #expect(try Data(contentsOf:original) == attachment)
    _ = try await store.saveNote(id,text:"Edited bodyspinel",expectedRevision:record.revision.id)
    #expect(try Data(contentsOf:directory.appendingPathComponent("content.enml")) == enml)
    #expect(try await store.document(id).approved == record.approved)
    #expect(try await store.search("bodyspinel") == [id])
    await store.close()
}
