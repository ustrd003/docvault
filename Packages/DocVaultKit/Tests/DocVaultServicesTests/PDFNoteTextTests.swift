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

@Test func directPDFRichCommentaryPreservesSectionsAndOriginal() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),pdf=try makePDF(["Synthetic commentary PDF"])
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:pdf) }
    var store=try await LocalLibraryStore.open(at:root)
    let imported=try await store.importPDF(from:pdf)
    let original=try Data(contentsOf:await store.documentURL(imported.id))
    var fields=PDFNoteText(before:"Legacy above",after:"Legacy below")
    try fields.setSection(.init(enml:"<en-note><p><b>boldquartz</b></p><ul><li>bulletquartz</li></ul><en-todo checked=\"true\"/>checkquartz</en-note>",text:"boldquartz\nbulletquartz\ncheckquartz"),before:true)
    #expect(fields.after == "Legacy below")
    let saved=try await store.saveNote(imported.id,text:fields.document.text,expectedRevision:imported.revision.id,rich:fields.document)
    await store.close();store=try await LocalLibraryStore.open(at:root)
    var reopened=try PDFNoteText(document:await store.editableNote(saved.id))
    #expect(reopened.section(before:true).enml.contains("<b>boldquartz</b>") && reopened.section(before:true).enml.contains("checked=\"true\""))
    #expect(reopened.after == "Legacy below")
    let preservedAbove=reopened.section(before:true).enml
    try reopened.setSection(.init(enml:"<en-note><i>belowquartz</i><ol><li>numberquartz</li></ol></en-note>",text:"belowquartz\nnumberquartz"),before:false)
    #expect(reopened.section(before:true).enml == preservedAbove)
    _ = try await store.saveNote(saved.id,text:reopened.document.text,expectedRevision:saved.revision.id,rich:reopened.document)
    #expect(try await store.search("boldquartz").contains(saved.id))
    #expect(try await store.search("belowquartz").contains(saved.id))
    #expect(try Data(contentsOf:await store.documentURL(saved.id)) == original)
    #expect(throws:(any Error).self) { try PDFNoteText(document:.init(enml:"<en-note><div title=\"docvault-pdf-before\"><script>unsafe</script></div><div title=\"docvault-pdf-after\"></div></en-note>",text:"unsafe")) }
    await store.close()
}

@Test func freshNativePDFCommentaryPreviewAndReopen() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),pdf=try makePDF(["Synthetic fresh PDF one","Synthetic fresh PDF two"])
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:pdf) }
    var store=try await LocalLibraryStore.open(at:root)
    let record=try await store.importPDF(from:pdf)
    #expect(record.note == nil && record.approved == nil)
    let original=try Data(contentsOf:await store.documentURL(record.id))
    let empty=PDFNoteText()
    for before in [true,false] {
        _ = try await store.richNotePreview(record.id,draftENML:empty.section(before:before).enml,editingSupport:true)
    }
    await #expect(throws:LibraryError.invalidState) { _ = try await store.richNotePreview(record.id,original:true,draftENML:"<en-note/>") }
    let body=PDFNoteText(before:"Above quartz",after:"Below quartz").document
    let saved=try await store.saveNote(record.id,text:body.text,expectedRevision:record.revision.id,rich:body)
    await store.close();store=try await LocalLibraryStore.open(at:root)
    #expect(try await store.editableNote(record.id) == body)
    _ = try await store.richNotePreview(record.id,draftENML:PDFNoteText(document:body).section(before:false).enml,editingSupport:true)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    await #expect(throws:LibraryError.staleRevision) { _ = try await store.saveNote(saved.id,text:"stale",expectedRevision:record.revision.id) }
    await store.close()
}
