import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func directPDFNoteTextPreservesOriginalAndRejectsStaleEdits() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),pdf=try makePDF(["Fictional original PDF page one", "Original page two"])
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:pdf) }
    var store=try await LocalLibraryStore.open(at:root)
    let imported=try await store.importPDF(from:pdf)
    let approved=try await store.approve(imported.id,fields:imported.editableFields,expectedRevision:imported.revision.id)
    let path=try await store.documentURL(approved.id),bytes=try Data(contentsOf:path)
    let text=PDFNoteText(before:"Above <PDF> & text",after:"Below PDF\nsecond line")
    #expect(try PDFNoteText(document:text.document) == text)
    #expect(try await store.editableNote(approved.id) == PDFNoteText().document)
    let saved=try await store.saveNote(approved.id,text:text.document.text,expectedRevision:approved.revision.id,rich:text.document)
    #expect(saved.id == approved.id && saved.sha256 == approved.sha256 && saved.approved == approved.approved)
    #expect(try await store.documentURL(saved.id) == path)
    #expect(try Data(contentsOf:path) == bytes)
    #expect(try await store.search("second line") == [saved.id])
    await #expect(throws:LibraryError.staleRevision) { _ = try await store.saveNote(saved.id,text:"stale",expectedRevision:approved.revision.id) }
    await store.close();store=try await LocalLibraryStore.open(at:root)
    #expect(try PDFNoteText(document:await store.editableNote(saved.id)) == text)
    #expect(try await store.document(saved.id).note?.id == saved.note?.id)
    #expect(try Data(contentsOf:await store.documentURL(saved.id)) == bytes)
    await store.close()
}
