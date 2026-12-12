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
struct NoteDocumentWorkspace: View, Equatable {
    nonisolated static func == (lhs:Self,rhs:Self) -> Bool { lhs.record == rhs.record && lhs.model === rhs.model }
    let record: DocumentMetadata
    let model: LibraryViewModel
    @State private var content: SafeNoteContent?
    @State private var rich: RichNotePreview?
    @State private var mode = "plain"
    @State private var message = ""
    @State private var editing = false
    @State private var preview: AttachmentChoice?
    @State private var external: Int?
    @State private var attachmentIndex = 0
    @State private var attachmentLoading = false
    @State private var attachmentError = ""
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Spacer(); Button("Edit Note…") { editing = true }.disabled(content == nil || (record.status == .cancelled || record.status == .trashed)) }
            if record.migration != nil {
                Picker("Note view",selection:$mode) {
                    Text("Original Formatting").tag("rich")
                    Text(record.note == nil ? "Plain Text" : "Current Revision · Plain Text").tag("plain")
                    if !(record.migration?.resources.isEmpty ?? true) { Text("Attachment Preview").tag("attachment") }
                }.pickerStyle(.segmented)
                if record.note != nil, mode == "rich" { Text("Viewing original imported ENML. Your edited note revision remains preserved; select Current Revision to view it.").font(.caption) }
            }
            if mode == "attachment" {
                if let resources = record.migration?.resources, resources.count > 1 {
                    Picker("Attachment",selection:$attachmentIndex) {
                        ForEach(Array(resources.enumerated()),id:\.offset) { index,resource in Text(NoteAttachmentPresentation.label(resource,index:index)).tag(index) }
                    }
                }
                if attachmentLoading { ProgressView("Loading verified attachment…").frame(maxWidth:.infinity,maxHeight:.infinity) }
                else if let preview { AttachmentPreview(choice:preview).id(preview.id).frame(maxWidth:.infinity,maxHeight:.infinity) }
                else { ContentUnavailableView("Attachment unavailable",systemImage:"icloud.slash",description:Text(attachmentError.isEmpty ? "Select an attachment to retry." : attachmentError)).frame(maxWidth:.infinity,maxHeight:.infinity)
                    Button("Retry Attachment") { Task { await loadAttachment() } }
                }
            } else if let content {
                if mode == "rich", let rich {
                    RichENMLWebView(preview:rich,failed:{ error in message = error; mode = "plain" },attachmentSelected:{ index in attachmentIndex = index; mode = "attachment" }).id(rich.id).frame(maxWidth:.infinity,maxHeight:.infinity)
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
                                Text(NoteAttachmentPresentation.label(resource,index:index)).lineLimit(2)
                                Text(resource.file == nil ? "Missing archived attachment · \(resource.mime)" : "\(resource.mime) · \(resource.file!.bytes) bytes").font(.caption)
                                Spacer()
                                Button(NoteAttachmentPresentation.supportsInline(resource.mime) ? "Preview" : "Details") { attachmentIndex = index; mode = "attachment" }
                                Button("Open Original…") { external = index }.disabled(resource.file == nil)
                            }
                        }
                    }.frame(maxHeight:140)
                }
            }
            if !message.isEmpty, content != nil { Text(message).font(.caption).textSelection(.enabled) }
        }.padding(18)
        .task(id:record.revision.id) {
            content = nil; rich = nil; message = ""; mode = "plain"; clearAttachment()
            if let migration = record.migration, let index = NoteAttachmentPresentation.defaultAttachment(kind:migration.kind,resources:migration.resources,hasEditedNote:record.note != nil) { attachmentIndex = index; mode = "attachment" }
            do {
                let plain = try await model.noteContent(record.id)
                guard !Task.isCancelled else { return }; content = plain
                if record.migration != nil {
                    do {
                        let preview = try await model.richNotePreview(record.id)
                        guard !Task.isCancelled else { return }; rich = preview
                        if record.note == nil, mode != "attachment" { mode = "rich" }
                    } catch { message = "Original rich preview unavailable. Plain Text and attachments remain available. " + error.localizedDescription }
                }
            } catch { message = error.localizedDescription }
        }
        .sheet(isPresented:$editing) { NoteEditorWorkspace(model:model,record:record) }
        .task(id:"\(record.id)-\(record.revision.id)-\(mode)-\(attachmentIndex)") { if mode == "attachment" { await loadAttachment() } }
        .onDisappear { clearAttachment() }
        .confirmationDialog("Open a verified copy in its default application?",isPresented:Binding(get:{ external != nil },set:{ if !$0 { external = nil } })) {
            if let index = external { Button("Open Attachment") { Task { do { let url = try await model.noteAttachment(record.id,index:index,export:true); if !NSWorkspace.shared.open(url) { message = "No application could open this attachment." } } catch { message = error.localizedDescription } }; external = nil } }
            Button("Cancel",role:.cancel) { external = nil }
        } message: { Text("External applications may run active content or access the network. DocVault preserves the archived original; changes to this temporary copy are not saved into the library.") }
    }
    private func clearAttachment() {
        if let preview { try? FileManager.default.removeItem(at:preview.url.deletingLastPathComponent()) }
        preview = nil
    }
    @MainActor private func loadAttachment() async {
        let id = record.id, index = attachmentIndex
        clearAttachment(); attachmentError = ""; attachmentLoading = true
        defer { attachmentLoading = false }
        guard let resources = record.migration?.resources, resources.indices.contains(index), resources[index].file != nil else { attachmentError = "The export did not contain a preserved file for this attachment. Original note content remains available."; return }
        do {
            let url = try await model.noteAttachment(id,index:index,export:true)
            guard !Task.isCancelled else { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()); return }
            preview = .init(url:url,mime:resources[index].mime)
        } catch let error as LibraryStorageError {
            attachmentError = error.localizedDescription
        } catch {
            attachmentError = "The archived attachment is missing or could not be verified. No substitute file was opened. " + error.localizedDescription
        }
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
private struct AttachmentChoice: Identifiable { let id = UUID(); let url:URL; let mime:String }
private struct AttachmentPreview: View {
    let choice: AttachmentChoice
    var body: some View {
        if choice.mime.lowercased() == "application/pdf" { PDFWorkspace(url:choice.url) }
        else if NoteAttachmentPresentation.supportsInline(choice.mime), let image = NSImage(contentsOf:choice.url) {
            Image(nsImage:image).resizable().scaledToFit().padding().accessibilityLabel(choice.url.lastPathComponent)
        } else {
            ContentUnavailableView("No Safe Inline Preview",systemImage:"doc",description:Text("\(choice.url.lastPathComponent) · \(choice.mime). The verified attachment is available; use Open Original in Original Attachments."))
        }
    }
}

/// A new preview identity gets a new isolated web view/resource map.
private struct RichENMLWebView:NSViewRepresentable {
    let preview:RichNotePreview
    let failed:@MainActor (String)->Void
    let attachmentSelected:@MainActor (Int)->Void
    func makeNSView(context:Context) -> OfflineRichNoteWebView { OfflineRichNoteWebView(preview:preview,failed:failed,attachmentSelected:attachmentSelected) }
    func updateNSView(_ view:OfflineRichNoteWebView,context:Context) { }
    static func dismantleNSView(_ view:OfflineRichNoteWebView,coordinator:()) { view.stopLoading(); view.navigationDelegate = nil }
}
