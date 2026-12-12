import Foundation
import AppKit
import WebKit
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func inlineEditingDraftRecoveryAndConflictPreserveOriginals() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    var store=try await LocalLibraryStore.open(at:root)
    let record=try await store.createNote(title:"Inline synthetic",text:"originalquartz")
    let original=try Data(contentsOf:await store.documentURL(record.id))
    let document=RichNoteDocument(enml:"<en-note><table style=\"border:2px solid red\"><tr><td>editedamethyst</td></tr></table></en-note>",text:"editedamethyst",assets:[])
    try await store.retainInlineDraft(record.id,draft:.init(revision:record.revision.id,document:document))
    #expect(try await store.noteContent(record.id).text == "originalquartz")
    await store.close();store=try await LocalLibraryStore.open(at:root)
    let draft=try #require(await store.inlineDraft(record.id))
    #expect(draft.document.enml == document.enml && draft.revision == record.revision.id)
    let winner=try await store.saveNote(record.id,text:"other revision",expectedRevision:record.revision.id)
    await #expect(throws:LibraryError.staleRevision) { _ = try await store.saveNote(record.id,text:document.text,expectedRevision:draft.revision,rich:document) }
    #expect(try await store.inlineDraft(record.id)?.document.enml == document.enml)
    #expect(try await store.document(record.id).revision.id == winner.revision.id)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    await store.close()
}
@Test @MainActor func inlineEditingKeepsWebLayoutMediaAndScriptIsolation() async throws {
    _ = NSApplication.shared
    let hash=String(repeating:"a",count:32)
    let pdf=try makePDF(["Synthetic inline PDF", "Second page"])
    defer { try? FileManager.default.removeItem(at:pdf) }
    let bytes=try Data(contentsOf:pdf)
    let resource=MigratedResource(file:.init(path:"resources/0.bin",sha256:ProductionLibraryFiles.hash(bytes),bytes:Int64(bytes.count)),mime:"application/pdf",originalFilename:"Synthetic.pdf",md5:hash,attributes:[:])
    let enml="<en-note><h2 style=\"color:red\">Recipe</h2><table style=\"border:2px solid red;padding:8px\"><tr><td>Fictional</td></tr></table><p><b><en-media hash=\"\(hash)\" type=\"application/pdf\"/></b></p></en-note>"
    let preview=try SafeENMLRenderer.render(enml,resources:[resource],pdfs:[hash:InlinePDFSource(data:bytes,sha256:ProductionLibraryFiles.hash(bytes))],editingSupport:true)
    #expect(preview.editingMedia.count == 1)
    let view=OfflineRichNoteWebView(preview:preview,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if view.previewReady || view.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(view.configuration.defaultWebpagePreferences.allowsContentJavaScript == false)
    #expect(view.previewReady)
    let value=try await view.flushInlineEditor()
    #expect(value.0.contains("border:2px solid red") && value.0.contains("padding:8px") && value.0.contains(hash))
    #expect(!value.0.contains("docvault-note:") && !value.0.contains("data-docvault"))
    _ = try SafeENMLRenderer.render(value.0)
    let before=try await view.evaluateJavaScript("document.querySelector('table').getBoundingClientRect().width",in:nil,contentWorld:.defaultClient) as? Double
    _ = try await view.evaluateJavaScript("document.querySelector('td').appendChild(document.createTextNode(' edited'));true",in:nil,contentWorld:.defaultClient)
    let edited=try await view.flushInlineEditor()
    #expect(edited.0.contains("Fictional edited"))
    let after=try await view.evaluateJavaScript("document.querySelector('table').getBoundingClientRect().width",in:nil,contentWorld:.defaultClient) as? Double
    #expect(before != nil && after != nil)
    let unsafe=try SafeENMLRenderer.render("<en-note><script>window.untrustedRan=true</script><p>Safe</p></en-note>",editingSupport:true)
    #expect(!unsafe.html.contains("window.untrustedRan"))
    view.stopLoading()
}
