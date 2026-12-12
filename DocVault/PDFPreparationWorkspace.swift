import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

struct PDFPreparationWorkspace: View {
    @ObservedObject var library: LibraryViewModel
    var initialURLs: [URL] = []
    var initialDocumentID: UUID?
    var knownBlankPages: Set<Int> = []
    var kind = "pdf-preparation"
    @Environment(\.dismiss) private var dismiss
    @State private var session: PDFPreparationSession?
    @State private var selection: Set<UUID> = []
    @State private var preview: PDFDocument?
    @State private var version = 0
    @State private var splitIndex: Int?
    @State private var previewPart = 0
    @State private var message = "Changes are previews. Originals and existing metadata remain unchanged."
    @State private var removing = false
    @State private var committing = false
    @State private var confirmCommit = false
    @State private var discard = false
    @State private var duplicate = false
    @State private var retainDuplicate = false
    @State private var retainAllDuplicates=false
    @State private var skippedOutputs=0
    @State private var outputs: [PreparedPDF] = []
    @State private var published = 0
    private var locked: Bool { committing || !outputs.isEmpty }
    private var pages: [PDFPreparationPage] { session?.pages ?? [] }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text("Prepare PDF").font(.title2.bold()); Spacer(); Button("Done") { if !pages.isEmpty && published == 0 { discard = true } else { dismiss() } }.disabled(committing) }
            Text("Inbox destination: \(library.rootPath)").font(.caption).textSelection(.enabled)
            HStack {
                Button("Add / Merge PDFs…") { addPDFs() }.disabled(locked)
                Button("Rotate Left") { edit { try session?.rotate(selection,degrees:270) } }.disabled(selection.isEmpty || locked)
                Button("Rotate Right") { edit { try session?.rotate(selection,degrees:90) } }.disabled(selection.isEmpty || locked)
                Button("Earlier") { edit { session?.move(selection,offset:-1) } }.disabled(selection.isEmpty || locked)
                Button("Later") { edit { session?.move(selection,offset:1) } }.disabled(selection.isEmpty || locked)
                Button("Remove…",role:.destructive) { removing = true }.disabled(selection.isEmpty || selection.count == pages.count || locked)
            }
            HSplitView {
                List(selection:$selection) {
                    ForEach(Array(pages.enumerated()),id:\.element.id) { index, reference in
                        PreparationPageRow(session:session,reference:reference,index:index,knownBlank:reference.sourceID == session?.sources.first?.id && knownBlankPages.contains(reference.page),version:version).tag(reference.id)
                    }
                }.frame(minWidth:210,idealWidth:260,maxWidth:340).disabled(committing)
                PreparedPDFPreview(document:preview,selected:selection.first.flatMap { selected in pages.firstIndex { $0.id == selected } },splitOffset:previewPart == 1 ? (splitIndex ?? 0) : 0).frame(minWidth:360)
            }
            HStack {
                Button("Split Before Selected Page") {
                    if let index = pages.firstIndex(where:{ selection.contains($0.id) }), index > 0 { splitIndex = index; previewPart = 0; updatePreview() }
                }.disabled(selection.count != 1 || selection.contains(pages.first?.id ?? UUID()) || locked)
                if let splitIndex {
                    Text("Two PDFs: \(splitIndex) + \(pages.count-splitIndex) pages")
                    Picker("Preview",selection:$previewPart) { Text("Part 1").tag(0); Text("Part 2").tag(1) }.frame(width:180).onChange(of:previewPart) { _,_ in updatePreview() }
                    Button("Cancel Split") { self.splitIndex = nil; previewPart = 0; updatePreview() }.disabled(locked)
                }
                Spacer()
                Text("\(pages.count) pages")
            }
            Text("Blank indicators are advisory; faint marks may be uncertain. Removing any page requires confirmation. No OCR or AI runs here.").font(.caption)
            Text(message).font(.callout).textSelection(.enabled)
            HStack {
                if committing { ProgressView().controlSize(.small) }
                Spacer()
                Button(published > 0 && published < outputs.count ? "Retry Remaining Outputs…" : "Send Prepared PDF\(splitIndex == nil ? "" : "s") to Inbox…") { confirmCommit = true }.disabled(pages.isEmpty || committing || !library.isOpen || (!outputs.isEmpty && published == outputs.count))
            }
        }.padding(18).frame(minWidth:960,minHeight:660)
        .task {
            guard session == nil else { return }
            do { let value = try PDFPreparationSession(); session = value
                for (i,url) in initialURLs.enumerated() { try value.add(url,documentID:i == 0 ? initialDocumentID : nil) }
                updatePreview()
            } catch { message = error.localizedDescription }
        }
        .onDisappear { session?.close() }
        .interactiveDismissDisabled(!pages.isEmpty || committing)
        .confirmationDialog("Remove \(selection.count) selected page(s) from the prepared PDF?",isPresented:$removing) {
            Button("Remove Selected Pages",role:.destructive) { edit { try session?.remove(selection); selection = [] } }
            Button("Keep Pages",role:.cancel) {}
        } message: { Text("This includes any selected blank pages. Source files and existing library documents remain unchanged.") }
        .confirmationDialog("Create \(splitIndex == nil ? "one new Inbox document" : "two new Inbox documents")?",isPresented:$confirmCommit) {
            Button("Create in Inbox") { Task { await publish() } }; Button("Keep Previewing",role:.cancel) {}
        } message: { Text("Destination: \(library.rootPath). Source bytes and page provenance are retained. Each new document needs its own metadata review and approval; previous OCR/AI checkpoints are not reused.") }
        .confirmationDialog("Discard this preparation preview?",isPresented:$discard) { Button("Discard Preview",role:.destructive) { dismiss() }; Button("Keep Previewing",role:.cancel) {} }
        .alert("Identical PDF already exists",isPresented:$duplicate) { Button("Import Anyway") { retainDuplicate = true; Task { await publish() } }; Button("Import All Remaining Duplicates") { retainAllDuplicates=true; Task { await publish() } }; Button("Skip This Output") { published += 1; skippedOutputs += 1; Task { await publish() } }; Button("Keep Previewing",role:.cancel) {} } message: { Text("Nothing was overwritten. Explicitly retain a separate new Inbox document or keep the current preparation for review.") }
    }
    private func edit(_ action: () throws -> Void) {
        do { try action(); splitIndex = nil; previewPart = 0; version += 1; updatePreview() } catch { message = error.localizedDescription }
    }
    private func addPDFs() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.pdf]; panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { do { try session?.add(url) } catch { message = "Some sources were not added: \(error.localizedDescription)"; break } }
        splitIndex = nil; version += 1; updatePreview()
    }
    private func selectedPart() -> Set<UUID>? {
        guard let splitIndex else { return nil }
        return Set((previewPart == 0 ? Array(pages.prefix(splitIndex)) : Array(pages.dropFirst(splitIndex))).map(\.id))
    }
    private func updatePreview() { guard !pages.isEmpty else { preview = nil; return }; do { preview = try session?.document(selection:selectedPart()) } catch { message = error.localizedDescription } }
    private func publish() async {
        guard let session else { return }; committing = true; defer { committing = false }
        do {
            if outputs.isEmpty {
                if let splitIndex {
                    outputs = try [session.prepare(selection:Set(pages.prefix(splitIndex).map(\.id)),kind:kind),session.prepare(selection:Set(pages.dropFirst(splitIndex).map(\.id)),kind:kind)]
                } else { outputs = [try session.prepare(kind:kind)] }
            }
            while published < outputs.count {
                try await library.importPrepared(outputs[published],retainDuplicate:retainDuplicate || retainAllDuplicates)
                retainDuplicate = false; published += 1
            }
            message = "\(published-skippedOutputs) prepared document(s) copied; \(skippedOutputs) skipped. Originals preserved. Documents safely copied to Inbox. Originals and existing metadata are unchanged. Review and approve each new document."
        } catch LibraryError.duplicate { duplicate = true; message = "\(published)/\(outputs.count) outputs created. Duplicate decision required for the next output." }
        catch { message = "\(published)/\(outputs.count) outputs created. Remaining outputs were not acknowledged: \(error.localizedDescription). Retry retains completed outputs." }
    }
}
private struct PreparationPageRow: View {
    let session: PDFPreparationSession?
    let reference: PDFPreparationPage
    let index: Int
    let knownBlank: Bool
    let version: Int
    @State private var thumbnail: NSImage?
    @State private var possibleBlank = false
    var body: some View {
        HStack {
            if let thumbnail { Image(nsImage:thumbnail).resizable().scaledToFit().frame(width:58,height:76) }
            VStack(alignment:.leading) {
                Text("Page \(index+1)").font(.headline)
                Text("Source page \(reference.page)").font(.caption)
                if knownBlank || possibleBlank { Label(knownBlank ? "Blank (extraction)" : "Possibly blank",systemImage:"rectangle.dashed").font(.caption) }
                if reference.rotation != 0 { Text("Rotated \(reference.rotation)°").font(.caption) }
            }
        }.padding(.vertical,4).task(id:version) {
            thumbnail = try? session?.page(reference).thumbnail(of:NSSize(width:116,height:152),for:.cropBox)
            possibleBlank = (try? session?.blankIndicator(reference)) == true
        }
    }
}
private struct PreparedPDFPreview: NSViewRepresentable {
    let document: PDFDocument?
    let selected: Int?
    let splitOffset: Int
    func makeNSView(context:Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.displayMode = .singlePageContinuous; return v }
    func updateNSView(_ view:PDFView,context:Context) {
        if view.document !== document { view.document = document; view.autoScales = true }
        if let selected, selected >= splitOffset, let page = document?.page(at:selected-splitOffset) { view.go(to:page) }
    }
}
