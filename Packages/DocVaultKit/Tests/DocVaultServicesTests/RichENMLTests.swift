import Foundation
import Testing
import AppKit
import WebKit
import CryptoKit
import DocVaultCore
@testable import DocVaultServices

@MainActor @Test func formattedRecipeRendersVerifiedImageAndPreservesOriginalsAndEdits() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("MigrationTestLibraries/\(UUID())")
    defer { try? FileManager.default.removeItem(at:root) }
    let source = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let notebook = try await store.createNotebook(name:"Synthetic recipes")
    let report = try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id))
    #expect(report.imported == 1)
    let record = try #require(await store.snapshot().documents.first)
    let before = try LibraryBackupService.inventory(root)
    let preview = try await store.richNotePreview(record.id)
    #expect(preview.images.count == 1)
    #expect(preview.html.contains("<table") && preview.html.contains("<h1") && preview.html.contains("column-count:2"))
    #expect(preview.html.contains("color:#285b28") && preview.html.contains("border:2px solid #507040"))
    let beforePicture = try #require(preview.html.range(of:"Before picture")), image = try #require(preview.html.range(of:"docvault-note://resource/")), afterPicture = try #require(preview.html.range(of:"After picture"))
    #expect(beforePicture.lowerBound < image.lowerBound && image.lowerBound < afterPicture.lowerBound)
    #expect(!preview.html.contains("<br>")) // No plain-text converter's inserted whitespace.
    _ = NSApplication.shared
    let web = OfflineRichNoteWebView(preview:preview,failed:{ _ in })
    web.frame = NSRect(x:0,y:0,width:700,height:500)
    #expect(web.responds(to:NSSelectorFromString("webView:decidePolicyForNavigationAction:decisionHandler:")))
    #expect(!web.configuration.defaultWebpagePreferences.allowsContentJavaScript)
    #expect(!web.configuration.websiteDataStore.isPersistent)
    for _ in 0..<250 { if web.previewReady || web.previewError != nil { break }; try await Task.sleep(for:.milliseconds(20)) }
    #expect(web.previewError == nil)
    try #require(web.previewReady,"Synthetic offline WKWebView did not finish within 5 seconds")
    // Trusted native test inspection only; page-provided JavaScript stays disabled.
    let dom = try await web.evaluateJavaScript("JSON.stringify({rows:document.querySelectorAll('table tr').length,image:document.querySelector('img').naturalWidth,color:getComputedStyle(document.querySelector('h1')).color,editable:document.body.isContentEditable,noMarker:getComputedStyle(document.querySelectorAll('ul')[0]).listStyleType,markerPosition:getComputedStyle(document.querySelectorAll('ul')[1]).listStylePosition,indent:parseFloat(getComputedStyle(document.querySelectorAll('ul')[1]).paddingInlineStart),inside:getComputedStyle(document.querySelector('ol')).listStylePosition,padding:getComputedStyle(document.querySelector('p')).paddingTop,radius:getComputedStyle(document.querySelector('p')).borderTopLeftRadius,shadow:getComputedStyle(document.querySelector('p')).boxShadow,border:getComputedStyle(document.querySelector('p')).borderTopStyle,divider:getComputedStyle(document.querySelector('hr')).borderTopWidth,imageWidth:document.querySelector('img').width,imageHeight:document.querySelector('img').height,heightOnlyWidth:document.querySelectorAll('img')[1].width})") as? String
    let result = try #require(dom)
    let facts = try #require(JSONSerialization.jsonObject(with:Data(result.utf8)) as? [String:Any])
    #expect(facts["rows"] as? Int == 3)
    #expect(facts["editable"] as? Bool == false)
    #expect((facts["image"] as? Int ?? 0) > 0)
    #expect(facts["color"] as? String == "rgb(40, 91, 40)")
    #expect(facts["noMarker"] as? String == "none")
    #expect(facts["markerPosition"] as? String == "outside")
    #expect((facts["indent"] as? NSNumber)?.doubleValue ?? 0 > 15)
    #expect(facts["inside"] as? String == "inside")
    #expect(facts["padding"] as? String == "12px")
    #expect(facts["radius"] as? String == "12px")
    #expect(facts["shadow"] as? String != "none")
    #expect(facts["border"] as? String == "dashed")
    #expect(facts["divider"] as? String == "3px")
    #expect(facts["imageWidth"] as? Int == 300)
    #expect(facts["imageHeight"] as? Int == 200)
    #expect(facts["heightOnlyWidth"] as? Int == 240)
    web.setFrameSize(NSSize(width:180,height:500))
    try await Task.sleep(for:.milliseconds(100))
    let narrow = try await web.evaluateJavaScript("JSON.stringify({w:document.querySelector('img').width,h:document.querySelector('img').height,viewport:innerWidth})") as? String
    let narrowData = try #require(narrow)
    let geometry = try #require(JSONSerialization.jsonObject(with:Data(narrowData.utf8)) as? [String:NSNumber])
    let w = try #require(geometry["w"]).doubleValue, h = try #require(geometry["h"]).doubleValue
    #expect(w <= 180 && w > 0 && h > 0)
    #expect(abs(w/h - 1.5) < 0.02)
    web.stopLoading()
    #expect(try LibraryBackupService.inventory(root) == before)
    let edited = try await store.saveNote(record.id,text:"Current edited recipe revision",expectedRevision:record.revision.id)
    #expect(try await store.noteContent(record.id).text == "Current edited recipe revision")
    #expect(try await store.richNotePreview(record.id).html.contains("<table"))
    #expect(edited.migration == record.migration)
    for resource in record.migration?.resources ?? [] {
        if let file = resource.file { #expect(try LocalLibraryStore.checksum(of:root.appendingPathComponent("documents/\(record.id)/\(file.path)")) == file.sha256) }
    }
    for file in before where file.path.hasSuffix(".enml") || file.path.contains("/resources/") || file.path.hasSuffix("source.enex") {
        #expect(try LocalLibraryStore.checksum(of:root.appendingPathComponent(file.path)) == file.sha256)
    }
    await store.close()
    let reopened = try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    #expect(try await reopened.richNotePreview(record.id).images.count == 1)
    #expect(try await reopened.noteContent(record.id).text == "Current edited recipe revision")
    await reopened.close()
}
@Test func richENMLRejectsActiveContentExternalResourcesAndUnsafeStyles() throws {
    let attack = """
    <?xml version="1.0"?><en-note onclick="send()" style="color:red; background:url(https://outside.invalid/pixel); position:fixed; font-family:Georgia">
    <h1>Safe heading</h1><script><![CDATA[fetch('https://outside.invalid/secret')]]></script><style>@import 'https://outside.invalid/style';</style>
    <a href="file:///private/secret">Link text</a><img src="https://outside.invalid/image"/><iframe src="file:///private/secret"><p>Active frame content</p></iframe>
    <span style="width:expression(exfiltrate()); color:rgb(1,2,3); list-style:url(https://outside.invalid/marker); box-shadow:url(file:///private/secret); -moz-binding:url(file:///private/secret)">Safe span</span><en-crypt>encrypted secret</en-crypt>
    <![CDATA[<script>literal text</script>]]></en-note>
    """
    let preview = try SafeENMLRenderer.render(attack)
    #expect(preview.images.isEmpty)
    #expect(!preview.html.contains("https://outside") && !preview.html.contains("file:///"))
    #expect(!preview.html.contains("onclick") && !preview.html.contains("href=") && !preview.html.contains("<script>"))
    #expect(!preview.html.contains("Active frame content") && !preview.html.contains("encrypted secret"))
    #expect(!preview.html.contains("expression(") && !preview.html.contains("position:fixed"))
    #expect(preview.html.contains("color:rgb(1,2,3)") && preview.html.contains("font-family:Georgia"))
    #expect(preview.html.contains("&lt;script&gt;literal text&lt;/script&gt;"))
    #expect(preview.html.contains("script-src 'none'") && preview.html.contains("img-src docvault-note:"))
    #expect(!preview.warnings.isEmpty)
    #expect(SafeENMLRenderer.safeStyle("list-style:none !important; padding:0!important; box-shadow:0 2px 4px rgba(0,0,0,0.2); -webkit-border-radius:8px").contains("list-style:none !important"))
    #expect(SafeENMLRenderer.safeStyle("color:red!important!important; box-shadow:expression(active()); list-style:url(file:///private/secret)").isEmpty)
    #expect(throws:LibraryStorageError.self) { try SafeENMLRenderer.render("<!DOCTYPE en-note [<!ENTITY steal SYSTEM 'file:///private/secret'>]><en-note>&steal;</en-note>") }
    #expect(throws:LibraryStorageError.self) { try SafeENMLRenderer.render("<en-note><div>Broken</en-note>") }
    let svg = Data("<svg xmlns='http://www.w3.org/2000/svg'><script>active()</script></svg>".utf8)
    let hash = Insecure.MD5.hash(data:svg).map{String(format:"%02x",$0)}.joined()
    let vector = try SafeENMLRenderer.render("<en-note><en-media type='image/svg+xml' hash='\(hash)'/></en-note>",images:[hash:svg])
    #expect(vector.images.isEmpty && !vector.html.contains("<svg"))
}
