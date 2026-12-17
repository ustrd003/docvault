import SwiftUI
import AppKit
import WebKit
import DocVaultServices
import DocVaultCore
import UniformTypeIdentifiers
import PDFKit

/// Same native file selection and size/security-scope handling for every note.
@MainActor private func chooseNoteAttachment() async throws -> RichNoteAsset? {
    let panel=NSOpenPanel();panel.canChooseDirectories=false;panel.allowsMultipleSelection=false
    guard panel.runModal() == .OK,let url=panel.url else { return nil }
    let data=try await Task.detached {
        let access=url.startAccessingSecurityScopedResource();defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 25_000_000 else { throw LibraryStorageError.invalid("Choose a file up to 25 MB.") }
        let data=try Data(contentsOf:url)
        guard data.count <= 25_000_000 else { throw LibraryError.invalidState };return data
    }.value
    return try RichNoteEditing.newAsset(name:url.lastPathComponent,mime:UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "application/octet-stream",data:data)
}
@MainActor func addAttachmentToNote(_ model:LibraryViewModel) async {
    guard let id=model.selectedID else { return };let library=model.libraryID
    do { if let asset=try await chooseNoteAttachment() { try await model.addNoteAttachment(asset,to:id,library:library) } }
    catch { model.errorMessage="Attachment was not added; existing content and drafts are retained. "+error.localizedDescription }
}

