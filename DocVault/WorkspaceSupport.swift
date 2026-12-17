import SwiftUI
import PDFKit
import DocVaultCore
import DocVaultServices

struct DocumentRow: View {
    let record:DocumentMetadata
    let processing:Bool
    let model:LibraryViewModel
    let previewVersion:Int
    @State private var thumbnail:NSImage?
    @State private var excerpt=""
    @Environment(\.locale) private var locale
    let display:String
    @AppStorage("workspace.hidePDFExtension",store:WorkspacePreferences.store) private var hideExtension=false
    private var compact:Bool { display == "compact" }
    var body:some View {
        HStack(alignment:.top,spacing:12) {
            VStack(alignment:.leading,spacing:6) {
                Text(hideExtension && record.displayTitle.lowercased().hasSuffix(".pdf") ? String(record.displayTitle.dropLast(4)) : record.displayTitle).font(.system(compact ? .body : .headline,weight:.semibold)).lineLimit(compact ? 2 : 3)
                if !compact, !excerpt.isEmpty { Text(excerpt).font(.callout).foregroundStyle(.secondary).lineLimit(3) }
                Text(record.contentModifiedAt.formatted(.dateTime.month(.abbreviated).day().year().locale(locale))).font(.caption).foregroundStyle(.secondary)
                if processing || record.status != .approved {
                    Label(processing ? "Processing…" : record.status.label,systemImage:processing ? "hourglass" : "circle.dotted").font(.caption)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            if let thumbnail {
                Image(nsImage:thumbnail).resizable().scaledToFit().frame(width:compact ? 28 : 76,height:compact ? 32 : 90).accessibilityHidden(true)
            } else if !compact, record.sourceFormat == "pdf" || record.migration?.resources.isEmpty == false {
                Image(systemName:"doc.richtext").font(.title2).foregroundStyle(.secondary).frame(width:44,height:60).accessibilityHidden(true)
            }
        }.padding(.vertical,compact ? 4 : 10).frame(maxWidth:.infinity,alignment:.leading)
        .accessibilityElement(children:.combine)
        .task(id:"\(record.id)-\(record.revision.id)-\(previewVersion)") {
            guard !Task.isCancelled else { return }
            let value=await model.rowPreview(record)
            guard !Task.isCancelled else { return }
            excerpt=value?.excerpt ?? ""
            thumbnail=value?.image.flatMap(NSImage.init(data:))
        }
    }
}

/// SwiftUI split views use NSSplitView on macOS. Let AppKit restore user divider positions.
struct SplitPersistence: NSViewRepresentable {
    let name:String
    func makeNSView(context:Context) -> NSView { NSView() }
    func updateNSView(_ view:NSView,context:Context) {
        let name=name+WorkspacePreferences.layoutSuffix
        DispatchQueue.main.async {
            var ancestor:NSView?=view.superview
            while let node=ancestor {
                if let split=node as? NSSplitView { if split.autosaveName != name { split.autosaveName=name }; return }
                if let split=node.subviews.first(where:{ $0 is NSSplitView }) as? NSSplitView { if split.autosaveName != name { split.autosaveName=name }; return }
                ancestor=node.superview
            }
        }
    }
}

/// The macOS middle column ignores SwiftUI detail-only visibility. Keep its
/// native view alive (and its selection) while collapsing the containing split pane.
struct DocumentPaneCollapse:NSViewRepresentable {
    let hidden:Bool
    final class Coordinator { var width:CGFloat=280 }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context:Context) -> NSView { NSView() }
    func updateNSView(_ view:NSView,context:Context) {
        let coordinator=context.coordinator
        DispatchQueue.main.async {
            var child=view
            while let parent=child.superview {
                if let split=parent as? NSSplitView,split.isVertical {
                    guard child.isHidden != hidden else { return }
                    if hidden { coordinator.width=child.frame.width }
                    child.isHidden=hidden
                    split.adjustSubviews()
                    if !hidden,let index=split.subviews.firstIndex(of:child),index < split.subviews.count-1 {
                        split.setPosition(child.frame.minX+coordinator.width,ofDividerAt:index)
                    }
                    return
                }
                child=parent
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
        // Release-candidate smoke checks need the same AppKit preference isolation.
        if let id = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: id) != nil { return ".UITest." + id }
        #if DEBUG
        return ".Development.V2"
        #else
        return ".V2"
        #endif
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
        // Never inherit V1's production bookmark on a normal V2 launch.
        return UserDefaults(suiteName:"local.docvault.workspace.release.v2")!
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
    static func unassigned(_ record:DocumentMetadata) -> Bool {
        record.status != .trashed && record.status != .cancelled && (record.approved ?? record.editableFields).notebookID == nil
    }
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
            case "unassigned": matches = unassigned(record)
            case "saved": matches = record.status == .approved
            case "cancelled": matches = record.status == .cancelled
            case "trash": matches = record.status == .trashed
            default: matches = record.status != .cancelled && (groupNotebookIDs.map { ids in fields(record).notebookID.map { ids.contains($0) } ?? false } ?? (fields(record).notebookID?.uuidString == destination))
            }
            return matches && (tags?.matches(record, selected: selectedTags, mode: tagMatch) ?? true) && (query.isEmpty || fields(record).filename.localizedStandardContains(query) || (fields(record).title ?? "").localizedStandardContains(query))
        }
        guard !Task.isCancelled else { return [] }
        return (DocumentSortOrder(rawValue:sort) ?? .modified).sorted(filtered)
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

// One action set drives the native Note menu, row menu and note toolbar.
enum NoteCommand:String,CaseIterable {
    case attach="Add Attachment…"
    case bold="Bold",italic="Italic",underline="Underline"
    case formattedView="Note · Original Formatting",plainView="Plain Text",originalView="Original Imported Formatting",formattingCoverage="Formatting & Coverage…"
    case editNote="Focus Note Text",saveNote="Save Note",newNote="New Note",tab="Open in New Tab",window="Open in New Window",share="Share…",rename="Rename…",copy="Copy to…",duplicate="Duplicate",tags="Edit Tags…",shortcut="Add to Shortcuts",pin="Pin to Notebook",template="Save as Template…",link="Copy Note Link",ask="Ask AI…",analyze="Analyze Document",ocr="Make Searchable (OCR)",info="Note Info",export="Export…",pdf="Export as PDF…",printNote="Print…",trash="Move to Trash…",restore="Restore…",permanent="Delete Permanently…"
}
struct NoteActions {
    var commands:[NoteCommand:()->Void]=[:]
    var notebooks:[NotebookChoice]=[]
    var move:((UUID?)->Void)?
    var inTrash=false
}
private struct NoteActionsKey:FocusedValueKey { typealias Value=NoteActions }
private struct LibraryActionsKey:FocusedValueKey { typealias Value=[String:()->Void] }
extension FocusedValues {
    var noteActions:NoteActions? { get { self[NoteActionsKey.self] } set { self[NoteActionsKey.self]=newValue } }
    var libraryActions:[String:()->Void]? { get { self[LibraryActionsKey.self] } set { self[LibraryActionsKey.self]=newValue } }
}
struct NoteActionMenu:View {
    let actions:NoteActions
    @ViewBuilder private func item(_ command:NoteCommand) -> some View {
        Button(command.rawValue,role:command == .trash || command == .permanent ? .destructive : nil) { actions.commands[command]?() }
            .disabled(actions.commands[command] == nil)
            .help(actions.commands[command] == nil ? "Not available for this selection or deferred to a later package." : command.rawValue)
    }
    var body:some View {
        item(.newNote)
        item(.tab); item(.window); item(.share)
        Divider()
        item(.editNote);item(.saveNote);item(.attach)
        Menu("Format Text") { item(.bold);item(.italic);item(.underline) }
        item(.rename)
        Menu("Move to") {
            Button("No Notebook") { actions.move?(nil) }
            ForEach(actions.notebooks) { notebook in Button(notebook.classificationName) { actions.move?(notebook.id) } }
        }.disabled(actions.move == nil)
        item(.copy); item(.duplicate); item(.tags)
        Divider()
        item(.shortcut); item(.pin); item(.template); item(.link)
        Divider()
        item(.ask); item(.analyze); item(.ocr); item(.info)
        Divider()
        item(.export); item(.pdf); item(.printNote)
        Divider()
        if actions.inTrash { item(.restore); item(.permanent) }
        else { item(.trash) }
    }
}

/// Active operations never announce overall completion before their final verification.
struct OperationProgressView:View {
    let stage:String
    var completed:Int?=nil
    var total:Int?=nil
    var started:Date?=nil
    var cancel:(()->Void)?=nil
    var body:some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:5) {
                Text(stage).font(.callout)
                if let completed,let total,total > 0 {
                    ProgressView(value:min(0.99,max(0,Double(completed)/Double(total))))
                    Text("\(completed) of \(total)").font(.caption).monospacedDigit()
                } else { ProgressView().controlSize(.small) }
                if let started { TimelineView(.periodic(from:started,by:1)) { context in Text("Elapsed \(Int(max(0,context.date.timeIntervalSince(started)))) s").font(.caption).monospacedDigit() } }
            }
            Spacer(minLength:8)
            if let cancel { Button("Cancel",action:cancel) }
        }.accessibilityElement(children:.contain)
    }
}

