import SwiftUI
import DocVaultCore
import PDFKit

@MainActor
final class PDFViewerState: ObservableObject {
    weak var view: PDFView?
    @Published var page = 0
    @Published var count = 0
    @Published var ready = false
    func update() {
        count = view?.document?.pageCount ?? 0
        page = view.flatMap { view in view.currentPage.flatMap { view.document?.index(for: $0) } }.map { $0 + 1 } ?? 0
        ready = count > 0
    }
    func rotate(_ degrees: Int) {
        guard let view, let current = view.currentPage else { return }
        current.rotation = (current.rotation + degrees + 360) % 360
        view.layoutDocumentView(); fitPage(); objectWillChange.send()
    }
    func exportCopy() {
        guard let document = view?.document, let data = document.dataRepresentation() else { return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.pdf]; panel.nameFieldStringValue = "Corrected copy.pdf"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do { try data.write(to: destination, options: .withoutOverwriting) }
        catch { let alert = NSAlert(error: error); alert.runModal() }
    }
    func go(_ number: Int) { if let view, let page = view.document?.page(at: number - 1) { view.go(to: page) }; update() }
    private func displayedSize(_ page: PDFPage) -> NSSize {
        let size = page.bounds(for: .cropBox).size
        return abs(page.rotation % 180) == 90 ? NSSize(width: size.height, height: size.width) : size
    }
    func fitPage() {
        guard let view, let page = view.currentPage else { return }
        let size = displayedSize(page)
        guard size.width > 0, size.height > 0 else { return }
        view.autoScales = false
        view.scaleFactor = min(max(0.01, (view.bounds.width - 24) / size.width), max(0.01, (view.bounds.height - 24) / size.height))
        view.go(to: page)
    }
    func fitWidth() {
        guard let view, let page = view.currentPage else { return }
        let size = displayedSize(page)
        guard size.width > 0 else { return }
        view.autoScales = false
        view.scaleFactor = max(0.01, (view.bounds.width - 24) / size.width)
    }
}

struct PDFWorkspace: View {
    let url: URL?
    var suggestedRotations: [Int:Int] = [:]
    @StateObject private var viewer = PDFViewerState()
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { viewer.go(viewer.page - 1) } label: { Image(systemName: "chevron.up").frame(width: 24, height: 24).contentShape(Rectangle()) }.disabled(viewer.page <= 1).help("Previous page").accessibilityLabel("Previous page")
                Text("\(viewer.page) / \(viewer.count)").font(.caption).monospacedDigit().accessibilityIdentifier("pdfPageCount").accessibilityLabel("Page \(viewer.page) of \(viewer.count)")
                Button { viewer.go(viewer.page + 1) } label: { Image(systemName: "chevron.down").frame(width: 24, height: 24).contentShape(Rectangle()) }.disabled(viewer.page >= viewer.count).help("Next page").accessibilityLabel("Next page")
                Menu {
                    Button("Rotate Preview Left") { viewer.rotate(270) }
                    Button("Rotate Preview Right") { viewer.rotate(90) }
                    if let rotation = suggestedRotations[viewer.page] {
                        Button("Apply Suggested \(rotation)° Rotation") { viewer.rotate(rotation) }
                    }
                    Divider()
                    Text("Preview changes leave the original unchanged")
                    Button("Export Corrected Copy…") { viewer.exportCopy() }
                } label: { Image(systemName: "rotate.right") }.menuStyle(.borderlessButton).fixedSize().help("Page orientation — preview only; export a separate corrected copy")
                Spacer(minLength: 2)
                Menu {
                    Button("Zoom In") { viewer.view?.zoomIn(nil) }
                    Button("Zoom Out") { viewer.view?.zoomOut(nil) }
                    Divider()
                    Button("Fit to Width") { viewer.fitWidth() }
                    Button("Fit to Page") { viewer.fitPage() }
                } label: { Image(systemName: "plus.magnifyingglass") }.menuStyle(.borderlessButton).fixedSize().help("PDF zoom").accessibilityLabel("PDF zoom").accessibilityIdentifier("pdfZoomMenu")
                Button { if let url { NSWorkspace.shared.open(url) } } label: { Image(systemName: "arrow.up.forward.square").frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .help("Open original PDF in the default application").accessibilityLabel("Open original PDF externally")
            }.buttonStyle(.borderless).padding(.horizontal, 14).padding(.vertical, 10).disabled(!viewer.ready)
            Divider()
            if let url { ReadOnlyPDFPreview(url: url, state: viewer).accessibilityElement(children: .contain).accessibilityLabel("PDF document preview").accessibilityIdentifier("documentPDFPreview") }
            else { ContentUnavailableView("Loading Preview", systemImage: "doc").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.background(Color(nsColor: .underPageBackgroundColor))
    }
}

struct ReadOnlyPDFPreview: NSViewRepresentable {
    let url: URL
    @ObservedObject var state: PDFViewerState
    func makeCoordinator() -> Coordinator { Coordinator(state: state) }
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView(); view.autoScales = true; view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical; view.displaysPageBreaks = true
        state.view = view
        context.coordinator.observe(view)
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document?.documentURL != url else { return }
        view.document = PDFDocument(url: url); view.autoScales = true
        DispatchQueue.main.async { state.update() }
    }
    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) { coordinator.stop() }
    @MainActor final class Coordinator {
        let state: PDFViewerState
        var observer: NSObjectProtocol?
        init(state: PDFViewerState) { self.state = state }
        func observe(_ view: PDFView) {
            observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.state.update() }
            }
        }
        func stop() { if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil }
    }
}

struct MigratedRecordPlaceholder: View {
    let record: DocumentMetadata
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(record.displayTitle, systemImage: "doc.richtext").font(.title2)
            Text("Migrated Evernote record · \(record.migration?.kind.rawValue ?? "note")").font(.headline)
            Text("Read-only placeholder. Complete ENML, source metadata and attachment relationships are retained. Native rich-note and non-PDF interfaces are not implemented yet.")
            Text("Attachments: \(record.migration?.resources.count ?? 0)\nSource note: \(record.migration?.noteOrdinal ?? 0)\nCreated (source): \(record.migration?.sourceCreated ?? "")\nModified (source): \(record.migration?.sourceUpdated ?? "")").font(.callout)
            Text("AI, OCR, automatic classification and active content rendering are disabled for migrated records.").font(.caption)
            ForEach(Array(record.reviewWarnings.enumerated()), id: \.offset) { _,warning in Text(warning).font(.caption) }
            Spacer()
        }.textSelection(.enabled).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