@MainActor private final class RichEditingSession:ObservableObject {
    @Published var dirty=false
    weak var view:NSTextView?
    var initial=NSAttributedString(string:"")
    var assets:[RichNoteAsset]=[]
    func value() -> NSAttributedString { view?.attributedString() ?? initial }
    func format(_ action:String) {
        guard let view else { return }; view.window?.makeFirstResponder(view)
        switch action {
        case "bold","italic":
            let range=view.selectedRange(),mask:NSFontTraitMask=action == "bold" ? .boldFontMask : .italicFontMask
            func changed(_ font:NSFont) -> NSFont {
                let present=NSFontManager.shared.traits(of:font).contains(mask)
                return present ? NSFontManager.shared.convert(font,toNotHaveTrait:mask) : NSFontManager.shared.convert(font,toHaveTrait:mask)
            }
            if range.length == 0 { var attributes=view.typingAttributes;attributes[.font]=changed(attributes[.font] as? NSFont ?? .systemFont(ofSize:15));view.typingAttributes=attributes }
            else {
                let selected=NSMutableAttributedString(attributedString:view.attributedString().attributedSubstring(from:range))
                selected.enumerateAttribute(.font,in:NSRange(location:0,length:selected.length)) { font,part,_ in selected.addAttribute(.font,value:changed(font as? NSFont ?? .systemFont(ofSize:15)),range:part) }
                view.insertText(selected,replacementRange:range);view.setSelectedRange(range);dirty=true
            }
        case "underline":view.underline(nil)
        case "font":NSFontManager.shared.orderFrontFontPanel(nil)
        default:break
        }
    }
    func insert(_ asset:RichNoteAsset) {
        guard let view else { return }
        let selected=assets.first(where:{ $0.md5 == asset.md5 && $0.sha256 == asset.sha256 }) ?? asset
        if !assets.contains(where:{ $0.id == selected.id }) { assets.append(selected) }
        let range=view.selectedRange();view.insertText(RichNoteEditing.attachment(selected),replacementRange:range)
        view.setSelectedRange(NSRange(location:range.location+1,length:0));dirty=true
    }
}
private struct NativeRichEditor:NSViewRepresentable {
    let session:RichEditingSession
    final class Coordinator:NSObject,NSTextViewDelegate {
        let session:RichEditingSession
        init(_ session:RichEditingSession) { self.session=session }
        func textDidChange(_ notification:Notification) { session.dirty=true }
    }
    func makeCoordinator() -> Coordinator { Coordinator(session) }
    final class Editor:NSTextView {
        override func paste(_ sender:Any?) {
            if let value=NSPasteboard.general.string(forType:.string) { insertText(value,replacementRange:selectedRange()) }
        }
        override func readSelection(from pboard:NSPasteboard,type:NSPasteboard.PasteboardType) -> Bool {
            guard type == .string else { return false };return super.readSelection(from:pboard,type:type)
        }
    }
    func makeNSView(context:Context) -> NSScrollView {
        let scroll=NSScrollView();scroll.hasVerticalScroller=true;scroll.borderType = .bezelBorder
        let text=Editor(frame:.init(x:0,y:0,width:650,height:450))
        text.isRichText=true;text.importsGraphics=false;text.allowsUndo=true;text.isAutomaticLinkDetectionEnabled=false
        text.isAutomaticDataDetectionEnabled=false;text.isVerticallyResizable=true;text.isHorizontallyResizable=false
        text.autoresizingMask = [.width];text.textContainer?.widthTracksTextView=true
        text.textContainerInset = .init(width:16,height:16)
        text.textStorage?.setAttributedString(session.initial);text.delegate=context.coordinator
        scroll.documentView=text;session.view=text;return scroll
    }
    func updateNSView(_ view:NSScrollView,context:Context) { }
}
struct NoteEditorWorkspace:View {
    @ObservedObject var model:LibraryViewModel
    let record:DocumentMetadata?
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session=RichEditingSession()
    @State private var title="Untitled note"
    @State private var message=""
    @State private var loading=true
    @State private var saving=false
    @State private var discard=false
    @State private var failedLoad=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(record == nil ? "New Note" : "Edit Note").font(.title2.bold())
            if record == nil { TextField("Title",text:$title) } else { Text(record!.displayTitle).font(.headline) }
            Text("Rich editing preserves supported text styles and tables. Complex source CSS may simplify; Original Formatting and all original attachments remain preserved. Paste inserts text; use Add Attachment for files.").font(.caption)
            HStack {
                Button("Bold") { session.format("bold") }.keyboardShortcut("b",modifiers:.command)
                Button("Italic") { session.format("italic") }.keyboardShortcut("i",modifiers:.command)
                Button("Underline") { session.format("underline") }.keyboardShortcut("u",modifiers:.command)
                Button("Fonts…") { session.format("font") }
                Button("Add Attachment…") { addAttachment() }
            }.disabled(loading || saving || failedLoad)
            if loading { ProgressView("Loading verified note…").frame(maxWidth:.infinity,maxHeight:.infinity) }
            else if failedLoad { ContentUnavailableView("Editing unavailable",systemImage:"exclamationmark.triangle",description:Text("The note was not changed. Original viewing remains available.")) }
            else { NativeRichEditor(session:session) }
            if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled) }
            HStack {
                Button("Cancel") { if session.dirty { discard=true } else { dismiss() } }.keyboardShortcut(.cancelAction).disabled(saving)
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("Save Note") { Task { await save() } }.keyboardShortcut(.defaultAction).disabled(loading || saving || failedLoad || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(minWidth:700,minHeight:520)
        .task {
            do {
                if let record { let document=try await model.editableNote(record.id);session.assets=document.assets;session.initial=try RichNoteEditing.decode(document);title=record.displayTitle }
                else { session.initial=NSAttributedString(string:"",attributes:[.font:NSFont.systemFont(ofSize:15)]) }
                loading=false
            } catch { loading=false;failedLoad=true;message="Editing could not start safely. "+error.localizedDescription }
        }
        .interactiveDismissDisabled(session.dirty || saving)
        .confirmationDialog("Discard unsaved note changes?",isPresented:$discard) { Button("Discard Changes",role:.destructive) { dismiss() };Button("Keep Editing",role:.cancel) {} }
    }
    private func save() async {
        saving=true;defer { saving=false }
        do { let document=try RichNoteEditing.encode(session.value(),assets:session.assets)
            try await model.writeNote(id:record?.id,title:title,text:document.text,revision:record?.revision.id,rich:document);session.dirty=false;dismiss()
        } catch { message="Save failed; your edits remain open. "+error.localizedDescription }
    }
    private func addAttachment() {
        Task { do { if let asset=try await chooseNoteAttachment() { session.insert(asset) } } catch { message=error.localizedDescription } }
    }
}
struct NoteDocumentWorkspace:View,Equatable {
    nonisolated static func == (lhs:Self,rhs:Self) -> Bool { lhs.record == rhs.record && lhs.model === rhs.model }
    let record:DocumentMetadata
    let model:LibraryViewModel
    var startEditing=false
    var attachmentsChanged:(UUID,NoteAttachmentActions)->Void = { _,_ in }
    var actionsChanged:(UUID,[NoteCommand:()->Void])->Void = { _,_ in }
    var controlsChanged:(UUID,AnyView?)->Void = { _,_ in }
    @State private var inlineDocument:RichNoteDocument?
    @State private var inlineRevision:UUID?
    @State private var inlineBaseline=""
    @State private var inlineTitle=""
    @State private var loadEpoch=UUID()
    private var editableTitle:Bool { record.importSource == "native-note" && record.status == .awaitingReview }
    @State private var inlineDirty=false
    @State private var editingFocused=false
    @State private var inlineSessionID=UUID()
    @State private var inlineSaving=false
    @State private var discardInline=false
    @State private var content:SafeNoteContent?
    @State private var rich:RichNotePreview?
    @State private var webView:OfflineRichNoteWebView?
    @State private var mode="unified"
    @State private var message=""
    @State private var editing=false
    @State private var attachmentSheet=false
    @State private var formattingDetails=false
    @State private var attachmentDetails=false
    @State private var attachmentLoading=false
    @State private var preview:AttachmentChoice?
    @State private var external:Int?
    @State private var attachmentIndex=0
    @State private var attachmentError=""
    @State private var added:[RichNoteAsset]=[]
    private var originalCount:Int { record.migration?.resources.count ?? 0 }
    private var resources:[MigratedResource] {
        (record.migration?.resources ?? [])+added.map { .init(file:.init(path:"rich-assets/"+$0.id.uuidString,sha256:$0.sha256,bytes:Int64($0.data?.count ?? 0)),mime:$0.mime,originalFilename:$0.name,md5:$0.md5,attributes:[:]) }
    }
    private var noteControls:some View {
        HStack {
                if editingFocused,mode == "unified",canInlineEdit,webView?.previewReady == true {
                    InlineFormattingToolbar(attach:{ Task { await addAttachmentToNote(model) } }) { action in Task { await format(action) } }
                }
                Spacer()
                if inlineDirty {
                    Text("Unsaved note edits").font(.caption)
                    Button("Save Note") { Task { await saveInline() } }.disabled(inlineSaving)
                    Button("Discard Edits…") { discardInline=true }.disabled(inlineSaving)
                }
            }.controlSize(.regular).frame(minHeight:36).fixedSize(horizontal:false,vertical:true)
                .padding(.vertical,4).background(Color(nsColor:.windowBackgroundColor)).zIndex(1)
    }
    private func format(_ action:String) async {
        do { if try await webView?.formatInlineSelection(action) != true { message=action.hasPrefix("table") ? "Place the caret in text to insert a table, or in a simple table cell to add a row or column. Attachment and merged-cell edits are protected." : "Click in the note text or select text before formatting." } }
        catch { message="Formatting unavailable; your note edits remain open." }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if editableTitle {
                TextField("Title",text:Binding(get:{ inlineTitle },set:{ value in
                    let title=String(value.prefix(200));guard title != inlineTitle else { return }
                    loadEpoch=UUID();inlineTitle=title;inlineDirty=true
                    Task { _ = await flushInline() }
                })).font(.title.bold()).textFieldStyle(.plain).accessibilityIdentifier("inlineNoteTitle")
                    .disabled(inlineSaving || inlineDocument == nil || mode != "unified")
                    .onSubmit { webView?.focusInlineEditor() }
            }
            if mode == "original" { Text("Original imported ENML. Current edits and every previous revision remain preserved.").font(.caption) }
            if mode == "attachment" {
                if attachmentLoading { ProgressView("Loading verified attachment…").frame(maxWidth:.infinity,maxHeight:.infinity) }
                else if let preview { AttachmentPreview(choice:preview).id(preview.id).frame(maxWidth:.infinity,maxHeight:.infinity) }
                else { unavailableAttachment }
            } else if mode != "plain",let rich {
                RichENMLWebView(preview:rich,failed:{ error in message=error;mode="plain" },attachmentSelected:showAttachment,created:{ view in webView=view;registerInlineFlush();publishActions() },ready:{ Task { await inlineReady() } },focused:{ editingFocused=true;publishActions() },edited:inlineEditHandler,acceptImage:{ asset in
                    guard record.importSource == "native-note",model.selectedID == record.id,!inlineSaving,mode == "unified",canInlineEdit,var document=inlineDocument,document.assets.count < 128,document.assets.reduce(0,{ $0+($1.data?.count ?? 0) })+(asset.data?.count ?? 0) <= 64_000_000 else { return false }
                    if !document.assets.contains(where:{ $0.md5 == asset.md5 && $0.sha256 == asset.sha256 }) { document.assets.append(asset) };loadEpoch=UUID();inlineDocument=document;return true
                })
                    .id(rich.id).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if let content { SafeNoteTextView(content:content) }
            else { ProgressView("Loading verified note…").frame(maxWidth:.infinity,maxHeight:.infinity) }
            if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled) }
        }.padding(.horizontal,16).padding(.bottom,16).padding(.top,4)
        .clipped()
        .task(id:record.revision.id) {
            let epoch=UUID();loadEpoch=epoch
            let library=model.libraryID
            guard !inlineDirty,!inlineSaving else { return }
            do {
                let document=try await model.editableNote(record.id)
                let draft=try await model.inlineDraft(record.id)
                let plain=try await model.noteContent(record.id)
                let preview:RichNotePreview
                if let draft { preview=try await model.inlinePreview(record.id,enml:draft.document.enml) }
                else { preview=try await model.richNotePreview(record.id) }
                guard mayApplyLoad(epoch,library:library) else { return }
                clearAttachment();webView=nil;mode="unified";message=""
                inlineDocument=draft?.document ?? document;inlineRevision=draft?.revision ?? record.revision.id
                inlineTitle=draft?.title ?? (record.displayTitle == "Untitled note" ? "" : record.displayTitle)
                inlineDirty=draft != nil;added=document.assets.filter { $0.data != nil }
                content=plain;rich=preview;publishActions()
            } catch {
                guard mayApplyLoad(epoch,library:library) else { return }
                message="Note refresh failed; current edits remain retained. "+error.localizedDescription
            }
        }
        .onChange(of:mode) { Task { if mode == "unified" || mode == "original" { if mode == "unified",inlineDirty,let inlineDocument { rich=try? await model.inlinePreview(record.id,enml:inlineDocument.enml) } else { await loadRich(original:mode == "original") } };publishActions() } }
        .onChange(of:inlineDirty) { publishActions() }
        .onChange(of:inlineSaving) { publishActions() }
        .onDisappear {
            loadEpoch=UUID()
            InlineDraftTermination.shared.flushes[inlineSessionID]=nil
            if model.inlineOwner == record.id { model.inlineFlush=nil;model.inlineOwner=nil }
        }
        .confirmationDialog("Discard this note’s unsaved edits? The saved note and originals remain unchanged.",isPresented:$discardInline) {
            Button("Discard Edits",role:.destructive) { Task { do { try await model.clearInlineDraft(record.id);inlineDirty=false;inlineTitle=record.displayTitle == "Untitled note" ? "" : record.displayTitle;inlineDocument=try await model.editableNote(record.id);inlineRevision=record.revision.id;await loadRich(original:false);publishActions() } catch { message=error.localizedDescription } } }
        }
        .task(id:"\(record.id)-\(record.revision.id)-\(mode)-\(attachmentIndex)") { if mode == "attachment" { await loadAttachment() } }
        .sheet(isPresented:$formattingDetails) {
            VStack(alignment:.leading,spacing:16) {
                HStack { Text("Formatting & Coverage").font(.headline);Spacer();Button("Done") { formattingDetails=false } }
                ScrollView { VStack(alignment:.leading,spacing:12) { ForEach(rich?.warnings ?? [],id:\.self) { Text($0).textSelection(.enabled) } } }
            }.padding(20).frame(width:560,height:300)
        }
        .sheet(isPresented:$attachmentDetails) {
            VStack(alignment:.leading,spacing:16) {
                HStack { Text("Original Attachments & Added Files").font(.headline);Spacer();Button("Done") { attachmentDetails=false } }
                    ScrollView {
                        ForEach(Array(resources.enumerated()),id:\.offset) { index,resource in
                            HStack {
                                Text(NoteAttachmentPresentation.label(resource,index:index)).lineLimit(2)
                                Text(resource.mime).font(.caption)
                                Spacer()
                                Button("View") { attachmentDetails=false;showAttachment(index) }
                                Button("Export…") { exportAttachment(index) }.disabled(resource.file == nil)
                                Button("Open…") { external=index }.disabled(resource.file == nil)
                            }
                            if resource.file == nil { Text("Missing archived attachment; no substitute file is used.").font(.caption) }
                        }
                    }.frame(minHeight:180)
            }.padding(20).frame(minWidth:640,minHeight:260)
        }
        .sheet(isPresented:$editing) { NoteEditorWorkspace(model:model,record:record) }
        .sheet(isPresented:$attachmentSheet) {
            VStack {
                HStack { Text(preview?.title ?? (resources.indices.contains(attachmentIndex) ? NoteAttachmentPresentation.label(resources[attachmentIndex],index:attachmentIndex) : "Attachment")).font(.headline);Spacer();Button("Done") { attachmentSheet=false } }.padding(12)
                if attachmentLoading { ProgressView("Loading verified attachment…").frame(maxWidth:.infinity,maxHeight:.infinity) }
                else if let preview { AttachmentPreview(choice:preview) }
                else { unavailableAttachment }
            }.frame(minWidth:600,minHeight:500)
        }
        .onChange(of:attachmentSheet) { if !attachmentSheet,mode != "attachment" { clearAttachment() } }
        .onDisappear { clearAttachment();actionsChanged(record.id,[:]) }
        .confirmationDialog("Open a verified copy in its default application?",isPresented:Binding(get:{ external != nil },set:{ if !$0 { external=nil } })) {
            if let index=external { Button("Open Attachment") { external=nil;Task { do { let url=try await attachmentCopy(index);if !NSWorkspace.shared.open(url) { message="No application could open this attachment." } } catch { message=error.localizedDescription } } } }
            Button("Cancel",role:.cancel) { external=nil }
        } message: { Text("External applications may run active content or access the network. DocVault preserves the archived original; changes to the exported copy are not saved into the library.") }
    }
    private var unavailableAttachment:some View {
        VStack { ContentUnavailableView("Attachment unavailable",systemImage:"doc.badge.ellipsis",description:Text(attachmentError.isEmpty ? "Choose a file to retry. Unsupported formats can be exported or explicitly opened." : attachmentError));Button("Retry") { Task { await loadAttachment() } } }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func loadRich(original:Bool) async {
        do { let value=try await model.richNotePreview(record.id,original:original);guard !Task.isCancelled,original == (mode == "original") else { return };rich=value }
        catch { message="Formatted preview unavailable; Plain Text and verified attachments remain accessible. "+error.localizedDescription;mode="plain" }
    }
    private func showAttachment(_ index:Int) {
        attachmentIndex=index
        if mode != "attachment" { attachmentSheet=true;Task { await loadAttachment() } }
        else { Task { await loadAttachment() } }
    }
    private func attachmentCopy(_ index:Int) async throws -> URL {
        if index < originalCount { return try await model.noteAttachment(record.id,index:index,export:true) }
        guard added.indices.contains(index-originalCount) else { throw LibraryError.missingDocument }
        return try await model.exportNoteAsset(record.id,assetID:added[index-originalCount].id)
    }
    private func clearAttachment() {
        if let preview { try? FileManager.default.removeItem(at:preview.url.deletingLastPathComponent()) };preview=nil
    }
    private func loadAttachment() async {
        let index=attachmentIndex
        clearAttachment();attachmentError="";attachmentLoading=true
        defer { if attachmentIndex == index { attachmentLoading=false } }
        do {
            let url=try await attachmentCopy(index)
            guard !Task.isCancelled,index == attachmentIndex,resources.indices.contains(index) else { try? FileManager.default.removeItem(at:url.deletingLastPathComponent());return }
            preview = .init(url:url,mime:resources[index].mime,displayName:NoteAttachmentPresentation.label(resources[index],index:index));publishActions()
        } catch { attachmentError="Missing, unavailable for download, or unverifiable: "+error.localizedDescription }
    }
    private func exportAttachment(_ index:Int) {
        Task {
            do { let url=try await attachmentCopy(index);defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
                let panel=NSSavePanel();panel.nameFieldStringValue=url.lastPathComponent
                if panel.runModal() == .OK,let target=panel.url { try Data(contentsOf:url).write(to:target,options:.atomic) }
            } catch { message=error.localizedDescription }
        }
    }
    private var inlineEditHandler:(@MainActor (String,String)->Void)? {
        guard mode == "unified",canInlineEdit else { return nil }
        return { enml,text in Task { await retainInline(enml:enml,text:text) } }
    }
    private var canInlineEdit:Bool { ![.trashed,.cancelled].contains(record.status) && inlineDocument != nil && !(rich?.warnings.contains { $0.contains("Active content") || $0.contains("Unsupported ENML") || $0.contains("Unresolved") } ?? false) }
    private func inlineReady() async {
        if mode == "unified",let webView,let snapshot=try? await webView.flushInlineEditor() { inlineBaseline=snapshot.0 }
        if startEditing { editingFocused=true;webView?.focusInlineEditor() }
        publishActions()
    }
    private func registerInlineFlush() {
        guard model.selectedID == record.id else { return }
        model.inlineOwner=record.id
        model.inlineFlush={ await flushInline() }
        InlineDraftTermination.shared.flushes[inlineSessionID]={ await flushInline() }
    }
    private func mayApplyLoad(_ epoch:UUID,library:UUID?) -> Bool {
        !Task.isCancelled && loadEpoch == epoch && model.selectedID == record.id && model.libraryID == library && !inlineDirty && !inlineSaving
    }
    private func retainInline(enml:String,text:String) async {
        guard mode == "unified",canInlineEdit,var document=inlineDocument,let revision=inlineRevision,enml != inlineBaseline else { return }
        document = .init(enml:enml,text:text,assets:document.assets)
        loadEpoch=UUID();inlineDocument=document;inlineDirty=true
        do { try await model.retainInlineDraft(record.id,.init(documentID:record.id,libraryID:model.libraryID,revision:revision,document:document,title:editableTitle ? inlineTitle : nil));message="Edits retained on this Mac. Save Note to publish." }
        catch { message="Draft retention failed; keep this note open. "+error.localizedDescription }
        publishActions()
    }
    private func flushInline() async -> Bool {
        if mode == "unified",webView?.previewReady != true,inlineDirty,let document=inlineDocument,let revision=inlineRevision {
            do { try await model.retainInlineDraft(record.id,.init(documentID:record.id,libraryID:model.libraryID,revision:revision,document:document,title:editableTitle ? inlineTitle : nil));return true }
            catch { message="Draft could not be retained. Keep this note open. "+error.localizedDescription;return false }
        }
        guard mode == "unified",canInlineEdit,let webView,webView.previewReady else { return true }
        do { let snapshot=try await webView.flushInlineEditor();await retainInline(enml:snapshot.0,text:snapshot.1)
            if inlineDirty,let document=inlineDocument,let revision=inlineRevision { try await model.retainInlineDraft(record.id,.init(documentID:record.id,libraryID:model.libraryID,revision:revision,document:document,title:editableTitle ? inlineTitle : nil)) }
            return true
        } catch { message="Draft could not be retained. Keep this note open. "+error.localizedDescription;return false }
    }
    private func saveInline() async {
        guard !inlineSaving else { return }
        loadEpoch=UUID();inlineSaving=true;webView?.setInlineEditingEnabled(false)
        defer { inlineSaving=false;webView?.setInlineEditingEnabled(true) }
        guard await flushInline(),let document=inlineDocument,let revision=inlineRevision else { return }
        do {
            try await model.writeNote(id:record.id,title:editableTitle ? (inlineTitle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "Untitled note" : inlineTitle) : record.displayTitle,text:document.text,revision:revision,rich:document)
            try await model.clearInlineDraft(record.id);inlineDirty=false
            inlineRevision=model.selected?.revision.id;inlineDocument=try await model.editableNote(record.id)
            await loadRich(original:false);message="Note saved.";publishActions()
        } catch { message="Save failed; your local edits are retained. "+error.localizedDescription }
    }
    private func publishActions() {
        var commands:[NoteCommand:()->Void]=[.export:{ Task { await exportNote() } }]
        commands[.formattedView]={ Task { if await flushInline() { mode="unified" } } }
        commands[.plainView]={ Task { if await flushInline() { mode="plain" } } }
        if record.note != nil,record.migration != nil { commands[.originalView]={ Task { if await flushInline() { mode="original" } } } }
        if let rich,!rich.warnings.isEmpty { commands[.formattingCoverage]={ formattingDetails=true } }

        if mode == "attachment",let preview,preview.mime == "application/pdf" {
            commands[.printNote]={ guard let document=PDFDocument(url:preview.url),let operation=document.printOperation(for:NSPrintInfo.shared,scalingMode:.pageScaleDownToFit,autoRotate:true) else { return };operation.run() }
            commands[.pdf]={ exportAttachment(attachmentIndex) }
        } else if mode != "plain",let webView,webView.previewReady,rich?.pdfPages.isEmpty == true,!resources.contains(where:{ $0.mime.lowercased() == "application/pdf" }) {
            commands[.printNote]={ webView.printOperation(with:NSPrintInfo.shared).run() }
            commands[.pdf]={ Task { do { let bytes=try await webView.renderedPDF();let panel=NSSavePanel();panel.allowedContentTypes=[.pdf];panel.nameFieldStringValue=record.displayTitle+".pdf";if panel.runModal() == .OK,let url=panel.url { try bytes.write(to:url,options:.atomic) } } catch { message=error.localizedDescription } } }
        }
        if canInlineEdit {
            if mode == "unified",webView?.previewReady == true {
                for (command,action) in [(NoteCommand.bold,"bold"),(.italic,"italic"),(.underline,"underline")] {
                    commands[command]={ Task {
                        do { if try await webView?.formatInlineSelection(action) != true { message="Click in the note text or select text before formatting." } }
                        catch { message="Formatting unavailable; your note edits remain open." }
                    } }
                }
            }
            commands[.editNote]={ if mode != "unified" { mode="unified" } else { webView?.focusInlineEditor() } }
            if inlineDirty { commands[.saveNote]={ Task { await saveInline() } } }
        }
        attachmentsChanged(record.id,.init(items:resources.enumerated().map { index,resource in .init(id:index,title:NoteAttachmentPresentation.label(resource,index:index),preview:{ showAttachment(index) },export:{ exportAttachment(index) }) },details:resources.isEmpty ? nil : { attachmentDetails=true }))
        controlsChanged(record.id,!inlineDirty && !(editingFocused && mode == "unified" && canInlineEdit && webView?.previewReady == true) ? nil : AnyView(noteControls))
        actionsChanged(record.id,commands)
    }
    private func exportNote() async {
        do { let bytes=try await model.portableNote(record.id);let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue=record.displayTitle+".docvault-note.json";if panel.runModal() == .OK,let url=panel.url { try bytes.write(to:url,options:.atomic) } }
        catch { message="Export did not complete; no partial note was exported. "+error.localizedDescription }
    }
}
private struct SafeNoteTextView: NSViewRepresentable {
    let content: SafeNoteContent
    final class Coordinator { var runs:[NoteTextRun]? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context:Context) -> NSScrollView {
        let view = NSTextView.scrollableTextView(); if let text = view.documentView as? NSTextView { text.isEditable = false; text.isSelectable = true; text.isAutomaticLinkDetectionEnabled = false; text.textContainerInset = NSSize(width:12,height:12) }; return view
    }
    func updateNSView(_ view:NSScrollView,context:Context) {
        guard context.coordinator.runs != content.runs, let text = view.documentView as? NSTextView else { return }
        context.coordinator.runs=content.runs
        let result = NSMutableAttributedString(string:"")
        for run in content.runs {
            var font = NSFont.systemFont(ofSize:14)
            if run.bold { font = NSFontManager.shared.convert(font,toHaveTrait:.boldFontMask) }
            if run.italic { font = NSFontManager.shared.convert(font,toHaveTrait:.italicFontMask) }
            var attributes:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor.labelColor]
            if run.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            result.append(NSAttributedString(string:run.text,attributes:attributes))
        }
        if text.attributedString() != result { text.textStorage?.setAttributedString(result) }
    }
}
private struct AttachmentChoice: Identifiable {
    let id = UUID(); let url:URL; let mime:String
    var displayName:String?=nil
    var title:String {
        if let displayName,!displayName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return displayName }
        let name=url.lastPathComponent
        if name.range(of:"^[0-9a-fA-F]{64}(?:[.-]|$)",options:.regularExpression) != nil || name.isEmpty {
            return "Attachment"+(url.pathExtension.isEmpty ? "" : "."+url.pathExtension)
        }
        return name
    }
}
private struct AttachmentPreview: View {
    let choice: AttachmentChoice
    var body: some View {
        if choice.mime.lowercased() == "application/pdf" { PDFWorkspace(url:choice.url) }
        else if NoteAttachmentPresentation.supportsInline(choice.mime), let image = NSImage(contentsOf:choice.url) {
            Image(nsImage:image).resizable().scaledToFit().padding().accessibilityLabel(choice.title)
        } else {
            ContentUnavailableView("No Safe Inline Preview",systemImage:"doc",description:Text("\(choice.title) · \(choice.mime). The verified attachment is available; use Open in the Attachments menu’s Original Attachments & Added Files window."))
        }
    }
}

