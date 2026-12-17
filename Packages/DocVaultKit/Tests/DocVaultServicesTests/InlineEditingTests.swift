import Foundation
import CryptoKit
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
    try await store.retainInlineDraft(record.id,draft:.init(documentID:record.id,libraryID:try await store.snapshot().libraryID,revision:record.revision.id,document:document))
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
    let pdfOnly=try SafeENMLRenderer.render("<en-note><en-media hash='\(hash)' type='application/pdf'/></en-note>",resources:[resource],pdfs:[hash:InlinePDFSource(data:bytes,sha256:ProductionLibraryFiles.hash(bytes))],editingSupport:true)
    let only=OfflineRichNoteWebView(preview:pdfOnly,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if only.previewReady || only.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    let places=try await only.evaluateJavaScript("document.querySelector('[data-docvault-root]').querySelectorAll(':scope > p').length",in:nil,contentWorld:.defaultClient) as? Int
    #expect(places == 2)
    _ = try await only.evaluateJavaScript("document.querySelector('[data-docvault-root] > p').textContent='New PDF note text';true",in:nil,contentWorld:.defaultClient)
    let pdfEdit=try await only.flushInlineEditor()
    #expect(pdfEdit.0.contains("New PDF note text") && pdfEdit.0.contains(hash))
    only.stopLoading()
    let bitmap=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:20,pixelsHigh:10,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
    bitmap.bitmapData?.initialize(repeating:0,count:bitmap.bytesPerRow*bitmap.pixelsHigh)
    let png=try #require(bitmap.representation(using:.png,properties:[:])),imageHash=Insecure.MD5.hash(data:png).map { String(format:"%02x",$0) }.joined()
    let imagePreview=try SafeENMLRenderer.render("<en-note><en-media hash='\(imageHash)' type='image/png' width='20'/></en-note>",images:[imageHash:png],editingSupport:true)
    let imageView=OfflineRichNoteWebView(preview:imagePreview,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if imageView.previewReady || imageView.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    let imagePlaces=try await imageView.evaluateJavaScript("document.querySelector('[data-docvault-root]').querySelectorAll(':scope > p').length",in:nil,contentWorld:.defaultClient) as? Int
    #expect(imagePlaces == 2)
    _ = try await imageView.evaluateJavaScript("const lines=document.querySelector('[data-docvault-root]').querySelectorAll(':scope > p');lines[0].textContent='Above image';lines[1].textContent='Below image';true",in:nil,contentWorld:.defaultClient)
    let imageEdit=try await imageView.flushInlineEditor()
    #expect(imageEdit.0.contains("Above image") && imageEdit.0.contains("Below image") && imageEdit.0.contains(imageHash))
    #expect(!imageEdit.0.contains("docvault-note:"))
    imageView.stopLoading()
}

@Test func inlineEditingRejectsForeignDraftsAndPreservesLegacyRecoveryBytes() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let store=try await LocalLibraryStore.open(at:root)
    let a=try await store.createNote(title:"A",text:"first original"),b=try await store.createNote(title:"B",text:"second original")
    let library=try await store.snapshot().libraryID
    let document=RichNoteDocument(enml:"<en-note>Only A</en-note>",text:"Only A",assets:[])
    let draft=InlineNoteDraft(documentID:a.id,libraryID:library,revision:a.revision.id,document:document)
    try await store.retainInlineDraft(a.id,draft:draft)
    await #expect(throws:LibraryError.staleRevision) { try await store.retainInlineDraft(b.id,draft:draft) }
    #expect(try await store.inlineDraft(b.id) == nil)
    #expect(try await store.noteContent(b.id).text == "second original")
    let directory=root.appendingPathComponent("cache/inline-drafts"),path=directory.appendingPathComponent("\(b.id).json")
    let old=try JSONSerialization.data(withJSONObject:["revision":b.revision.id.uuidString,"document":["enml":"<en-note>Unverified older draft</en-note>","text":"Unverified older draft","assets":[]]])
    try old.write(to:path)
    await #expect(throws:(any Error).self) { _ = try await store.inlineDraft(b.id) }
    #expect(try Data(contentsOf:path) == old)
    let correct=InlineNoteDraft(documentID:b.id,libraryID:library,revision:b.revision.id,document:.init(enml:"<en-note>Only B</en-note>",text:"Only B",assets:[]))
    try await store.retainInlineDraft(b.id,draft:correct)
    let retained=try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil).filter { $0.lastPathComponent.hasPrefix("unverified-") }
    #expect(retained.count == 1)
    let retainedBytes=try Data(contentsOf:try #require(retained.first))
    #expect(retainedBytes == old)
    #expect(try await store.inlineDraft(a.id)?.document.text == "Only A")
    #expect(try await store.inlineDraft(b.id)?.document.text == "Only B")
    await store.close()
}