struct BackgroundOCRWorkspace:View {
    @ObservedObject var model:LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Search & Background OCR").font(.title2.bold())
            Text("Existing PDF text and supported Evernote recognition are indexed locally. Resume to recognize remaining PDF and image pages on this Mac. Originals and note metadata are unchanged.").fixedSize(horizontal:false,vertical:true)
            if let status=model.backgroundText {
                Text(status.stage).font(.headline)
                Text("\(status.completed) complete · \(status.partial) partial · \(status.failed) failed · \(status.waiting) waiting · \(status.total) distinct files")
                if status.running { ProgressView();Text(status.filename);if status.totalPages > 0 { Text("Page \(status.page) of \(status.totalPages)") } }
                HStack {
                    Button(status.paused ? "Resume Background OCR" : "Pause Background OCR") { Task { await model.setBackgroundPaused(!status.paused) } }
                    Button("Retry Incomplete Files") { Task { await model.retryBackgroundText() } }.disabled(status.failed+status.partial+status.waiting == 0)
                }
                Text("Pause takes effect at a safe page boundary. Completed pages survive restart; unavailable iCloud files wait for download.").font(.caption)
            } else { ProgressView("Preparing search status…") }
            ScrollView { VStack(alignment:.leading) { ForEach(Array(model.backgroundWarnings.enumerated()),id:\.offset) { _,warning in Text(warning).font(.caption).textSelection(.enabled) } } }.frame(maxHeight:140)
            HStack { Spacer();Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width:600)
    }
}