/// A new preview identity gets a new isolated web view/resource map.
private struct RichENMLWebView:NSViewRepresentable {
    let preview:RichNotePreview
    let failed:@MainActor (String)->Void
    let attachmentSelected:@MainActor (Int)->Void
    var created:@MainActor (OfflineRichNoteWebView)->Void = { _ in }
    var ready:@MainActor ()->Void = {}
    var focused:@MainActor ()->Void = {}
    var edited:(@MainActor (String,String)->Void)?
    var acceptImage:(@MainActor (RichNoteAsset)->Bool)?=nil
    func makeNSView(context:Context) -> OfflineRichNoteWebView {
        let view=OfflineRichNoteWebView(preview:preview,failed:failed,attachmentSelected:attachmentSelected,ready:ready,focused:focused,edited:edited,acceptImage:acceptImage)
        DispatchQueue.main.async { created(view) };return view
    }
    func updateNSView(_ view:OfflineRichNoteWebView,context:Context) { }
    static func dismantleNSView(_ view:OfflineRichNoteWebView,coordinator:()) { view.stopLoading(); view.navigationDelegate = nil }
}

/// Explicit solid labels and sizing keep native note controls legible above
/// hosted WebKit/PDF content. Enabled state remains independent.
private struct NoteControlLabel:View {
    let title:String,symbol:String
    var body:some View {
        Label(title,systemImage:symbol).font(.body).foregroundStyle(Color(nsColor:.labelColor))
            .padding(.horizontal,10).padding(.vertical,6)
            .background(RoundedRectangle(cornerRadius:6).fill(Color(nsColor:.controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius:6).stroke(Color(nsColor:.separatorColor),lineWidth:1))
    }
}

private struct InlineFormattingToolbar:View {
    var attach:(()->Void)?=nil
    let apply:(String)->Void
    private let items=[("Bold","bold","bold"),("Italic","italic","italic"),("Underline","underline","underline"),("Bulleted List","list.bullet","insertUnorderedList"),("Numbered List","list.number","insertOrderedList"),("Checklist","checkmark.square","checklist")]
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:4) {
                if let attach { Button(action:attach) { Label("Add Attachment…",systemImage:"paperclip").labelStyle(.iconOnly) }.buttonStyle(.bordered).help("Add an image or file to this note").accessibilityLabel("Add Attachment") }
                ForEach(items,id:\.0) { title,symbol,action in
                Button { apply(action) } label: { Label(title,systemImage:symbol).labelStyle(.iconOnly) }
                    .buttonStyle(.bordered).help(title).accessibilityLabel(title)
            }
                Menu {
                    Button("Insert 2 × 2 Table") { apply("table2") }
                    Button("Insert 3 × 3 Table") { apply("table3") }
                    Button("Insert 4 × 4 Table") { apply("table4") }
                    Divider()
                    Button("Add Row at End") { apply("tableRow") }
                    Button("Add Column at End") { apply("tableColumn") }
                } label: { Label("Table",systemImage:"tablecells").labelStyle(.iconOnly) }
                    .help("Insert or extend a table").accessibilityLabel("Table")
            }.padding(2)
        }.frame(maxWidth:360).frame(height:34)
    }
}

