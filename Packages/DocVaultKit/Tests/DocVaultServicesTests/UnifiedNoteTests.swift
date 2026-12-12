import Foundation
import AppKit
import CryptoKit
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test @MainActor func p4RichEditorRoundTripsStylesTableAndAttachmentWithoutActiveContent() throws {
    let asset=try RichNoteEditing.newAsset(name:"synthetic.txt",mime:"text/plain",data:Data("synthetic attachment".utf8))
    let source=RichNoteDocument(enml:"<en-note><h1>Recipe</h1><table><tr><td><b>Carrots</b></td><td>2 cups</td></tr></table><p style='color:#aa0000'>Red text</p><en-media type='text/plain' hash='\(asset.md5)'/><script>blockedactive</script><img src='https://outside.invalid/image'/></en-note>",text:"",assets:[asset])
    let attributed=try RichNoteEditing.decode(source)
    #expect(attributed.string.contains("Carrots") && !attributed.string.contains("blockedactive"))
    let edited=try RichNoteEditing.encode(attributed,assets:[asset])
    #expect(edited.enml.contains("<table") && edited.enml.contains(asset.md5))
    #expect(edited.enml.contains("font-weight:bold") && edited.enml.contains("#aa0000"))
    #expect(!edited.enml.contains("outside.invalid") && !edited.enml.contains("script"))
    #expect(try RichNoteEditing.decode(edited).string.contains("Carrots"))
}

@Test func p4ImportedNotesInlinePDFsKeepPlacementSourcesAndRevisionHistory() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent("MigrationTestLibraries/\(UUID())")
    defer { try? FileManager.default.removeItem(at:root) }
    let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
    let store=try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let notebook=try await store.createNotebook(name:"P4 fixtures")
    _ = try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id))
    let record=try #require(await store.snapshot().documents.first)
    let original=try Data(contentsOf:await store.documentURL(record.id)),document=try await store.editableNote(record.id)
    let edited=RichNoteDocument(enml:"<en-note><p><b>Edited rich body</b></p></en-note>",text:"Edited rich body",assets:document.assets)
    let saved=try await store.saveNote(record.id,text:edited.text,expectedRevision:record.revision.id,rich:edited)
    #expect(saved.approved == record.approved && saved.migration == record.migration && saved.schemaVersion == 3)
    #expect(try await store.editableNote(record.id) == edited)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    do { _ = try await store.saveNote(record.id,text:edited.text,expectedRevision:record.revision.id,rich:edited);Issue.record("Stale rich save accepted") } catch LibraryError.staleRevision {}
    for (index,resource) in (record.migration?.resources ?? []).enumerated() where resource.file != nil { #expect(try LocalLibraryStore.checksum(of:await store.attachmentURL(record.id,index:index)) == resource.file?.sha256) }
    #expect(try await store.richNotePreview(record.id,original:true).html.contains("<body>"))
    await store.close()
    let reopened=try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    #expect(try await reopened.editableNote(record.id) == edited)
    await reopened.close()
}

@Test func p4RichPublicationBackupRestoreAndCorruptAssetRejection() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),root=base.appendingPathComponent("library")
    defer { try? FileManager.default.removeItem(at:base) }
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store=try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("device"))
    let bytes=Data("verified synthetic attachment".utf8)
    let asset=RichNoteAsset(name:"sample.txt",mime:"text/plain",sha256:ProductionLibraryFiles.hash(bytes),md5:md5Hex(bytes),data:bytes)
    let content=RichNoteDocument(enml:"<en-note><b>Rich note</b><en-media hash='\(asset.md5)' type='text/plain'/></en-note>",text:"Rich note",assets:[asset])
    let initial=try await store.createNote(title:"Rich fixture",text:content.text,rich:content)
    let saved=try await store.approve(initial.id,fields:initial.editableFields,expectedRevision:initial.revision.id)
    #expect(saved.schemaVersion == 3 && saved.note?.schemaVersion == 2)
    let edited=try await store.saveNote(saved.id,text:content.text,expectedRevision:saved.revision.id,rich:content)
    #expect(edited.note?.parentID == saved.note?.id)
    #expect(try await store.richNoteAsset(saved.id,assetID:asset.id).0 == bytes)
    let damaged=RichNoteAsset(name:"sample.txt",mime:"text/plain",sha256:asset.sha256,md5:asset.md5,data:Data("wrong bytes".utf8))
    do { _ = try await store.saveNote(saved.id,text:content.text,expectedRevision:edited.revision.id,rich:.init(enml:content.enml,text:content.text,assets:[damaged]));Issue.record("Corrupt attachment saved") } catch LibraryError.integrityFailure {}
    #expect(try await store.document(saved.id).revision == edited.revision)
    let backups=base.appendingPathComponent("backups");try FileManager.default.createDirectory(at:backups,withIntermediateDirectories:true)
    let backup=try await store.backup(to:backups),restoredRoot=base.appendingPathComponent("restored")
    _ = try LibraryBackupService.restore(backup,toNewLibrary:restoredRoot)
    let restored=try await LocalLibraryStore.openProduction(at:restoredRoot,localState:base.appendingPathComponent("restored-device"))
    #expect(try await restored.editableNote(saved.id) == content)
    #expect(try await restored.richNoteAsset(saved.id,assetID:asset.id).0 == bytes)
    await restored.close();await store.close()
}

