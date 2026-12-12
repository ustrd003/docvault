import SwiftUI
import PDFKit
import DocVaultCore

struct DocumentRow: View {
    let record: DocumentMetadata
    let notebook: String?
    let processing: Bool
    @ObservedObject var model: LibraryViewModel
    @State private var thumbnail: NSImage?
    @Environment(\.locale) private var locale
    @AppStorage("workspace.listDisplay", store: WorkspacePreferences.store) private var display = "detailed"
    @AppStorage("workspace.hidePDFExtension", store: WorkspacePreferences.store) private var hideExtension = false
    private var fields: FilingMetadata { record.approved ?? record.editableFields }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFit() }
                else { Image(systemName: "doc.richtext").font(.title).foregroundStyle(.tertiary) }
            }.frame(width: display == "compact" ? 24 : 42, height: display == "compact" ? 32 : 56).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: display == "compact" ? 3 : 5) {
                Text(record.migration != nil ? record.displayTitle : WorkspacePresentation.filename(fields.filename, hidePDFExtension: hideExtension)).font(.system(.body, weight: .medium))
                    .lineLimit(display == "compact" ? 2 : 3).help(fields.filename)
                if record.migration == nil, display != "compact", let title = WorkspacePresentation.secondaryTitle(fields.title, filename: fields.filename) {
                    Text(title).font(.caption).lineLimit(1)
                }
                if let date = WorkspacePresentation.date(for: fields, locale: locale) { Text(date).font(.caption) }
                if display != "compact", let notebook { Label(notebook, systemImage: "book.closed").font(.caption).lineLimit(1) }
                if processing || (display != "compact" && record.status != .approved) {
                    Label(processing ? "Processing…" : record.status.label, systemImage: processing ? "hourglass" : "circle.dotted")
                        .font(.caption)
                }
            }
        }.padding(.vertical, display == "compact" ? 3 : 8)

        .task(id: "\(record.id)-\(record.storedFilePath)") {
            guard record.sourceFormat == "pdf", record.migration == nil, thumbnail == nil, !Task.isCancelled else { return }
            if let cached = await PDFThumbnailCache.shared.cached(key: record.sha256) { thumbnail = NSImage(data: cached); return }
            guard let url = await model.thumbnailURL(record.id) else { return }
            let data = await PDFThumbnailCache.shared.image(url: url, key: record.sha256)
            guard !Task.isCancelled else { return }
            thumbnail = data.flatMap(NSImage.init(data:))
        }
    }
}

/// Serial rendering keeps concurrent PDF work bounded. Only visible List rows request a first page.
/// Cache is disposable and bounded; URLs are obtained through the store's integrity checks.
actor PDFThumbnailCache {
    static let shared = PDFThumbnailCache()
    private let cache = NSCache<NSString, NSData>()
    init() { cache.totalCostLimit = 12 * 1024 * 1024; cache.countLimit = 200 }
    func cached(key: String) -> Data? { cache.object(forKey: key as NSString).map { $0 as Data } }
    func image(url: URL, key: String) -> Data? {
        if let data = cache.object(forKey: key as NSString) { return data as Data }
        guard !Task.isCancelled else { return nil }
        return autoreleasepool {
            guard let page = PDFDocument(url: url)?.page(at: 0),
                  let data = page.thumbnail(of: NSSize(width: 96, height: 128), for: .cropBox).tiffRepresentation else { return nil }
            cache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
            return data
        }
    }
}

/// SwiftUI split views use NSSplitView on macOS. Let AppKit restore user divider positions.
struct SplitPersistence: NSViewRepresentable {
    let name: String
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        let name = name + WorkspacePreferences.layoutSuffix
        DispatchQueue.main.async {
            var ancestor: NSView? = view.superview
            while let node = ancestor {
                if let split = node as? NSSplitView { if split.autosaveName != name { split.autosaveName = name }; return }
                if let split = node.subviews.first(where: { $0 is NSSplitView }) as? NSSplitView { if split.autosaveName != name { split.autosaveName = name }; return }
                ancestor = node.superview
            }
        }
    }
}