struct NoteAttachmentActions {
    struct Item:Identifiable { let id:Int;let title:String;let preview:(()->Void)?;let export:()->Void }
    var items:[Item]=[]
    var details:(()->Void)?
}
private struct NoteAttachmentsKey:FocusedValueKey { typealias Value=NoteAttachmentActions }
extension FocusedValues {
    var noteAttachments:NoteAttachmentActions? { get { self[NoteAttachmentsKey.self] } set { self[NoteAttachmentsKey.self]=newValue } }
}
struct NoteAttachmentsMenu:View {
    let actions:NoteAttachmentActions
    var body:some View {
        Menu("Attachments (\(actions.items.count))") {
            if actions.items.isEmpty { Text("No attachments") }
            if actions.items.count == 1,let item=actions.items.first {
                Button("Preview") { item.preview?() }.disabled(item.preview == nil)
                Button("Export…",action:item.export)
            } else {
                ForEach(actions.items) { item in
                    Menu(attachmentMenuLabel(item.title,index:item.id)) {
                        Button("Preview") { item.preview?() }.disabled(item.preview == nil)
                        Button("Export…",action:item.export)
                    }
                }
            }
            if let details=actions.details { Divider();Button("Original Attachments & Added Files…",action:details) }
        }
    }
}

/// Display only: never changes storage, provenance or the export filename.
func attachmentMenuLabel(_ name:String,index:Int) -> String {
    var label=name.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
    if label.range(of:"^[0-9a-fA-F]{64}(?:[.-]|$)",options:.regularExpression) != nil || label.isEmpty {
        let ext=(label as NSString).pathExtension
        label="Attachment \(max(1,index+1))"+(ext.isEmpty ? "" : "."+String(ext.prefix(12)))
    }
    return label.count > 56 ? String(label.prefix(55))+"…" : label
}

/// A current-run estimate only; synchronization pauses are never counted as progress.
struct StartupEstimate {
    private var start:TimeInterval?,last:TimeInterval?
    private var initial=0,completed=0,total=0
    mutating func observe(phase:String,processed:Int,total:Int,writable:Bool,at now:TimeInterval) {
        guard !writable,phase == "checking" else { self=Self();return }
        if start == nil || processed < completed { start=now;initial=processed }
        if last == nil || processed != completed { last=now }
        completed=max(0,processed);self.total=max(0,total)
    }
    private var rate:Double? {
        guard let start,let last,last-start >= 2,completed-initial >= 10 else { return nil }
        return Double(completed-initial)/(last-start)
    }
    func fraction(at now:TimeInterval) -> Double? {
        guard total > 0 else { return nil }
        // Do not extrapolate percent completion: it represents checked records.
        return min(0.99,max(0,Double(completed)/Double(total)))
    }
    func secondsRemaining(at now:TimeInterval) -> Int? {
        guard let rate,let last,total > completed,now-last <= 5 else { return nil }
        let remaining=Double(total-completed)/rate-max(0,now-last)
        guard remaining >= 1,remaining.isFinite,remaining < 86_400 else { return nil }
        return max(5,Int((remaining/5).rounded(.up))*5)
    }
    func caption(at now:TimeInterval) -> String {
        guard let seconds=secondsRemaining(at:now) else { return "Estimating time remaining…" }
        if seconds < 60 { return "About \(seconds) seconds remaining" }
        return "About \(Int(ceil(Double(seconds)/60))) minutes remaining"
    }
}
