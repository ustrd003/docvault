import Foundation
import WebKit
import DocVaultCore

/// Read-only rendering surface. No file read-access grant, persistent profile, scripts or navigation.
@MainActor public final class OfflineRichNoteWebView:WKWebView,WKNavigationDelegate {
    public private(set) var previewReady = false
    public private(set) var previewError:String?
    private let attachmentSelected:@MainActor (Int)->Void
    private let attachmentLinks:[String:Int]
    private let failed:@MainActor (String)->Void
    private let ready:@MainActor ()->Void
    public init(preview:RichNotePreview,failed:@escaping @MainActor (String)->Void,attachmentSelected:@escaping @MainActor (Int)->Void = { _ in },ready:@escaping @MainActor ()->Void = {}) {
        self.ready=ready; self.failed = failed; self.attachmentSelected = attachmentSelected; self.attachmentLinks = preview.attachments
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.setURLSchemeHandler(NoteImageScheme(images:preview.images,pages:preview.pdfPages),forURLScheme:"docvault-note")
        super.init(frame:.zero,configuration:configuration)
        navigationDelegate = self; allowsLinkPreview = false; allowsMagnification = true
        let rulesData = try! JSONSerialization.data(withJSONObject:["^https?:","^ftp:","^file:","^wss?:"].map { ["trigger":["url-filter":$0],"action":["type":"block"]] })
        let rules = String(decoding:rulesData,as:UTF8.self)
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"DocVaultOfflineNote-v1",encodedContentRuleList:rules) { [weak self] list,error in
            guard let self else { return }
            guard let list, error == nil else { self.fail("Offline content protection could not initialize; showing Plain Text."); return }
            self.configuration.userContentController.add(list)
            self.loadHTMLString(preview.html,baseURL:nil)
        }
    }
    public func renderedPDF() async throws -> Data {
        guard previewReady else { throw LibraryStorageError.pending("Wait for the formatted note to finish loading before exporting.") }
        return try await withCheckedThrowingContinuation { continuation in
            createPDF(configuration:WKPDFConfiguration()) { result in continuation.resume(with:result) }
        }
    }
    public required init?(coder:NSCoder) { nil }
    public func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping @MainActor (WKNavigationActionPolicy)->Void) {
        if action.navigationType == .linkActivated, let url = action.request.url, url.scheme == "docvault-attachment", url.host == "preview", url.pathComponents.count == 2, url.query == nil, url.fragment == nil, let index = attachmentLinks[url.lastPathComponent] {
            decisionHandler(.cancel); attachmentSelected(index); return
        }
        decisionHandler(action.request.url?.absoluteString == "about:blank" && action.navigationType == .other && action.targetFrame?.isMainFrame != false ? .allow : .cancel)
    }
    public func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { previewReady = true; ready() }
    public func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) { fail("Rich preview could not be displayed; showing Plain Text.") }
    public func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) { fail("Rich preview could not be displayed; showing Plain Text.") }
    public func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { fail("Rich preview stopped; Plain Text remains available.") }
    private func fail(_ message:String) { previewError = message; failed(message) }
}
@MainActor private final class NoteImageScheme:NSObject,WKURLSchemeHandler {
    let images:[String:Data]
    let pages:[String:InlinePDFPage]
    private var jobs:[ObjectIdentifier:Task<Void,Never>]=[:]
    init(images:[String:Data],pages:[String:InlinePDFPage]) { self.images=images; self.pages=pages }
    func webView(_ webView:WKWebView,start task:WKURLSchemeTask) {
        guard let url=task.request.url,url.scheme == "docvault-note",url.host == "resource",url.query == nil,url.fragment == nil,
              task.request.httpMethod == "GET",url.pathComponents.count == 2 else { task.didFailWithError(NSError(domain:"DocVault.RichPreview",code:1)); return }
        let token=url.lastPathComponent,key=ObjectIdentifier(task as AnyObject)
        if let data=images[token] { respond(task,url:url,data:data); return }
        guard let page=pages[token] else { task.didFailWithError(NSError(domain:"DocVault.RichPreview",code:2)); return }
        jobs[key]=Task { [weak self] in
            let data=await InlinePDFRenderer.shared.image(page,key:token)
            guard !Task.isCancelled,let self else { return }
            self.jobs[key]=nil
            guard let data else { task.didFailWithError(NSError(domain:"DocVault.RichPreview",code:3)); return }
            self.respond(task,url:url,data:data)
        }
    }
    private func respond(_ task:WKURLSchemeTask,url:URL,data:Data) {
        task.didReceive(URLResponse(url:url,mimeType:"image/png",expectedContentLength:data.count,textEncodingName:nil))
        task.didReceive(data); task.didFinish()
    }
    func webView(_ webView:WKWebView,stop task:WKURLSchemeTask) { jobs.removeValue(forKey:ObjectIdentifier(task as AnyObject))?.cancel() }

}
