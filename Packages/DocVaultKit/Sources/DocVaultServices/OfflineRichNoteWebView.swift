import Foundation
import WebKit
import AppKit
import DocVaultCore

/// Offline rendering surface. Page scripts, file grants and remote navigation stay blocked.
/// Optional editing runs only app-owned code in a named isolated content world.
@MainActor public final class OfflineRichNoteWebView:WKWebView,WKNavigationDelegate {
    public private(set) var previewReady = false
    public private(set) var previewError:String?
    private let attachmentSelected:@MainActor (Int)->Void
    private let attachmentLinks:[String:Int]
    private let failed:@MainActor (String)->Void
    private let ready:@MainActor ()->Void
    private var imageScheme:NoteImageScheme!
    private var acceptImage:(@MainActor (RichNoteAsset)->Bool)?
    private var editorBridge:InlineEditorBridge?
    private static let editorWorld=WKContentWorld.world(name:"DocVaultInlineEditor")
    public init(preview:RichNotePreview,failed:@escaping @MainActor (String)->Void,attachmentSelected:@escaping @MainActor (Int)->Void = { _ in },ready:@escaping @MainActor ()->Void = {},focused:@escaping @MainActor ()->Void = {},edited:(@MainActor (String,String)->Void)?=nil,acceptImage:(@MainActor (RichNoteAsset)->Bool)?=nil) {
        self.acceptImage=acceptImage
        self.ready=ready; self.failed = failed; self.attachmentSelected = attachmentSelected; self.attachmentLinks = preview.attachments
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsAirPlayForMediaPlayback = false
        let scheme=NoteImageScheme(images:preview.images,pages:preview.pdfPages)
        configuration.setURLSchemeHandler(scheme,forURLScheme:"docvault-note")
        super.init(frame:.zero,configuration:configuration)
        imageScheme=scheme
        navigationDelegate = self; allowsLinkPreview = false; allowsMagnification = true
        if let edited {
            focusRingType = .none
            let bridge=InlineEditorBridge(changed:edited,focused:focused,pasteImage:{ [weak self] in self?.pasteClipboardImage() });editorBridge=bridge
            configuration.userContentController.add(bridge,contentWorld:Self.editorWorld,name:"noteEdit")
            let media=String(decoding:try! JSONEncoder().encode(preview.editingMedia),as:UTF8.self)
            let script=Self.editorScript.replacingOccurrences(of:"__DOCVAULT_MEDIA__",with:media)
            configuration.userContentController.addUserScript(WKUserScript(source:script,injectionTime:.atDocumentEnd,forMainFrameOnly:true,in:Self.editorWorld))
        }
        let rulesData = try! JSONSerialization.data(withJSONObject:["^https?:","^ftp:","^file:","^wss?:"].map { ["trigger":["url-filter":$0],"action":["type":"block"]] })
        let rules = String(decoding:rulesData,as:UTF8.self)
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"DocVaultOfflineNote-v1",encodedContentRuleList:rules) { [weak self] list,error in
            guard let self else { return }
            guard let list, error == nil else { self.fail("Offline content protection could not initialize; showing Plain Text."); return }
            self.configuration.userContentController.add(list)
            self.loadHTMLString(preview.html,baseURL:nil)
        }
    }
    public func setInlineEditingEnabled(_ enabled:Bool) {
        evaluateJavaScript("document.querySelector('[data-docvault-root]').contentEditable="+(enabled ? "'true'" : "'false'"),in:nil,in:Self.editorWorld,completionHandler:nil)
    }
    public func focusInlineEditor() {
        evaluateJavaScript("document.querySelector('[data-docvault-root]').focus()",in:nil,in:Self.editorWorld,completionHandler:nil)
    }
    /// Allowlisted formatting in the existing isolated editor/undo stack only.
    public func formatInlineSelection(_ action:String) async throws -> Bool {
        guard previewReady,["bold","italic","underline","insertUnorderedList","insertOrderedList","checkbox","checklist","table2","table3","table4","tableRow","tableColumn"].contains(action) else { return false }
        let value=try await evaluateJavaScript("window.docvaultFormat('"+action+"')",in:nil,contentWorld:Self.editorWorld)
        return value as? Bool ?? false
    }
    private func pasteClipboardImage() {
        Task { do { _ = try await pasteInlineImage(from:.general) } catch { failed("Clipboard image could not be retained safely; existing note content is unchanged.") } }
    }
    public func pasteInlineImage(from pasteboard:NSPasteboard) async throws -> Bool {
        guard let image=NSImage(pasteboard:pasteboard),let tiff=image.tiffRepresentation,
              let bitmap=NSBitmapImageRep(data:tiff),let png=bitmap.representation(using:.png,properties:[:]) else { return false }
        return try await insertInlineImage(png)
    }
    /// Only verified image bytes enter the isolated editor; no HTML/file clipboard payloads.
    public func insertInlineImage(_ png:Data) async throws -> Bool {
        guard previewReady,png.count <= 25_000_000,NSBitmapImageRep(data:png) != nil,let acceptImage else { return false }
        let asset=try RichNoteEditing.newAsset(name:"Pasted image.png",mime:"image/png",data:png)
        guard acceptImage(asset) else { return false }
        let token=UUID().uuidString
        imageScheme.images[token]=png
        let result=try await callAsyncJavaScript("return window.docvaultInsertImage(token,hash);",arguments:["token":token,"hash":asset.md5],in:nil,contentWorld:Self.editorWorld)
        return result as? Bool ?? false
    }
    public func flushInlineEditor() async throws -> (String,String) {
        let result=try await evaluateJavaScript("window.docvaultSnapshot()",in:nil,contentWorld:Self.editorWorld)
        guard let value=result as? [String:String],let enml=value["enml"],let text=value["text"],enml.utf8.count <= 5_000_000 else { throw LibraryError.invalidState }
        return (enml,text)
    }
    // App-owned isolated-world code only. Page scripts remain disabled by both
    // preferences and CSP. No source code or paths are interpolated into this code.
    private static let editorScript = #"""
    (() => {
      const media=__DOCVAULT_MEDIA__;
      const pastedImages=new Map();
      const root=document.querySelector('[data-docvault-root]');
      if (!root) return;
      const caretSpaces=new WeakSet();
      const esc=s=>s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
      const allowed=new Set('div span p br hr h1 h2 h3 h4 h5 h6 b strong i em u s strike del ins sub sup small big font blockquote pre code ul ol li dl dt dd table thead tbody tfoot tr td th caption colgroup col center a'.split(' '));
      const attrs=new Set('style title width height colspan rowspan cellpadding cellspacing border align valign bgcolor color face type start reversed value noshade'.split(' '));
      const attributes=node=>Array.from(node.attributes).filter(a=>attrs.has(a.name)).map(a=>' '+a.name+'="'+esc(a.value)+'"').join('');
      function serialize(node) {
        if (node.nodeType===3) return esc(caretSpaces.has(node) && node.nodeValue.startsWith('\u00a0') ? node.nodeValue.slice(1) : node.nodeValue);
        if (node.nodeType!==1) return '';
        if (node.localName==='img' && pastedImages.has(node.getAttribute('src'))) return pastedImages.get(node.getAttribute('src'));
        if (node.hasAttribute('data-docvault-todo')) return '<en-todo checked="'+(node.getAttribute('data-docvault-todo')==='true'?'true':'false')+'"/>';
        if (node.hasAttribute('data-docvault-media')) {
          const key=node.getAttribute('data-docvault-media');
          if (!Object.prototype.hasOwnProperty.call(media,key)) throw Error('Unrecognized attachment');
          return node.hasAttribute('data-docvault-continuation') ? '' : media[key];
        }
        const tag=node.localName;
        if (!allowed.has(tag)) throw Error('Unsupported edit');
        const opening='<'+tag+attributes(node);
        if (['br','hr','col'].includes(tag)) return opening+'/>';
        return opening+'>'+Array.from(node.childNodes).map(serialize).join('')+'</'+tag+'>';
      }
      window.docvaultSnapshot=()=>({enml:'<en-note'+attributes(root)+'>'+Array.from(root.childNodes).map(serialize).join('')+'</en-note>',text:root.innerText});
      // A media-only note needs real caret locations around its protected preview.
      // Ordinary formatted notes are left structurally unchanged.
      const prose=root.cloneNode(true);prose.querySelectorAll('[data-docvault-media]').forEach(node=>node.remove());
      if (!prose.textContent.trim() && root.querySelector('[data-docvault-media]')) {
        const slot=()=>{const p=document.createElement('p');p.style.minHeight='1.4em';p.appendChild(document.createElement('br'));return p;};
        root.prepend(slot());root.append(slot());
      }
      root.contentEditable='true';root.setAttribute('aria-label','Note text. Click to edit; Command S saves.');
      root.spellcheck=false;
      root.addEventListener('focusin',()=>window.webkit.messageHandlers.noteEdit.postMessage({focus:'true'}));
      let timer,dirty=false;
      function publish() { try { window.webkit.messageHandlers.noteEdit.postMessage(window.docvaultSnapshot()); } catch (_) { window.webkit.messageHandlers.noteEdit.postMessage({error:'The edit could not be captured safely. Keep this note open.'}); } }
      function restoreTodoControls(){
        root.querySelectorAll('span').forEach(node=>{
          if(node.style.fontFamily==='DocVaultCheckbox' && ['☐','☑'].includes(node.textContent)){
            const checked=node.textContent==='☑'?'true':'false';
            node.setAttribute('data-docvault-todo',checked);node.contentEditable='false';
            node.setAttribute('role','checkbox');node.setAttribute('aria-checked',checked);node.tabIndex=0;
          }
        });
      }
      root.addEventListener('input',()=>{restoreTodoControls();dirty=true;clearTimeout(timer);publish();});
      let savedRange=null;
      document.addEventListener('selectionchange',()=>{
        const selection=window.getSelection();
        if(selection.rangeCount && root.contains(selection.getRangeAt(0).commonAncestorContainer)) savedRange=selection.getRangeAt(0).cloneRange();
      });
      const todoHTML=checked=>'<span style="font-family:DocVaultCheckbox" data-docvault-todo="'+checked+'" contenteditable="false" role="checkbox" aria-checked="'+checked+'" tabindex="0">'+(checked==='true'?'☑':'☐')+'</span>';
      function caretAfterTodo(todo){
        const range=document.createRange();let next=todo.nextSibling;
        if(!next || next.nodeType!==3){next=document.createTextNode('\u00a0');caretSpaces.add(next);todo.after(next);}
        if(next.nodeValue.length===0){next.nodeValue='\u00a0';caretSpaces.add(next);}
        range.setStart(next,/^[ \u00a0]/.test(next.nodeValue)?1:0);
        range.collapse(true);root.focus();const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);savedRange=range.cloneRange();
      }
      function toggleTodo(event){
        const todo=event.target.closest('[data-docvault-todo]');
        if(!todo || !root.contains(todo) || root.contentEditable!=='true')return;
        if(event.type==='keydown' && event.key!==' ')return;
        event.preventDefault();
        const range=document.createRange();
        // WebKit treats a styled noneditable control as atomic. Temporarily allow
        // its replacement so insertHTML replaces rather than duplicates the box.
        todo.contentEditable='true';range.selectNode(todo);
        const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);
        try { document.execCommand('insertHTML',false,todoHTML(todo.getAttribute('data-docvault-todo')==='true'?'false':'true')); }
        finally { if(todo.isConnected)todo.contentEditable='false'; }
        restoreTodoControls();dirty=true;publish();
      }
      root.addEventListener('click',toggleTodo);root.addEventListener('keydown',toggleTodo);
      root.addEventListener('click',event=>{
        if(root.contentEditable!=='true' || event.target.closest('[data-docvault-todo]'))return;
        const item=event.target.closest('li');
        if(item && root.contains(item)){
          const todo=Array.from(item.children).find(node=>node.hasAttribute('data-docvault-todo'));
          if(todo){
            const prose=item.cloneNode(true);prose.querySelectorAll('[data-docvault-todo]').forEach(node=>node.remove());
            if(!prose.textContent.trim() && !prose.querySelector('img,table,hr,[data-docvault-media]')){caretAfterTodo(todo);return;}
          }
        }
        // Older drafts may contain loose checkbox lines, without an li wrapper.
        // Target the box on the clicked visual row; never rewrite their structure.
        const todo=Array.from(root.querySelectorAll('[data-docvault-todo]')).find(node=>{
          const rect=node.getBoundingClientRect(),next=node.nextSibling;
          const empty=!next || (next.nodeType===3?!next.nodeValue.trim():next.localName==='br' || next.hasAttribute('data-docvault-todo'));
          return empty && event.clientX>rect.right && event.clientY>=rect.top && event.clientY<=rect.bottom;
        });
        if(todo)caretAfterTodo(todo);
      });
      window.docvaultFormat=action=>{
        if (!['bold','italic','underline','insertUnorderedList','insertOrderedList','checkbox','checklist','table2','table3','table4','tableRow','tableColumn'].includes(action) || root.contentEditable!=='true') return false;
        const selection=window.getSelection();
        if (savedRange && root.contains(savedRange.commonAncestorContainer)) {selection.removeAllRanges();selection.addRange(savedRange);}
        if (!selection.rangeCount) return false;
        const range=selection.getRangeAt(0);
        if (!root.contains(range.commonAncestorContainer)) return false;
        if (Array.from(root.querySelectorAll('[data-docvault-media]')).some(node=>range.intersectsNode(node))) return false;
        root.focus();
        const element=range.startContainer.nodeType===1?range.startContainer:range.startContainer.parentElement;
        const cellHTML='<td style="border:1px solid #ccc;padding:8px;min-width:40px;height:24px"><br></td>';
        let applied=false;
        const previousTodos=new Set(root.querySelectorAll('[data-docvault-todo]'));
        if(action==='checklist'){
          const block=element.closest('p,div,li,pre');
          if(!block || !root.contains(block) || block.querySelector('[data-docvault-media],table,ul,ol'))return false;
          if(block.querySelector('[data-docvault-todo]'))return true;
          if(block===root && root.querySelector('p,div,pre'))return false;
          const html='<ul style="list-style-type:none;padding-left:0"><li>'+todoHTML('false')+' '+block.innerHTML+'</li></ul>';
          if(block===root)range.selectNodeContents(root);else range.selectNode(block);
          selection.removeAllRanges();selection.addRange(range);
          applied=document.execCommand('insertHTML',false,html);
        }else if(['table2','table3','table4'].includes(action)){
          if(!range.collapsed || element.closest('table'))return false;
          const count=Number(action.slice(-1));
          const html='<table style="border-collapse:collapse;width:100%"><tbody>'+('<tr>'+cellHTML.repeat(count)+'</tr>').repeat(count)+'</tbody></table><p><br></p>';
          applied=document.execCommand('insertHTML',false,html);
        }else if(['tableRow','tableColumn'].includes(action)){
          const table=element.closest('table');
          if(!table || !root.contains(table) || !range.collapsed || table.querySelector('[data-docvault-media],table'))return false;
          const rows=Array.from(table.rows),width=rows[0]?.cells.length;
          if(!width || rows.length>=12 || width>=12 || rows.some(row=>row.cells.length!==width || Array.from(row.cells).some(cell=>cell.colSpan!==1 || cell.rowSpan!==1)))return false;
          const position=Array.from(root.querySelectorAll('table')).indexOf(table),copy=table.cloneNode(true);
          if(action==='tableRow'){
            const row=copy.insertRow();row.innerHTML=cellHTML.repeat(width);
          }else Array.from(copy.rows).forEach(row=>row.insertAdjacentHTML('beforeend',cellHTML));
          range.selectNode(table);selection.removeAllRanges();selection.addRange(range);
          applied=document.execCommand('insertHTML',false,copy.outerHTML);
          const updated=root.querySelectorAll('table')[position];
          if(applied && updated){
            const cell=action==='tableRow'?updated.rows[updated.rows.length-1].cells[0]:updated.rows[0].cells[width];
            const caret=document.createRange();caret.selectNodeContents(cell);caret.collapse(true);
            selection.removeAllRanges();selection.addRange(caret);savedRange=caret.cloneRange();
          }
        }else applied=action==='checkbox' ? document.execCommand('insertHTML',false,todoHTML('false')+' ') : document.execCommand(action,false,null);
        if (applied) {
          restoreTodoControls();
          if(action==='checkbox') {const todo=Array.from(root.querySelectorAll('[data-docvault-todo]')).find(node=>!previousTodos.has(node));if(todo)caretAfterTodo(todo);}
          dirty=true;publish();
        }
        return applied;
      };

      root.addEventListener('keydown',event=>{
        if(root.contentEditable!=='true' || event.isComposing || event.metaKey || event.ctrlKey || event.altKey)return;
        const selection=window.getSelection();if(!selection.rangeCount || !selection.isCollapsed)return;
        const range=selection.getRangeAt(0);if(!root.contains(range.commonAncestorContainer))return;
        const element=range.startContainer.nodeType===1?range.startContainer:range.startContainer.parentElement;
        const cell=element.closest('td,th');
        if(event.key==='Tab' && cell){
          const table=cell.closest('table'),cells=Array.from(table.querySelectorAll('td,th')).filter(item=>item.closest('table')===table);
          const index=cells.indexOf(cell)+(event.shiftKey?-1:1);
          if(index>=0 && index<cells.length){
            event.preventDefault();const caret=document.createRange();caret.selectNodeContents(cells[index]);caret.collapse(true);
            selection.removeAllRanges();selection.addRange(caret);savedRange=caret.cloneRange();
          }
          return;
        }
        if(event.key==='Enter' && !event.shiftKey){
          const item=element.closest('li');if(!item || !root.contains(item) || item.querySelector('[data-docvault-media]'))return;
          const todo=Array.from(item.children).find(node=>node.hasAttribute('data-docvault-todo'));if(!todo)return;
          event.preventDefault();
          const prose=item.cloneNode(true);prose.querySelectorAll('[data-docvault-todo]').forEach(node=>node.remove());
          if(!prose.textContent.trim() && !prose.querySelector('table,img,hr')){
            todo.contentEditable='true';
            const remove=document.createRange();remove.selectNodeContents(item);selection.removeAllRanges();selection.addRange(remove);
            try { document.execCommand('delete'); } finally { if(todo.isConnected)todo.contentEditable='false'; }
            document.execCommand('insertParagraph');
          }else{
            document.execCommand('insertParagraph');
            const caret=selection.rangeCount?selection.getRangeAt(0):null;
            const node=caret?(caret.startContainer.nodeType===1?caret.startContainer:caret.startContainer.parentElement):null;
            const next=node?.closest('li');
            if(next && !next.querySelector('[data-docvault-todo]')){
              const start=document.createRange();start.selectNodeContents(next);start.collapse(true);
              selection.removeAllRanges();selection.addRange(start);
              document.execCommand('insertHTML',false,todoHTML('false')+' ');
              restoreTodoControls();const todo=next.querySelector('[data-docvault-todo]');if(todo)caretAfterTodo(todo);
            }
          }
          restoreTodoControls();dirty=true;publish();
        }
      });
      root.addEventListener('blur',()=>{if (dirty) {clearTimeout(timer);publish();}});
      let pasteRange=null;
      window.docvaultInsertImage=(token,hash)=>{
        const selection=getSelection(),range=pasteRange || (selection.rangeCount ? selection.getRangeAt(0) : null);
        if(!range || !root.contains(range.commonAncestorContainer) || root.contentEditable!=='true')return false;
        selection.removeAllRanges();selection.addRange(range);pasteRange=null;
        const key='paste-'+token;media[key]='<en-media hash="'+hash+'" type="image/png"/>';
        pastedImages.set('docvault-note://resource/'+token,media[key]);
        const ok=document.execCommand('insertHTML',false,'<span data-docvault-media="'+key+'" contenteditable="false"><img style="max-width:100%;height:auto" src="docvault-note://resource/'+token+'"></span>');
        root.querySelectorAll('img').forEach(img=>{if(pastedImages.has(img.getAttribute('src'))){img.style.maxWidth='100%';img.style.height='auto';}});
        publish();return ok;
      };
      root.addEventListener('paste',event=>{event.preventDefault();
        if(Array.from(event.clipboardData.types).some(type=>type.startsWith('image/')) || Array.from(event.clipboardData.items).some(item=>item.type.startsWith('image/'))) {
          const selection=getSelection();pasteRange=selection.rangeCount ? selection.getRangeAt(0).cloneRange() : null;
          window.webkit.messageHandlers.noteEdit.postMessage({pasteImage:'true'});return;
        }
        document.execCommand('insertText',false,event.clipboardData.getData('text/plain'));
      });
      root.addEventListener('drop',event=>event.preventDefault());
    })();
    """#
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
    var images:[String:Data]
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

@MainActor private final class InlineEditorBridge:NSObject,WKScriptMessageHandler {
    let changed:@MainActor (String,String)->Void
    let focused:@MainActor ()->Void
    let pasteImage:@MainActor ()->Void
    init(changed:@escaping @MainActor (String,String)->Void,focused:@escaping @MainActor ()->Void,pasteImage:@escaping @MainActor ()->Void) { self.changed=changed;self.focused=focused;self.pasteImage=pasteImage }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
        guard message.frameInfo.isMainFrame,let value=message.body as? [String:String] else { return }
        if value["pasteImage"] == "true" { pasteImage();return }
        if value["focus"] == "true" { focused();return }
        guard let enml=value["enml"],let text=value["text"],enml.utf8.count <= 5_000_000 else { return }
        changed(enml,text)
    }
}
