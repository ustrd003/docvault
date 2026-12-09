import SwiftUI
import AppKit
import WebKit
import DocVaultServices
import DocVaultCore

struct NoteEditorWorkspace: View {
    @ObservedObject var model: LibraryViewModel
    let record: DocumentMetadata?
    @Environment(\.dismiss) private var dismiss
    @State private var title = "Untitled note"
    @State private var text = ""
    @State private var initial = ""
    @State private var message = ""
    @State private var loading = true
    @State private var saving = false
    @State private var discard = false
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(record == nil ? "New Note" : "Edit Note").font(.title2.bold())
            if let record { Text(record.displayTitle).font(.headline) }
            else { TextField("Title",text:$title) }
            if record?.migration != nil { Text("Save creates a new plain-text revision. Original ENML formatting, source metadata and attachments remain preserved.").font(.caption) }
            TextEditor(text:$text).font(.body).disabled(loading || saving).border(Color.secondary.opacity(0.3))
            if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled) }
            HStack {
                Button("Cancel") { if text != initial { discard = true } else { dismiss() } }.disabled(saving)
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("Save Note") { Task { saving = true; defer { saving = false }; do { try await model.writeNote(id:record?.id,title:title,text:text,revision:record?.revision.id); dismiss() } catch { message = error.localizedDescription } } }.disabled(loading || saving || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(minWidth:700,minHeight:500)
        .task { defer { loading = false }; if let record { do { text = try await model.noteContent(record.id).text; initial = text; title = record.displayTitle } catch { message = error.localizedDescription } } }
        .interactiveDismissDisabled(text != initial || saving)
        .confirmationDialog("Discard unsaved note changes?",isPresented:$discard) { Button("Discard Changes",role:.destructive) { dismiss() }; Button("Keep Editing",role:.cancel) {} }
    }
}
struct NoteDocumentWorkspace: View {
    let record: DocumentMetadata
    @ObservedObject var model: LibraryViewModel
    @State private var content: SafeNoteContent?
    @State private var rich: RichNotePreview?
    @State private var mode = "plain"
    @State private var message = ""
    @State private var editing = false
    @State private var preview: AttachmentChoice?
    @State private var external: Int?
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text(record.displayTitle).font(.title2.bold()).textSelection(.enabled); Spacer(); Button("Edit Note…") { editing = true }.disabled(content == nil || (record.status == .cancelled || record.status == .trashed)) }
            if record.migration != nil {
                Picker("Note view",selection:$mode) {
                    Text("Original Formatting").tag("rich")
                    Text(record.note == nil ? "Plain Text" : "Current Revision · Plain Text").tag("plain")
                }.pickerStyle(.segmented)
                if record.note != nil, mode == "rich" { Text("Viewing original imported ENML. Your edited note revision remains preserved; select Current Revision to view it.").font(.caption) }
            }
            if let content {
                if mode == "rich", let rich {
                    RichENMLWebView(preview:rich) { error in message = error; mode = "plain" }.id(rich.id).frame(maxWidth:.infinity,maxHeight:.infinity)
                    ForEach(Array(rich.warnings.enumerated()),id:\.offset) { _,warning in Text(warning).font(.caption).lineLimit(3) }
                } else { SafeNoteTextView(content:content); ForEach(Array(content.warnings.enumerated()),id:\.offset) { _,warning in Text(warning).font(.caption) } }
            }
            else { Text(message.isEmpty ? "Loading note…" : message).textSelection(.enabled); Spacer() }
            if !record.reviewWarnings.isEmpty { DisclosureGroup("Source Warnings (\(record.reviewWarnings.count))") { ForEach(Array(record.reviewWarnings.enumerated()),id:\.offset) { _,warning in Text(warning).font(.caption).textSelection(.enabled) } } }
            if let resources = record.migration?.resources, !resources.isEmpty {
                DisclosureGroup("Original Attachments (\(resources.count))") {
                    ScrollView {
                        ForEach(Array(resources.enumerated()),id:\.offset) { index, resource in
                            HStack {
                                Text(resource.originalFilename.isEmpty ? "Attachment \(index+1)" : resource.originalFilename).lineLimit(2)
                                Text("\(resource.mime) · \(resource.file?.bytes ?? 0) bytes").font(.caption)
                                Spacer()
                                Button("View") { Task { do { preview = .init(url:try await model.noteAttachment(record.id,index:index,export:true),mime:resource.mime) } catch { message = error.localizedDescription } } }.disabled(resource.file == nil)
                                Button("Open Original…") { external = index }.disabled(resource.file == nil)
                            }
                        }
                    }.frame(maxHeight:140)
                }
            }
            if !message.isEmpty, content != nil { Text(message).font(.caption).textSelection(.enabled) }
        }.padding(18)
        .task(id:record.revision.id) {
            content = nil; rich = nil; message = ""; mode = "plain"
            do {
                let plain = try await model.noteContent(record.id)
                guard !Task.isCancelled else { return }; content = plain
                if record.migration != nil {
                    do {
                        let preview = try await model.richNotePreview(record.id)
                        guard !Task.isCancelled else { return }; rich = preview
                        if record.note == nil { mode = "rich" }
                    } catch { message = "Original rich preview unavailable. Plain Text and attachments remain available. " + error.localizedDescription }
                }
            } catch { message = error.localizedDescription }
        }
        .sheet(isPresented:$editing) { NoteEditorWorkspace(model:model,record:record) }
        .sheet(item:$preview) { choice in AttachmentViewer(choice:choice) }
        .confirmationDialog("Open a verified copy in its default application?",isPresented:Binding(get:{ external != nil },set:{ if !$0 { external = nil } })) {
            if let index = external { Button("Open Attachment") { Task { do { let url = try await model.noteAttachment(record.id,index:index,export:true); if !NSWorkspace.shared.open(url) { message = "No application could open this attachment." } } catch { message = error.localizedDescription } }; external = nil } }
            Button("Cancel",role:.cancel) { external = nil }
        } message: { Text("External applications may run active content or access the network. DocVault preserves the archived original; changes to this temporary copy are not saved into the library.") }
    }
}
private struct SafeNoteTextView: NSViewRepresentable {
    let content: SafeNoteContent
    func makeNSView(context:Context) -> NSScrollView {
        let view = NSTextView.scrollableTextView(); if let text = view.documentView as? NSTextView { text.isEditable = false; text.isSelectable = true; text.isAutomaticLinkDetectionEnabled = false; text.textContainerInset = NSSize(width:12,height:12) }; return view
    }
    func updateNSView(_ view:NSScrollView,context:Context) {
        guard let text = view.documentView as? NSTextView else { return }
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
private struct AttachmentChoice: Identifiable { let id = UUID(); let url:URL; let mime:String }
private struct AttachmentViewer: View {
    let choice: AttachmentChoice
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack {
            HStack { Text("Original Attachment").font(.headline); Spacer(); Button("Done") { dismiss() } }.padding()
            if choice.mime.lowercased() == "application/pdf" { PDFWorkspace(url:choice.url) }
            else if ["image/png","image/jpeg","image/tiff","image/gif","image/bmp","image/heic"].contains(choice.mime.lowercased()), let image = NSImage(contentsOf:choice.url) { Image(nsImage:image).resizable().scaledToFit().padding() }
            else { ContentUnavailableView("No Safe Inline Preview",systemImage:"doc",description:Text("Use Open Original to view this format in its default application.")) }
        }.frame(minWidth:640,minHeight:500)
    }
}

/// A new preview identity gets a new isolated web view/resource map.
private struct RichENMLWebView:NSViewRepresentable {
    let preview:RichNotePreview
    let failed:@MainActor (String)->Void
    func makeNSView(context:Context) -> OfflineRichNoteWebView { OfflineRichNoteWebView(preview:preview,failed:failed) }
    func updateNSView(_ view:OfflineRichNoteWebView,context:Context) { }
    static func dismantleNSView(_ view:OfflineRichNoteWebView,coordinator:()) { view.stopLoading(); view.navigationDelegate = nil }
}