@Test @MainActor func inlineFormattingPersistsAndRemainsSearchable() async throws {
    _ = NSApplication.shared
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    var store=try await LocalLibraryStore.open(at:root)
    let record=try await store.createNote(title:"Synthetic formatting",text:"Start")
    let original=try Data(contentsOf:await store.documentURL(record.id))
    let preview=try await store.richNotePreview(record.id,editingSupport:true)
    var focusCount=0
    let view=OfflineRichNoteWebView(preview:preview,failed:{ _ in },focused:{ focusCount += 1 },edited:{ _,_ in })
    for _ in 0..<100 { if view.previewReady || view.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(view.previewReady)
    // Simulate typing at the existing editor caret, then select the new text.
    _ = try await view.evaluateJavaScript("""
        const root=document.querySelector('[data-docvault-root]');root.focus();
        const range=document.createRange();range.selectNodeContents(root);
        const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);
        document.execCommand('insertText',false,'formattingquartz');
        range.selectNodeContents(root);selection.removeAllRanges();selection.addRange(range);true
        """,in:nil,contentWorld:.defaultClient)
    try await Task.sleep(for:.milliseconds(30))
    #expect(focusCount > 0)
    #expect(view.focusRingType == .none)
    let outline=try await view.evaluateJavaScript("getComputedStyle(document.querySelector('[data-docvault-root]')).outlineStyle",in:nil,contentWorld:.defaultClient) as? String
    #expect(outline == "none")
    for action in ["bold","italic","underline"] { #expect(try await view.formatInlineSelection(action)) }
    #expect(try await view.formatInlineSelection("insertHTML") == false)
    let snapshot=try await view.flushInlineEditor()
    #expect(snapshot.1.contains("formattingquartz"))
    let saved=try await store.saveNote(record.id,text:snapshot.1,expectedRevision:record.revision.id,rich:.init(enml:snapshot.0,text:snapshot.1,assets:[]))
    await store.close();store=try await LocalLibraryStore.open(at:root)
    let reopened=try await store.editableNote(record.id)
    #expect(reopened.enml == snapshot.0)
    let reopenedPreview=try await store.richNotePreview(record.id,editingSupport:true)
    let reopenedView=OfflineRichNoteWebView(preview:reopenedPreview,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if reopenedView.previewReady || reopenedView.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(reopenedView.previewReady)
    let persisted=try await reopenedView.evaluateJavaScript("""
        const root=document.querySelector('[data-docvault-root]');
        const text=document.createTreeWalker(root,NodeFilter.SHOW_TEXT).nextNode();
        const style=getComputedStyle(text.parentElement);
        let underlined=false,node=text.parentElement;
        while(node){underlined ||= getComputedStyle(node).textDecorationLine.includes('underline');node=node.parentElement;}
        (parseInt(style.fontWeight)>=700 && style.fontStyle==='italic' && underlined)
        """,in:nil,contentWorld:.defaultClient) as? Bool
    #expect(persisted == true)
    reopenedView.stopLoading()
    #expect(try await store.search("formattingquartz").contains(record.id))
    #expect(try await store.document(record.id).revision.id == saved.revision.id)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    #expect(view.configuration.defaultWebpagePreferences.allowsContentJavaScript == false)
    view.stopLoading();await store.close()
    let empty=OfflineRichNoteWebView(preview:try SafeENMLRenderer.render("<en-note></en-note>",editingSupport:true),failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if empty.previewReady || empty.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    let height=try await empty.evaluateJavaScript("document.querySelector('[data-docvault-root]').getBoundingClientRect().height",in:nil,contentWorld:.defaultClient) as? Double
    #expect((height ?? 0) >= 20)
    #expect(try await empty.flushInlineEditor().0 == "<en-note></en-note>")
    empty.stopLoading()
}

@Test @MainActor func inlineToolbarListsAndCheckboxesRoundTrip() async throws {
    _ = NSApplication.shared
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    var store=try await LocalLibraryStore.open(at:root)
    let record=try await store.createNote(title:"Synthetic toolbar",text:"Original")
    let original=try Data(contentsOf:await store.documentURL(record.id))
    let preview=try SafeENMLRenderer.render("<en-note><p>bulletquartz</p><p>numberquartz</p><p>checkquartz</p></en-note>",editingSupport:true)
    let view=OfflineRichNoteWebView(preview:preview,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if view.previewReady || view.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(view.previewReady)
    for (text,action) in [("bulletquartz","insertUnorderedList"),("numberquartz","insertOrderedList"),("checkquartz","checkbox")] {
        _ = try await view.evaluateJavaScript("""
            (()=>{const root=document.querySelector('[data-docvault-root]');root.focus();
            const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);let node;
            while(node=walker.nextNode()){if(node.nodeValue==='\(text)')break;}
            const range=document.createRange();range.setStart(node,0);range.setEnd(node,0);
            const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);return true;})()
            """,in:nil,contentWorld:.defaultClient)
        try await Task.sleep(for:.milliseconds(30))
        #expect(try await view.formatInlineSelection(action))
    }
    _ = try await view.evaluateJavaScript("document.querySelector('[data-docvault-todo]').click();true",in:nil,contentWorld:.defaultClient)
    let checked=try await view.flushInlineEditor()
    #expect(checked.0.contains("<ul") && checked.0.contains("<ol") && checked.0.contains("<en-todo checked=\"true\"/>"))
    let snapshot=try await view.flushInlineEditor()
    #expect(snapshot.0 == checked.0)
    _ = try await store.saveNote(record.id,text:snapshot.1,expectedRevision:record.revision.id,rich:.init(enml:snapshot.0,text:snapshot.1,assets:[]))
    await store.close();store=try await LocalLibraryStore.open(at:root)
    #expect(try await store.editableNote(record.id).enml == snapshot.0)
    let reopened=try await store.richNotePreview(record.id,editingSupport:true)
    #expect(reopened.html.contains("aria-checked=\"true\"") && reopened.html.contains("<ul") && reopened.html.contains("<ol"))
    #expect(try await store.search("checkquartz").contains(record.id))
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    view.stopLoading();await store.close()
}

@Test @MainActor func checklistAndTableEditingPreserveContentAndReopen() async throws {
    _ = NSApplication.shared
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    var store=try await LocalLibraryStore.open(at:root)
    let record=try await store.createNote(title:"Synthetic checklist/table",text:"Original")
    let original=try Data(contentsOf:await store.documentURL(record.id))
    let preview=try SafeENMLRenderer.render("<en-note><p>firstquartz</p><p>tailquartz</p></en-note>",editingSupport:true)
    let view=OfflineRichNoteWebView(preview:preview,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if view.previewReady || view.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(view.previewReady)
    func run(_ script:String) async throws -> Any? { try await view.evaluateJavaScript("(()=>{"+script+"})()",in:nil,contentWorld:.defaultClient) }
    func select(_ selector:String,end:Bool=false) async throws {
        _ = try await run("const node=document.querySelector('"+selector+"');const root=document.querySelector('[data-docvault-root]');root.focus();const range=document.createRange();range.selectNodeContents(node);range.collapse("+(end ? "false" : "true")+");const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);return true;")
        try await Task.sleep(for:.milliseconds(30))
    }
    try await select("p",end:true)
    #expect(try await view.formatInlineSelection("checklist"))
    var snapshot=try await view.flushInlineEditor()
    #expect(snapshot.0.contains("<en-todo") && snapshot.1.contains("firstquartz"))
    #expect(try await run("const todo=document.querySelector('[data-docvault-todo]');return todo.parentElement.localName==='li' && todo.parentElement.firstElementChild===todo && todo.getBoundingClientRect().width>=22 && todo.getBoundingClientRect().height>=22;") as? Bool == true)
    for expected in ["true","false"] {
        _ = try await run("document.querySelector('[data-docvault-todo]').click();return true;")
        #expect(try await run("return document.querySelector('[data-docvault-todo]').getAttribute('aria-checked');") as? String == expected)
    }
    try await select("li",end:true)

    _ = try await run("document.querySelector('[data-docvault-root]').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));return true;")
    #expect(try await run("return document.querySelectorAll('[data-docvault-todo]').length;") as? Int == 2)
    _ = try await run("document.execCommand('insertText',false,'secondquartz');document.querySelector('[data-docvault-root]').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));document.querySelector('[data-docvault-root]').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));return true;")
    #expect(try await run("return document.querySelectorAll('li').length;") as? Int == 2)
    _ = try await run("document.querySelector('[data-docvault-todo]').click();return true;")
    try await select("[data-docvault-root] > p:last-child",end:true)
    #expect(try await view.formatInlineSelection("table3"))
    #expect(try await run("return document.querySelector('table').rows.length;") as? Int == 3)
    try await select("td")
    #expect(try await view.formatInlineSelection("tableRow"))
    try await select("td")
    #expect(try await view.formatInlineSelection("tableColumn"))
    try await select("td")
    _ = try await run("document.querySelector('[data-docvault-root]').dispatchEvent(new KeyboardEvent('keydown',{key:'Tab',bubbles:true}));document.execCommand('insertText',false,'cellquartz');return true;")
    #expect(try await run("return document.querySelector('table').rows[0].cells[1].textContent;") as? String == "cellquartz")
    snapshot=try await view.flushInlineEditor()
    #expect(snapshot.0.contains("checked=\"true\"") && snapshot.1.contains("secondquartz") && snapshot.1.contains("tailquartz"))
    _ = try await store.saveNote(record.id,text:snapshot.1,expectedRevision:record.revision.id,rich:.init(enml:snapshot.0,text:snapshot.1,assets:[]))
    await store.close();store=try await LocalLibraryStore.open(at:root)
    #expect(try await store.editableNote(record.id).enml == snapshot.0)
    let reopened=OfflineRichNoteWebView(preview:try await store.richNotePreview(record.id,editingSupport:true),failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if reopened.previewReady || reopened.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    _ = try await reopened.evaluateJavaScript("document.querySelector('[data-docvault-todo]').click();true",in:nil,contentWorld:.defaultClient)
    let unchecked=try await reopened.flushInlineEditor()
    #expect(!unchecked.0.contains("checked=\"true\""))
    reopened.stopLoading()

    #expect(try await store.search("cellquartz").contains(record.id))
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    view.stopLoading();await store.close()
}

@Test @MainActor func emptyChecklistClickAcceptsTextWithoutChangingOtherItems() async throws {
    _ = NSApplication.shared
    let preview=try SafeENMLRenderer.render("<en-note><ul style=\"list-style-type:none\"><li><en-todo checked=\"true\"/>Existing label</li><li><en-todo checked=\"false\"/></li><en-todo checked=\"false\"/><br/></ul><p>Keep tail</p></en-note>",editingSupport:true)
    let view=OfflineRichNoteWebView(preview:preview,failed:{ _ in },edited:{ _,_ in })
    for _ in 0..<100 { if view.previewReady || view.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(view.previewReady)
    let before=try await view.flushInlineEditor()
    _ = try await view.evaluateJavaScript("document.querySelectorAll('li')[1].click();true",in:nil,contentWorld:.defaultClient)
    #expect(try await view.flushInlineEditor().0 == before.0)
    let typed=try await view.evaluateJavaScript("document.execCommand('insertText',false,'New empty item label')",in:nil,contentWorld:.defaultClient) as? Bool
    #expect(typed == true)
    let edited=try await view.flushInlineEditor()
    #expect(edited.0.contains("Existing label") && edited.0.contains("New empty item label") && edited.0.contains("Keep tail"))
    #expect(try await view.evaluateJavaScript("document.querySelectorAll('li')[1].textContent.includes('New empty item label')",in:nil,contentWorld:.defaultClient) as? Bool == true)
    #expect(try await view.evaluateJavaScript("document.querySelectorAll('[data-docvault-todo]').length",in:nil,contentWorld:.defaultClient) as? Int == 3)
    _ = try await view.evaluateJavaScript("(()=>{const todo=document.querySelectorAll('[data-docvault-todo]')[2],rect=todo.getBoundingClientRect();todo.parentElement.dispatchEvent(new MouseEvent('click',{bubbles:true,clientX:rect.right+30,clientY:(rect.top+rect.bottom)/2}));return true;})()",in:nil,contentWorld:.defaultClient)
    let looseTyped=try await view.evaluateJavaScript("document.execCommand('insertText',false,'Loose item label')",in:nil,contentWorld:.defaultClient) as? Bool
    #expect(looseTyped == true)
    #expect(try await view.evaluateJavaScript("document.querySelectorAll('[data-docvault-todo]')[2].nextSibling.textContent.includes('Loose item label')",in:nil,contentWorld:.defaultClient) as? Bool == true)
    #expect(try await view.flushInlineEditor().0.contains("New empty item label"))
    _ = try SafeENMLRenderer.render(edited.0,editingSupport:true)
    view.stopLoading()
}

@Test func workspaceNewNoteRetainsTitleBodyAndNotebookWithoutPublishing() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    var store=try await LocalLibraryStore.open(at:root)
    let notebook=try await store.createNotebook(name:"Synthetic new notes")
    let blank=RichNoteDocument(enml:"<en-note><p><br/></p></en-note>",text:"")
    let note=try await store.createNote(title:"Untitled note",text:"",rich:blank,notebookID:notebook.id)
    #expect(note.status == .awaitingReview && note.approved == nil && note.reviewDraft?.notebookID == notebook.id)
    let original=try Data(contentsOf:await store.documentURL(note.id))
    let rich=RichNoteDocument(enml:"<en-note><p><b>newworkspacequartz</b></p></en-note>",text:"newworkspacequartz")
    try await store.retainInlineDraft(note.id,draft:.init(documentID:note.id,libraryID:try await store.snapshot().libraryID,revision:note.revision.id,document:rich,title:"Synthetic inline title"))
    await store.close();store=try await LocalLibraryStore.open(at:root)
    let draft=try #require(await store.inlineDraft(note.id))
    #expect(draft.title == "Synthetic inline title" && draft.document == rich)
    let saved=try await store.saveNote(note.id,text:rich.text,expectedRevision:draft.revision,rich:draft.document,title:draft.title)
    #expect(saved.reviewDraft?.title == draft.title && saved.reviewDraft?.notebookID == notebook.id)
    #expect(saved.status == .awaitingReview && saved.approved == nil)
    #expect(try await store.search("newworkspacequartz").contains(note.id))
    #expect(try Data(contentsOf:await store.documentURL(note.id)) == original)
    await #expect(throws:LibraryError.staleRevision) { _ = try await store.saveNote(note.id,text:"stale",expectedRevision:note.revision.id,title:"Wrong title") }
    #expect(try await store.document(note.id).reviewDraft?.title == draft.title)
    await #expect(throws:(any Error).self) { _ = try await store.createNote(title:"Bad notebook",text:"",notebookID:UUID()) }
    #expect(try await store.snapshot().documents.count == 1)
    await store.close()
}

@Test @MainActor func commonAttachmentsPreserveNotesAndPDFOriginals() async throws {
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),pdf=try makePDF(["Synthetic attachment original"])
    defer { try? FileManager.default.removeItem(at:root);try? FileManager.default.removeItem(at:pdf) }
    var store=try await LocalLibraryStore.open(at:root)
    let asset=try RichNoteEditing.newAsset(name:"synthetic.txt",mime:"text/plain",data:Data("attachmentquartz".utf8))
    let native=try await store.createNote(title:"Common note",text:"Keep text")
    let imported=try await store.importPDF(from:pdf)
    let approved=try await store.approve(imported.id,fields:imported.editableFields,expectedRevision:imported.revision.id)
    for record in [native,approved] {
        let original=try Data(contentsOf:await store.documentURL(record.id))
        let body=try await store.editableNote(record.id)
        let updated=try RichNoteEditing.adding(asset,to:body,pdfCommentary:record.id == approved.id)
        let twice=try RichNoteEditing.adding(asset,to:updated,pdfCommentary:record.id == approved.id)
        #expect(twice.assets.count == 1)
        let saved=try await store.saveNote(record.id,text:updated.text,expectedRevision:record.revision.id,rich:updated)
        #expect(saved.approved == record.approved && saved.status == record.status)
        let recovered=try await store.editableNote(record.id)
        #expect(recovered.assets.first?.data == asset.data && recovered.enml.contains(asset.md5))
        if record.id == approved.id { #expect(try PDFNoteText(document:recovered).assets.count == 1) }
        _ = try await store.richNotePreview(record.id,inlinePDFs:true,editingSupport:true)
        #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
        await #expect(throws:LibraryError.staleRevision) { _ = try await store.saveNote(record.id,text:updated.text,expectedRevision:record.revision.id,rich:updated) }
    }
    await store.close();store=try await LocalLibraryStore.open(at:root)
    #expect(try await store.editableNote(native.id).assets.first?.sha256 == asset.sha256)
    #expect(try await store.editableNote(approved.id).assets.first?.data == asset.data)
    await store.close()
}

@Test @MainActor func pastedImageKeepsCaretPositionAndReopens() async throws {
    _ = NSApplication.shared
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let bitmap=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
    let png=try #require(bitmap.representation(using:.png,properties:[:]))
    var assets:[RichNoteAsset]=[]
    var store=try await LocalLibraryStore.open(at:root)
    let record=try await store.createNote(title:"Synthetic paste",text:"Before After")
    let original=try Data(contentsOf:await store.documentURL(record.id))
    let preview=try SafeENMLRenderer.render("<en-note><p>Before</p><p>After</p></en-note>",editingSupport:true)
    let view=OfflineRichNoteWebView(preview:preview,failed:{ _ in },edited:{ _,_ in },acceptImage:{ assets.append($0);return true })
    for _ in 0..<100 { if view.previewReady || view.previewError != nil { break };try await Task.sleep(for:.milliseconds(50)) }
    #expect(view.previewReady)
    _ = try await view.evaluateJavaScript("(()=>{const root=document.querySelector('[data-docvault-root]');root.focus();const r=document.createRange();r.setStart(root.querySelector('p').firstChild,6);r.collapse(true);getSelection().removeAllRanges();getSelection().addRange(r);return true;})()",in:nil,contentWorld:.defaultClient)
    let clipboard=NSPasteboard.withUniqueName();defer { clipboard.releaseGlobally() }
    clipboard.declareTypes([.png],owner:nil);clipboard.setData(png,forType:.png)
    let before=try await view.flushInlineEditor()
    let caret=try await view.evaluateJavaScript("getSelection().anchorOffset",in:nil,contentWorld:.defaultClient) as? Int
    clipboard.setData(Data("invalid image".utf8),forType:.png)
    #expect(try await !view.pasteInlineImage(from:clipboard))
    #expect(try await view.flushInlineEditor().0 == before.0)
    #expect(try await view.evaluateJavaScript("getSelection().anchorOffset",in:nil,contentWorld:.defaultClient) as? Int == caret)
    clipboard.setData(png,forType:.png)
    #expect(try await view.pasteInlineImage(from:clipboard))
    let snapshot=try await view.flushInlineEditor()
    #expect(snapshot.0.range(of:"Before")!.lowerBound < snapshot.0.range(of:"<en-media")!.lowerBound)
    #expect(snapshot.0.range(of:"<en-media")!.lowerBound < snapshot.0.range(of:"After")!.lowerBound)
    let rich=RichNoteDocument(enml:snapshot.0,text:snapshot.1,assets:assets)
    _ = try await store.saveNote(record.id,text:rich.text,expectedRevision:record.revision.id,rich:rich)
    await #expect(throws:LibraryError.staleRevision) { _ = try await store.saveNote(record.id,text:"stale",expectedRevision:record.revision.id,title:"Wrong") }
    await store.close();store=try await LocalLibraryStore.open(at:root)
    let reopened=try await store.editableNote(record.id)
    #expect(reopened.enml == rich.enml && reopened.assets == assets)
    #expect(try await store.document(record.id).displayTitle == "Synthetic paste")
    let imageData=try #require(reopened.assets.first?.data)
    let image=try #require(NSBitmapImageRep(data:imageData))
    #expect(image.pixelsWide == 2 && image.pixelsHigh == 2)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    #expect(try await store.search("Before").contains(record.id))
    view.stopLoading();await store.close()
}