/// Commentary uses existing note revisions; the PDF stays in its original location.
struct PDFNoteWorkspace:View {
    let record:DocumentMetadata
    @ObservedObject var model:LibraryViewModel
    var attachmentsChanged:(UUID,NoteAttachmentActions)->Void = { _,_ in }
    @State private var fields=PDFNoteText()
    @State private var beforePreview:RichNotePreview?
    @State private var afterPreview:RichNotePreview?
    @State private var beforeEditor:OfflineRichNoteWebView?
    @State private var afterEditor:OfflineRichNoteWebView?
    @State private var activeEditor:OfflineRichNoteWebView?
    @State private var baseline=PDFNoteText()
    @State private var baseRevision:UUID?
    @State private var boundLibrary:UUID?
    @State private var session=UUID()
    @State private var loading=true
    @State private var saving=false
    @State private var retaining=false
    @State private var editGeneration=0
    @State private var failed=false
    @State private var message=""
    @State private var assetPreview:AttachmentChoice?
    private var dirty:Bool { fields != baseline }
    private var editable:Bool { !loading && !failed && !saving && ![.processing,.cancelled,.trashed].contains(record.status) }
    var body:some View {
        VStack(spacing:0) {
            if activeEditor != nil,editable {
                HStack { InlineFormattingToolbar(attach:{ Task { await addAttachmentToNote(model) } }) { action in Task {
                    do { if try await activeEditor?.formatInlineSelection(action) != true { message="Place the caret in editable text, or in a simple table cell for table actions." } }
                    catch { message="Formatting unavailable; your note text is retained." }
                } };Spacer() }.padding(.horizontal,14)
            }
            writingSpace("Add text above the PDF",before:true)
            PDFWorkspace(url:model.previewURL).frame(maxWidth:.infinity,maxHeight:.infinity).layoutPriority(1).onTapGesture { activeEditor=nil }
            writingSpace("Add text below the PDF",before:false)
            if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled).padding(6) }
            if dirty {
                HStack { Text("Unsaved note text").font(.caption);Spacer();Button("Save Note") { Task { await save() } }.keyboardShortcut("s",modifiers:.command).disabled(!editable) }.padding(8)
            }
        }
        .sheet(item:$assetPreview,onDismiss:clearAssetPreview) { choice in
            VStack { HStack { Text(choice.title);Spacer();Button("Done") { clearAssetPreview() } }.padding();AttachmentPreview(choice:choice) }.frame(minWidth:600,minHeight:500)
        }
        .task { await load();publishAttachments() }
        .onChange(of:fields.assets) { publishAttachments() }
        .onChange(of:fields) { if !loading && !saving && !retaining { Task { _ = await retain() } } }
        .onChange(of:editable) { beforeEditor?.setInlineEditingEnabled(editable);afterEditor?.setInlineEditingEnabled(editable) }
        .onChange(of:record.revision.id) { if !dirty && !saving { Task { await load() } } }
        .onDisappear {
            InlineDraftTermination.shared.flushes[session]=nil
            if model.inlineOwner == record.id { model.inlineOwner=nil;model.inlineFlush=nil }
        }
    }
    private func writingSpace(_ hint:String,before:Bool) -> some View {
        Group {
            if let preview=before ? beforePreview : afterPreview {
                RichENMLWebView(preview:preview,failed:{ message=$0 },attachmentSelected:{ index in if fields.assets.indices.contains(index) { presentAsset(fields.assets[index]) } },created:{ view in
                    if before { beforeEditor=view } else { afterEditor=view }
                },ready:{ (before ? beforeEditor : afterEditor)?.setInlineEditingEnabled(editable) },focused:{
                    activeEditor=before ? beforeEditor : afterEditor
                },edited:{ enml,text in
                    guard editable,model.selectedID == record.id,boundLibrary == model.libraryID else { return }
                    do { try fields.setSection(.init(enml:enml,text:text),before:before);editGeneration += 1 }
                    catch { failed=true;message="The edit could not be retained safely. Keep this note open." }
                })
                .id(preview.id)
                .overlay(alignment:.topLeading) {
                    if (before ? fields.before : fields.after).isEmpty { Text(hint).foregroundStyle(.secondary).font(.body).padding(.horizontal,8).padding(.top,8).allowsHitTesting(false) }
                }
            } else if failed { Text("Note text unavailable. The original PDF is unchanged.").font(.caption).foregroundStyle(.secondary) } else { ProgressView() }
        }.frame(height:max(60,min(140,CGFloat((before ? fields.before : fields.after).components(separatedBy:"\n").count)*20+24)))
            .padding(.horizontal,14).padding(.vertical,4).disabled(!editable).accessibilityLabel(hint)
    }
    private func publishAttachments() {
        attachmentsChanged(record.id,.init(items:[.init(id:-1,title:record.approved?.filename ?? record.reviewDraft?.filename ?? record.displayTitle,preview:{ presentPrimary() },export:{ presentPrimary(export:true) })]+fields.assets.enumerated().filter { $0.element.sha256 != record.sha256 }.map { index,asset in
            .init(id:index,title:asset.name,preview:(asset.mime.hasPrefix("image/") || asset.mime == "application/pdf") ? { presentAsset(asset) } : nil,export:{ presentAsset(asset,export:true) })
        }))
    }
    private func presentPrimary(export:Bool=false) {
        Task { do {
            let url=try await model.exportPrimaryPDF(record.id)
            if export {
                defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
                let panel=NSSavePanel();panel.nameFieldStringValue=record.originalFilename
                if panel.runModal() == .OK,let target=panel.url { try Data(contentsOf:url).write(to:target,options:.atomic) }
            } else { clearAssetPreview();assetPreview = .init(url:url,mime:"application/pdf",displayName:record.approved?.filename ?? record.reviewDraft?.filename ?? record.displayTitle) }
        } catch { message="Original PDF unavailable or unverifiable: "+error.localizedDescription } }
    }
    private func clearAssetPreview() {
        if let assetPreview { try? FileManager.default.removeItem(at:assetPreview.url.deletingLastPathComponent()) };assetPreview=nil
    }
    private func presentAsset(_ asset:RichNoteAsset,export:Bool=false) {
        Task { do {
            let url=try await model.exportNoteAsset(record.id,assetID:asset.id)
            if export {
                defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
                let panel=NSSavePanel();panel.nameFieldStringValue=asset.name
                if panel.runModal() == .OK,let target=panel.url { try Data(contentsOf:url).write(to:target,options:.atomic) }
            } else { clearAssetPreview();assetPreview = .init(url:url,mime:asset.mime,displayName:asset.name) }
        } catch { message="Attachment unavailable or unverifiable: "+error.localizedDescription } }
    }
    private func load() async {
        loading=true;failed=false;defer { loading=false }
        do {
            let saved=try PDFNoteText(document:await model.editableNote(record.id))
            guard !Task.isCancelled,model.selectedID == record.id else { return }
            fields=saved;baseline=saved;baseRevision=record.revision.id;boundLibrary=model.libraryID
            do {
                if let draft=try await model.inlineDraft(record.id) { fields=try PDFNoteText(document:draft.document);baseRevision=draft.revision;message="Recovered note text retained on this Mac." }
            } catch { message=error.localizedDescription }
            beforePreview=try await model.inlinePreview(record.id,enml:fields.section(before:true).enml)
            afterPreview=try await model.inlinePreview(record.id,enml:fields.section(before:false).enml)
            activeEditor=nil
            model.inlineOwner=record.id;model.inlineFlush={ await retain() }
            InlineDraftTermination.shared.flushes[session]={ await retain() }
        } catch { failed=true;message="Note text could not be loaded safely. The original PDF remains available. "+error.localizedDescription }
    }
    private func retain() async -> Bool {
        guard !saving,!retaining,let revision=baseRevision else { return false }
        retaining=true;defer { retaining=false }
        do {
            let generation=editGeneration
            var captured=fields
            if let beforeEditor,beforeEditor.previewReady { let value=try await beforeEditor.flushInlineEditor();try captured.setSection(.init(enml:value.0,text:value.1),before:true) }
            if let afterEditor,afterEditor.previewReady { let value=try await afterEditor.flushInlineEditor();try captured.setSection(.init(enml:value.0,text:value.1),before:false) }
            guard model.selectedID == record.id,boundLibrary == model.libraryID else { return false }
            guard generation == editGeneration else { return false }
            fields=captured
            guard dirty else { return true }
            try await model.retainInlineDraft(record.id,.init(documentID:record.id,libraryID:boundLibrary,revision:revision,document:fields.document));message="Note text retained on this Mac. Save Note to publish.";return true }
        catch { message="Draft could not be retained; keep this document open. "+error.localizedDescription;return false }
    }
    private func save() async {
        guard editable,await retain(),let revision=baseRevision else { return }
        let value=fields
        saving=true;defer { saving=false }
        do {
            try await model.writeNote(id:record.id,title:record.displayTitle,text:value.document.text,revision:revision,rich:value.document)
            baseline=value;baseRevision=model.selected?.revision.id
            try await model.clearInlineDraft(record.id);message="Note text saved. Original PDF unchanged."
        } catch { message="Save failed; your local note text is retained. "+error.localizedDescription }
    }
}