@Test func p4LazyPDFPagesKeepOrderAndRenderOnDemand() async throws {
    let url=try makePDF(["First synthetic page","Second synthetic page"])
    defer { try? FileManager.default.removeItem(at:url) }
    let data=try Data(contentsOf:url),hash=md5Hex(data)
    let resource=MigratedResource(file:.init(path:"resources/0.pdf",sha256:ProductionLibraryFiles.hash(data),bytes:Int64(data.count)),mime:"application/pdf",originalFilename:"synthetic.pdf",md5:hash,attributes:[:])
    let enml="<en-note><p>Before attachment</p><en-media hash='\(hash)' type='application/pdf'/><p>After attachment</p></en-note>"
    let preview=try SafeENMLRenderer.render(enml,resources:[resource],pdfs:[hash:.init(url:url,sha256:resource.file!.sha256)])
    #expect(preview.pdfPages.count == 2 && preview.html.components(separatedBy:"loading=\"lazy\"").count == 3)
    #expect(!preview.html.contains("Preview attachment"))
    #expect(try SafeENMLRenderer.render(enml,resources:[resource]).html.contains("Preview attachment"))
    #expect(preview.html.range(of:"Before attachment")!.lowerBound < preview.html.range(of:"loading=\"lazy\"")!.lowerBound)
    #expect(preview.html.range(of:"After attachment")!.lowerBound > preview.html.range(of:"loading=\"lazy\"")!.lowerBound)
    #expect(!preview.html.contains(url.path) && preview.html.contains("script-src 'none'") && preview.html.contains("object-src 'none'"))
    let page=try #require(preview.pdfPages.values.first)
    #expect(await InlinePDFRenderer.shared.image(page,key:UUID().uuidString) != nil)
    #expect(try LocalLibraryStore.checksum(of:url) == resource.file?.sha256)
    let invalid=try SafeENMLRenderer.render(enml,resources:[resource],pdfs:[hash:.init(data:data,sha256:String(repeating:"0",count:64))])
    #expect(await InlinePDFRenderer.shared.image(try #require(invalid.pdfPages.values.first),key:UUID().uuidString) == nil)
}

private func md5Hex(_ data:Data) -> String { Insecure.MD5.hash(data:data).map { String(format:"%02x",$0) }.joined() }

@Test func p4ConcurrentRichEditsRetainTheWinningRevisionAndRejectStalePublication() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),root=base.appendingPathComponent("library")
    defer { try? FileManager.default.removeItem(at:base) }
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let first=try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("first-device"))
    let content=RichNoteDocument(enml:"<en-note><b>Original body</b></en-note>",text:"Original body")
    let pending=try await first.createNote(title:"Concurrent rich note",text:content.text,rich:content)
    let saved=try await first.approve(pending.id,fields:pending.editableFields,expectedRevision:pending.revision.id)
    let second=try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("second-device"))
    let left=RichNoteDocument(enml:"<en-note><b>Mac A edit</b></en-note>",text:"Mac A edit")
    let winner=try await first.saveNote(saved.id,text:left.text,expectedRevision:saved.revision.id,rich:left)
    do { _ = try await second.saveNote(saved.id,text:content.text,expectedRevision:saved.revision.id,rich:content);Issue.record("Concurrent rich save overwrote the winner") } catch LibraryStorageError.conflict {}
    let actual=try MetadataCodec.decode(Data(contentsOf:root.appendingPathComponent("documents/\(saved.id)/metadata.json")))
    #expect(actual.revision == winner.revision)
    #expect(try await first.editableNote(saved.id) == left)
    #expect(try LocalLibraryStore.checksum(of:await first.documentURL(saved.id)) == saved.sha256)
    await second.close();await first.close()
}

@Test @MainActor func p4ImageEditingAndPortableExportRetainVerifiedBytes() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let bitmap=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:4,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
    bitmap.setColor(.blue,atX:0,y:0)
    let png=try #require(bitmap.representation(using:.png,properties:[:]))
    let asset=try RichNoteEditing.newAsset(name:"synthetic-image.png",mime:"image/png",data:png)
    let source=RichNoteDocument(enml:"<en-note><p>Before picture</p><en-media hash='\(asset.md5)' type='image/png'/><p>After picture</p></en-note>",text:"Before picture [image] After picture",assets:[asset])
    let editor=try RichNoteEditing.decode(source)
    let attachment=try #require(editor.attribute(.attachment,at:(editor.string as NSString).range(of:"\u{FFFC}").location,effectiveRange:nil) as? RichAssetTextAttachment)
    #expect(attachment.bounds.width/attachment.bounds.height == 2)
    let encoded=try RichNoteEditing.encode(editor,assets:[asset])
    let store=try await LocalLibraryStore.open(at:root)
    let record=try await store.createNote(title:"Portable image fixture",text:encoded.text,rich:encoded)
    let before=try Data(contentsOf:await store.documentURL(record.id))
    let export=try await store.exportPortableNote(record.id)
    struct Export:Decodable { let metadata:DocumentMetadata;let content:RichNoteDocument }
    let decoder=JSONDecoder();decoder.dateDecodingStrategy = .iso8601
    let restored=try decoder.decode(Export.self,from:export)
    #expect(restored.content.assets.first?.data == png)
    #expect(restored.content.assets.first?.sha256 == ProductionLibraryFiles.hash(png))
    #expect(restored.metadata.revision == record.revision && restored.content.enml == encoded.enml)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == before)
    await store.close()
}