/// Native buttons provide one full-width, keyboard-operable disclosure target.
struct InspectorSection<Content: View>: View {
    let title: String
    let content: Content
    private let external: Binding<Bool>?
    @State private var expanded = false
    init(_ title: String, isExpanded: Binding<Bool>? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; external = isExpanded; self.content = content()
    }
    private var isExpanded: Bool { external?.wrappedValue ?? expanded }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                if let external { external.wrappedValue.toggle() } else { expanded.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right").font(.caption.weight(.semibold)).frame(width: 12).accessibilityHidden(true)
                    Text(title)
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, minHeight: 24, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier(title == "Extraction & Analysis" ? "extractionControls" : "section-" + title)
            if isExpanded { content.padding(.leading, 19) }
        }
    }
}

/// UI tests get their own preferences as well as their own library; normal settings stay untouched.
@MainActor enum WorkspacePreferences {
    static var layoutSuffix: String {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: id) != nil { return ".UITest." + id }
        #endif
        return ""
    }
    static let store: UserDefaults = {
        if let id = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: id) != nil {
            let domain = "local.docvault.workspace.tests.\(id)"
            let preferences = UserDefaults(suiteName: domain)!
            if ProcessInfo.processInfo.arguments.contains("--ui-reset-preferences") {
                preferences.removePersistentDomain(forName: domain)
                preferences.set("light", forKey: "workspace.appearance")
            }
            return preferences
        }
        #if DEBUG
        return UserDefaults(suiteName:"local.docvault.workspace.development.v2")!
        #else
        return .standard
        #endif
    }()
}

/// Measure the window, not the content region whose width changes when a native inspector opens.
struct WindowSizeObserver: NSViewRepresentable {
    @Binding var width: CGFloat
    let preferenceKey: String
    func makeCoordinator() -> Coordinator { Coordinator(width: $width, preferenceKey: preferenceKey) }
    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.attached = { [weak coordinator = context.coordinator] window in coordinator?.attach(window) }
        return view
    }
    func updateNSView(_ view: Probe, context: Context) { context.coordinator.attach(view.window) }
    static func dismantleNSView(_ view: Probe, coordinator: Coordinator) { coordinator.stop() }
    @MainActor final class Probe: NSView {
        var attached: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); attached?(window) }
    }
    @MainActor final class Coordinator {
        let width: Binding<CGFloat>
        let preferenceKey: String
        var restoring = true
        weak var window: NSWindow?
        var observer: NSObjectProtocol?
        init(width: Binding<CGFloat>, preferenceKey: String) { self.width = width; self.preferenceKey = preferenceKey }
        func attach(_ window: NSWindow?) {
            guard self.window !== window else { return }
            stop(); self.window = window
            guard let window else { return }
            restoring = true
            let saved = (WorkspacePreferences.store.array(forKey: preferenceKey) as? [Double]) ?? (WorkspacePreferences.layoutSuffix.isEmpty ? nil : [1320, 860])
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                if let saved, saved.count == 2, saved.allSatisfy({ $0.isFinite }), saved[0] >= 720, saved[1] >= 480 {
                    let available = window.screen?.visibleFrame.size ?? NSSize(width: 1320, height: 860)
                    var frame = window.frame
                    let size = NSSize(width: min(saved[0], available.width), height: min(saved[1], available.height))
                    frame.origin.y = frame.maxY - size.height; frame.size = size
                    window.setFrame(frame, display: true)
                }
                self.restoring = false; self.publish()
            }
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.publish() }
            }
        }
        func publish() {
            guard let window else { return }
            if width.wrappedValue != window.frame.width { width.wrappedValue = window.frame.width }
            if !restoring, !window.styleMask.contains(.fullScreen) {
                WorkspacePreferences.store.set([window.frame.width, window.frame.height], forKey: preferenceKey)
            }
        }
        func stop() { if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil; window = nil }
    }
}

