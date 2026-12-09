import Foundation
import WebKit

/// Read-only rendering surface. No file read-access grant, persistent profile, scripts or navigation.
@MainActor public final class OfflineRichNoteWebView:WKWebView,WKNavigationDelegate {
    public private(set) var previewReady = false
    public private(set) var previewError:String?
    private let attachmentSelected:@MainActor (Int)->Void
    private let attachmentLinks:[String:Int]
    private let failed:@MainActor (String)->Void
    public init(preview:RichNotePreview,failed:@escaping @MainActor (String)->Void,attachmentSelected:@escaping @MainActor (Int)->Void = { _ in }) {
        self.failed = failed; self.attachmentSelected = attachmentSelected; self.attachmentLinks = preview.attachments
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.setURLSchemeHandler(NoteImageScheme(images:preview.images),forURLScheme:"docvault-note")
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
    public required init?(coder:NSCoder) { nil }
    public func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping @MainActor (WKNavigationActionPolicy)->Void) {
        if action.navigationType == .linkActivated, let url = action.request.url, url.scheme == "docvault-attachment", url.host == "preview", url.pathComponents.count == 2, url.query == nil, url.fragment == nil, let index = attachmentLinks[url.lastPathComponent] {
            decisionHandler(.cancel); attachmentSelected(index); return
        }
        decisionHandler(action.request.url?.absoluteString == "about:blank" && action.navigationType == .other && action.targetFrame?.isMainFrame != false ? .allow : .cancel)
    }
    public func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { previewReady = true }
    public func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) { fail("Rich preview could not be displayed; showing Plain Text.") }
    public func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) { fail("Rich preview could not be displayed; showing Plain Text.") }
    public func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { fail("Rich preview stopped; Plain Text remains available.") }
    private func fail(_ message:String) { previewError = message; failed(message) }
}
@MainActor private final class NoteImageScheme:NSObject,WKURLSchemeHandler {
    let images:[String:Data]
    init(images:[String:Data]) { self.images = images }
    func webView(_ webView:WKWebView,start task:WKURLSchemeTask) {
        guard let url = task.request.url, url.scheme == "docvault-note", url.host == "resource", url.query == nil, url.fragment == nil,
              task.request.httpMethod == "GET", url.pathComponents.count == 2, let data = images[url.lastPathComponent] else {
            task.didFailWithError(NSError(domain:"DocVault.RichPreview",code:1)); return
        }
        task.didReceive(URLResponse(url:url,mimeType:"image/png",expectedContentLength:data.count,textEncodingName:nil))
        task.didReceive(data); task.didFinish()
    }
    func webView(_ webView:WKWebView,stop task:WKURLSchemeTask) { }
}
