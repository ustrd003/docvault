import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func attachmentPresentationDefaultsAndSafeFileControls() throws {
    let file = MigratedFile(path:"resources/opaque",sha256:String(repeating:"a",count:64),bytes:10)
    let pdf = MigratedResource(file:file,mime:"application/pdf",originalFilename:"Bill <original>.pdf",md5:String(repeating:"b",count:32),attributes:[:])
    var image = pdf; image.mime = "image/png"
    #expect(NoteAttachmentPresentation.defaultAttachment(kind:.pdf,resources:[pdf],hasEditedNote:false) == 0)
    #expect(NoteAttachmentPresentation.defaultAttachment(kind:.image,resources:[image],hasEditedNote:false) == 0)
    #expect(NoteAttachmentPresentation.defaultAttachment(kind:.composite,resources:[pdf],hasEditedNote:false) == nil)
    #expect(NoteAttachmentPresentation.defaultAttachment(kind:.pdf,resources:[pdf],hasEditedNote:true) == nil)
    #expect(NoteAttachmentPresentation.defaultAttachment(kind:.composite,resources:[pdf,image],hasEditedNote:false) == nil)
    #expect(!NoteAttachmentPresentation.supportsInline("text/html"))
    let enml = "<en-note><p>Keep formatted text</p><en-media hash='\(pdf.md5!)' type='application/pdf'/><a href='https://outside.invalid'>External</a></en-note>"
    let preview = try SafeENMLRenderer.render(enml,resources:[pdf])
    #expect(preview.html.contains("Bill &lt;original&gt;.pdf — Preview attachment"))
    #expect(preview.attachments.count == 1 && preview.attachments.values.first == 0)
    #expect(!preview.html.contains("https://outside") && !preview.html.contains(file.path))
    #expect(preview.html.contains("<p>Keep formatted text</p>"))
    var missing = pdf; missing.file = nil
    #expect(try SafeENMLRenderer.render(enml,resources:[missing]).html.contains("Missing archived attachment"))
    var unsupported = pdf; unsupported.mime = "application/octet-stream"
    #expect(try SafeENMLRenderer.render(enml,resources:[unsupported]).html.contains("no safe inline preview"))
    #expect(try SafeENMLRenderer.render(enml,resources:[pdf,pdf]).attachments.isEmpty) // Ambiguous hashes never choose arbitrarily.
}

@Test func attachmentPreviewUsesExistingImportsWithoutChangingLibrary() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("MigrationTestLibraries/\(UUID())")
    defer { try? FileManager.default.removeItem(at:root) }
    let source = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let notebook = try await store.createNotebook(name:"Synthetic attachment viewing")
    #expect(try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id)).imported == 1)
    let record = try #require(await store.snapshot().documents.first)
    let before = try LibraryBackupService.inventory(root)
    let preview = try await store.richNotePreview(record.id)
    #expect(preview.html.contains("<table") && preview.images.count == 1)
    let copy = try await store.exportAttachment(record.id,index:0)
    defer { try? FileManager.default.removeItem(at:copy.deletingLastPathComponent()) }
    #expect(try LocalLibraryStore.checksum(of:copy) == record.migration?.resources[0].file?.sha256)
    #expect(try LibraryBackupService.inventory(root) == before)
    #expect(try await store.document(record.id).revision == record.revision)
    await store.close()
}