struct InspectorActionKey: FocusedValueKey { typealias Value = @MainActor () -> Void }
extension FocusedValues {
    var toggleMetadataInspector: InspectorActionKey.Value? {
        get { self[InspectorActionKey.self] }
        set { self[InspectorActionKey.self] = newValue }
    }
}

struct DocumentListQuery: Hashable {
    let version: Int
    let destination: String
    let filter: String
    let sort: String
    var tagIDs: Set<UUID> = []
    var tagMatch: TagMatchMode = .any
}

/// Metadata projection runs off the main actor; progress updates do not repeatedly sort a large list.
enum DocumentListProjection {
    static func records(_ records: [DocumentMetadata], destination: String, query: String, sort: String, groupNotebookIDs: Set<UUID>? = nil, tags: TagCatalog? = nil, selectedTags: Set<UUID> = [], tagMatch: TagMatchMode = .any) -> [DocumentMetadata] {
        func fields(_ record: DocumentMetadata) -> FilingMetadata { record.approved ?? record.editableFields }
        func date(_ record: DocumentMetadata) -> String { fields(record).billingPeriod ?? fields(record).documentDate?.value ?? "" }
        let filtered = records.filter { record in
            guard !Task.isCancelled, record.status != .trashed || destination == "trash" else { return false }
            let matches: Bool
            switch destination {
            case "inbox": matches = record.status != .approved && record.status != .cancelled
            case "all": matches = record.status != .cancelled
            case "review": matches = [.awaitingReview, .failed].contains(record.status)
            case "saved": matches = record.status == .approved
            case "cancelled": matches = record.status == .cancelled
            case "trash": matches = record.status == .trashed
            default: matches = record.status != .cancelled && (groupNotebookIDs.map { ids in fields(record).notebookID.map { ids.contains($0) } ?? false } ?? (fields(record).notebookID?.uuidString == destination))
            }
            return matches && (tags?.matches(record, selected: selectedTags, mode: tagMatch) ?? true) && (query.isEmpty || fields(record).filename.localizedStandardContains(query) || (fields(record).title ?? "").localizedStandardContains(query))
        }
        guard !Task.isCancelled else { return [] }
        return filtered.sorted { a, b in
            switch sort {
            case "name": return fields(a).filename.localizedStandardCompare(fields(b).filename) == .orderedAscending
            case "date": if date(a) != date(b) { return date(a) > date(b) }; return a.importedAt > b.importedAt
            default: return a.importedAt > b.importedAt
            }
        }
    }
}

private struct NewNotebookKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var newNotebook: (() -> Void)? {
        get { self[NewNotebookKey.self] }
        set { self[NewNotebookKey.self] = newValue }
    }
}

private struct NativeScanActionKey: FocusedValueKey { typealias Value = () -> Void }
private struct PreparePDFActionKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var nativeScan: (() -> Void)? { get { self[NativeScanActionKey.self] } set { self[NativeScanActionKey.self] = newValue } }
    var preparePDF: (() -> Void)? { get { self[PreparePDFActionKey.self] } set { self[PreparePDFActionKey.self] = newValue } }
}

private struct PhoneCaptureActionKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var phoneCapture: (() -> Void)? { get { self[PhoneCaptureActionKey.self] } set { self[PhoneCaptureActionKey.self] = newValue } }
}

private struct NewNoteActionKey: FocusedValueKey { typealias Value = () -> Void }
extension FocusedValues {
    var newNote: (() -> Void)? { get { self[NewNoteActionKey.self] } set { self[NewNoteActionKey.self] = newValue } }
}

private struct TrashDocumentActionKey:FocusedValueKey { typealias Value = @MainActor ()->Void }
extension FocusedValues {
    var trashDocumentAction: (@MainActor ()->Void)? {
        get { self[TrashDocumentActionKey.self] }
        set { self[TrashDocumentActionKey.self]=newValue }
    }
}
