import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import DocVaultCore

struct LibraryView: View {
    @ObservedObject var model: LibraryViewModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.locale) private var locale
    @AppStorage("workspace.listDisplay", store: WorkspacePreferences.store) private var listDisplay = "cards"
    @AppStorage("workspace.hidePDFExtension", store: WorkspacePreferences.store) private var hideExtension = false
    @State private var destination = "all"
    @State private var notebookAction: NotebookAction?
    @State private var selectedTags: Set<UUID> = []
    @State private var tagMatch: TagMatchMode = .any
    @State private var selectedDocuments: Set<UUID> = []
    @State private var managingTags = false
    @State private var visibility: NavigationSplitViewVisibility = .all
    @AppStorage("workspace.panes",store:WorkspacePreferences.store) private var panes="all"
    @State private var query = ""
    @State private var records: [DocumentMetadata] = []
    @State private var displayedDestination = "all"
    @AppStorage("workspace.sort", store: WorkspacePreferences.store) private var sort = "modified"
    @AppStorage("workspace.inspector", store: WorkspacePreferences.store) private var inspectorVisible = true
    @State private var pickingPDF = false
    @State private var newNote = false
    @State private var nativeScanning = false
    @State private var phoneCapture = false
    @State private var preparingPDF = false
    @State private var confirmingPartialAnalysis = false
    @State private var confirmingCancellation = false
    @State private var confirmingTrash=false
    @State private var trashAction:DocumentTrashAction = .moveToTrash
    @State private var trashRequests:[DocumentTrashSelection]=[]
    @State private var showingCleanup = false
    @State private var extractionControlsExpanded = false
    @State private var workspaceWidth: CGFloat = 1320
    @State private var compactInspector = false
    @State private var attachmentActions=NoteAttachmentActions()
    @State private var noteControls:AnyView?
    @State private var contentActions:[NoteCommand:()->Void]=[:]
    @State private var notebookPreference:NotebookListPreference?
    @State private var backgroundOCRSheet=false

    private var notebookPreferenceKey:String? {
        guard let library=model.libraryID,let notebook=UUID(uuidString:destination),model.notebooks.contains(where:{ $0.id == notebook }) else { return nil }
        return NotebookListPreference.key(library:library,notebook:notebook)
    }
    private var effectiveDisplay:String { notebookPreferenceKey == nil ? listDisplay : notebookPreference?.display ?? listDisplay }
    private var effectiveSort:String { notebookPreferenceKey == nil ? sort : notebookPreference?.sort.rawValue ?? sort }
    private var listDisplayBinding:Binding<String> { .init(get:{ effectiveDisplay },set:{ value in saveNotebookPreference(display:value,order:effectiveSort) }) }
    private var sortBinding:Binding<String> { .init(get:{ effectiveSort },set:{ value in saveNotebookPreference(display:effectiveDisplay,order:value) }) }
    private func loadNotebookPreference() {
        notebookPreference=nil
        if let key=notebookPreferenceKey,let data=WorkspacePreferences.store.data(forKey:key),let value=try? JSONDecoder().decode(NotebookListPreference.self,from:data),value.valid { notebookPreference=value }
    }
    private func saveNotebookPreference(display:String,order:String) {
        if let key=notebookPreferenceKey {
            let preference=NotebookListPreference(sort:DocumentSortOrder(rawValue:order) ?? .modified,display:display)
            notebookPreference=preference
            if let bytes=try? JSONEncoder().encode(preference) { WorkspacePreferences.store.set(bytes,forKey:key) }
        } else { listDisplay=display;sort=order }
    }
    private var destinations: [(String, String, String)] {
        [("inbox", "Inbox", "tray"), ("all", "All Documents", "doc.on.doc"),
         ("unassigned", "Unassigned", "tray.full"), ("review", "Needs Review", "checkmark.bubble"), ("saved", "Saved", "checkmark.seal"),
         ("cancelled", "Cancelled", "archivebox"), ("trash", "Trash", "trash")]
    }
    private func matches(_ record: DocumentMetadata, destination: String) -> Bool {
        if record.status == .trashed { return destination == "trash" }
        if destination == "trash" { return false }
        return switch destination {
        case "inbox": record.status != .approved && record.status != .cancelled
        case "all": record.status != .cancelled
        case "review": [.awaitingReview, .failed].contains(record.status)
        case "unassigned": DocumentListProjection.unassigned(record)
        case "saved": record.status == .approved
        case "cancelled": record.status == .cancelled
        default: record.status != .cancelled && (model.groupNotebookIDs(destination).map { ids in fields(record).notebookID.map { ids.contains($0) } ?? false } ?? (fields(record).notebookID?.uuidString == destination))
        }
    }
    private func restoreDestination() {
        guard let id = model.libraryID else { return }
        let stored: String = WorkspacePreferences.store.string(forKey: "workspace.destination." + id.uuidString) ?? "all"
        let standard: Bool = destinations.contains(where: { $0.0 == stored })
        let notebook: Bool = model.notebooks.contains(where: { $0.id.uuidString == stored })
        let group: Bool = model.notebookCatalog.groups.contains(where: { "group:" + $0.id.uuidString == stored })
        destination = (standard || notebook || group) ? stored : "all"
    }
    private func fields(_ record: DocumentMetadata) -> FilingMetadata { record.approved ?? record.editableFields }
    private var destinationTitle: String { destinations.first { $0.0 == destination }?.1 ?? model.notebooks.first { $0.id.uuidString == destination }.map { model.notebookLabel($0) } ?? model.notebookCatalog.groups.first { "group:" + $0.id.uuidString == destination }?.name ?? "Documents" }
    private var workspace: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: $destination) {
                Section {
                    ForEach(destinations, id: \.0) { item in
                        Label { HStack { Text(item.1).lineLimit(2).fixedSize(horizontal: false, vertical: true); Spacer(); Text(model.documents.count { matches($0, destination: item.0) }, format: .number).foregroundStyle(.primary).monospacedDigit() } } icon: { Image(systemName: item.2) }
                            .tag(item.0).help(item.0 == "cancelled" ? "Cancelled documents are preserved and can be restored to Inbox." : item.1).accessibilityIdentifier("sidebar-\(item.0)")
                    }
                } header: { Text("Library").foregroundStyle(Color(nsColor: .labelColor)) }
                NotebookHierarchySidebar(model: model, destination: $destination)
                TagSidebar(model: model, selected: $selectedTags, match: $tagMatch, manage: { managingTags = true })
            }
            .listStyle(.sidebar).navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } content: {
            VStack(spacing: 0) {
                HStack {
                    Text(query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? destinationTitle : "Search · All Documents").font(.headline)
                    Spacer()
                    if destination == "trash" {
                        Button("Empty Trash…",role:.destructive) { requestTrash(.deletePermanently,ids:[],empty:true) }.disabled(model.busy || (!model.documents.contains(where:{ $0.status == .trashed }) && model.pendingPermanentDeletions == 0))
                    }
                    Menu {
                        Picker("List display", selection: listDisplayBinding) { Text("Preview Cards").tag("cards"); Text("Compact").tag("compact") }
                        Toggle("Hide PDF extensions", isOn: $hideExtension)
                    } label: { Image(systemName: "list.bullet") }
                        .menuStyle(.borderlessButton).fixedSize().help("Document list display options").accessibilityLabel("List display options").accessibilityIdentifier("listDisplayMenu")
                    Menu { Picker("Sort documents", selection: sortBinding) {
                        ForEach(DocumentSortOrder.allCases,id:\.self) { Text($0.label).tag($0.rawValue) }
                    } } label: { Image(systemName: "arrow.up.arrow.down") }
                        .menuStyle(.borderlessButton).fixedSize().help("Sort documents").accessibilityLabel("Sort documents")
                }.padding(.horizontal, 14).padding(.vertical, 12)
                HStack {
                    Text("\(selectedDocuments.count) selected").font(.caption)
                    Spacer()
                    Button("Manage Tags…") { managingTags = true }.disabled(!model.isOpen || model.busy)
                }.padding(.horizontal, 12)
                List(selection: $selectedDocuments) {
                    ForEach(records) { record in
                        DocumentRow(record:record,processing:model.processingID == record.id,model:model,previewVersion:0,display:effectiveDisplay).tag(record.id)
                            .contextMenu { documentContextMenu(record) }

                    }
                }.listStyle(.inset).accessibilityLabel("Documents").accessibilityIdentifier("persistentDocuments")
                if records.isEmpty { Text(query.isEmpty ? (model.notebooks.contains { $0.id.uuidString == destination } ? "This notebook is empty" : "No documents here") : "No matching documents").foregroundStyle(.primary).font(.callout).padding() }
                if let message = model.searchMessage { Text(message).font(.caption).padding(8) }
                Text("\(records.count) documents").font(.caption).foregroundStyle(.primary).padding(8)
            }.navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
                .background(DocumentPaneCollapse(hidden:panes == "note"))
        } detail: {
            VStack(spacing: 0) {
                if model.libraryKind.isProduction, let status = model.storageMessage { Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled).padding(8) }
                if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout).padding(10).textSelection(.enabled) }
                if !model.libraryWarnings.isEmpty {
                    DisclosureGroup("Library warnings (\(model.libraryWarnings.count))") { ScrollView { ForEach(Array(model.libraryWarnings.enumerated()), id: \.offset) { _, warning in Text(warning).font(.caption).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true) } }.frame(maxHeight:100) }.frame(maxWidth:480,alignment:.leading).padding(10)
                }
                if let progress=model.backgroundText,progress.running || (!progress.paused && progress.waiting > 0) {
                    HStack {
                        Text(progress.stage).font(.caption).lineLimit(1)
                        Spacer()
                        Button("Background OCR…") { backgroundOCRSheet=true }.buttonStyle(.link)
                    }.padding(.horizontal,12).padding(.vertical,5)
                }
                if !model.libraryWritable { startupNotice }
                if model.busy && model.isOpen { processingBanner }
                if let record = model.selected {
                    noteHeading(record)
                    if let noteControls { noteControls.padding(.horizontal,20).padding(.vertical,8).background(Color(nsColor:.windowBackgroundColor)) }
                    documentContent(record).frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("Select a document", systemImage: "doc.text.viewfinder", description: Text("Import a PDF, analyze it on-device, and review before saving."))
                }
            }
            .inspector(isPresented: Binding(get: { inspectorVisible && workspaceWidth >= 1120 }, set: { if workspaceWidth >= 1120 { inspectorVisible = $0 } })) {
                if let record=model.selected { inspector(record).disabled(record.migration != nil).inspectorColumnWidth(min:280,ideal:320,max:420) }
            }
            .navigationTitle("DocVault")
        }
    }
    private var configuredWorkspace: some View {
        workspace
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing:.sidebarToggle)
        .focusedSceneValue(\.noteActions,noteActions(model.selected.map(moveSelection) ?? selectedDocuments))
        .focusedSceneValue(\.libraryActions,libraryActions)
        .focusedSceneValue(\.trashDocumentAction, moveToTrashCommand)
        .focusedSceneValue(\.newNote, model.canCreateNote ? { beginWorkspaceNote() } : nil)
        .focusedSceneValue(\.phoneCapture, { phoneCapture = true })
        .focusedSceneValue(\.nativeScan, { nativeScanning = true })
        .focusedSceneValue(\.preparePDF, { preparingPDF = true })
        .focusedSceneValue(\.newNotebook, model.isOpen && !model.busy ? { notebookAction = .create(assign: false) } : nil)
        .focusedSceneValue(\.toggleMetadataInspector, { toggleInspector() })
        .navigationTitle("DocVault")
        .navigationSubtitle(model.libraryKind.isProduction ? "" : model.libraryLabel)
        .background(SplitPersistence(name: "DocVault.workspace"))
        .background(WindowSizeObserver(width: $workspaceWidth, preferenceKey: model.demonstration ? "workspace.demoWindowSize" : "workspace.windowSize"))
        .sheet(item: Binding(get: { compactInspector ? nil : notebookAction }, set: { notebookAction = $0 })) { action in
            NotebookEditor(action: action, model: model) { notebookAction = nil }
        }
        .sheet(isPresented: $compactInspector) {
            if let record = model.selected {
                VStack(spacing: 0) {
                    HStack { Spacer(); Button("Done") { compactInspector = false }.keyboardShortcut(.cancelAction) }.padding(12)
                    inspector(record)
                }.frame(width: 380, height: 600)
                    .sheet(item: $notebookAction) { action in NotebookEditor(action: action, model: model) { notebookAction = nil } }
            }
        }
        .toolbar {
            ToolbarItem(placement:.primaryAction) {
                Button { beginWorkspaceNote() } label: { Label("New Note",systemImage:"square.and.pencil") }
                    .help(model.canCreateNote ? "Create a note in this workspace (⌘N)" : "New Note is available after the library’s access and synchronization checks complete.").accessibilityIdentifier("newWorkspaceNote")
                    .disabled(!model.canCreateNote || newNote)
            }
            ToolbarItem(placement: .principal) {
                TextField("Search entire library", text: $query).textFieldStyle(.roundedBorder)
                    .frame(minWidth:180,idealWidth:280,maxWidth:360)
                    .accessibilityLabel("Search text and metadata across the entire library")
                    .accessibilityIdentifier("metadataFilter")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { pickingPDF = true } label: { Label("Import PDF", systemImage: "square.and.arrow.down").labelStyle(.titleAndIcon) }
                    .help("Import a PDF into the selected library").accessibilityIdentifier("importInboxPDF").disabled(model.busy || !model.isOpen)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Quick Analysis") { model.analysisMode = .quick; analyze() }
                    Button("Deep Analysis") { model.analysisMode = .deep; analyze() }
                } label: { Label("Analyze", systemImage: "sparkles").labelStyle(.titleAndIcon) }.help("Analyze the selected PDF on-device").accessibilityIdentifier("analyzeDocumentMenu")
                    .disabled(model.busy || model.selected == nil || model.isSaved || model.selected?.status == .cancelled || model.selected?.sourceFormat != "pdf" || model.selected?.migration != nil)
            }
            if model.processingID != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { model.cancelProcessing() } label: { Label("Cancel Processing", systemImage: "xmark.circle") }
                        .help("Cancel processing and retain completed work").disabled(model.cancellationRequested)
                        .accessibilityIdentifier("cancelProcessingToolbar")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { toggleInspector() } label: { Label("Inspector", systemImage: "sidebar.right").labelStyle(.titleAndIcon) }
                    .help("Show or hide metadata inspector (⌥⌘I)")
                    .accessibilityLabel("Metadata Inspector").accessibilityIdentifier("toggleInspector").disabled(model.selected == nil)
            }
            ToolbarItem(placement:.navigation) {
                Button { setPanes(panes == "all" ? "notes" : "all") } label: { Label("Navigation",systemImage:"sidebar.left") }
                    .help("Show or hide navigation sidebar")
            }
            ToolbarItem(placement:.navigation) {
                Button { setPanes(panes == "note" ? "all" : "note") } label: { Label("Expand Note",systemImage:panes == "note" ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }
                    .help("Expand the note or restore workspace panes")
            }
        }
    }
    var body: some View {
        configuredWorkspace
        .task { setPanes(panes); if listDisplay == "detailed" { listDisplay="cards" }; await model.open() }
        .onChange(of: model.draft) { model.draftChanged() }
        .onChange(of: model.libraryID) { restoreDestination();loadNotebookPreference() }
        .onChange(of:model.notebookNavigationVersion) { if let id=model.requestedNotebook { destination=id.uuidString } }
        .sheet(isPresented:$backgroundOCRSheet) { BackgroundOCRWorkspace(model:model) }
        .sheet(isPresented:$phoneCapture) { IPhoneCaptureWorkspace(library:model) }
        .sheet(isPresented:$nativeScanning) { NativeScannerWorkspace(library:model) }
        .sheet(isPresented:$preparingPDF) { PDFPreparationWorkspace(library:model,initialURLs:model.previewURL.map { [$0] } ?? [],initialDocumentID:model.selectedID,knownBlankPages:Set((model.extraction?.pages ?? []).filter { $0.status == .blank }.map(\.number))) }
        .sheet(isPresented: $managingTags) { ManageTagsWorkspace(model: model, selectedDocuments: selectedDocuments) }
        .onChange(of: selectedDocuments) {
            if selectedDocuments.count == 1, let id = selectedDocuments.first, id != model.selectedID { Task { await model.select(id) } }
        }
        .onChange(of: model.selectedID) {
            contentActions=[:];noteControls=nil;attachmentActions=NoteAttachmentActions()
            if selectedDocuments.count <= 1 {
                if let id = model.selectedID { selectedDocuments = Set([id]) } else { selectedDocuments.removeAll() }
            }
        }
        .onChange(of: model.snapshotVersion) {
            selectedTags.formIntersection(Set(model.tagCatalog.active.map(\.id)))
            if destination.hasPrefix("group:"), !model.notebookCatalog.groups.contains(where: { "group:" + $0.id.uuidString == destination }) { destination = "all" }
        }
        .onChange(of: destination) {
            loadNotebookPreference()
            if let id = model.libraryID { WorkspacePreferences.store.set(destination, forKey: "workspace.destination." + id.uuidString) }
            query = ""; records = []
            if let selected = model.selected, !matches(selected, destination: destination) {
                Task { await model.select(nil) }
            }
        }
        .task(id: DocumentListQuery(version: model.snapshotVersion+(query.isEmpty ? 0:model.backgroundIndexVersion), destination: destination, filter: query, sort: effectiveSort, tagIDs: selectedTags, tagMatch: tagMatch)) {
            let searching = !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            let matching = await model.fullTextMatches(query)
            let snapshot = model.documents.filter { matching?.contains($0.id) ?? true }
            let destination = searching ? "all" : self.destination, query = self.query, sort = self.effectiveSort
            let groupIDs = model.groupNotebookIDs(destination)
            let tags = model.tagCatalog, selectedTags: Set<UUID> = searching ? [] : self.selectedTags, tagMatch = self.tagMatch
            let worker = Task.detached(priority: .userInitiated) {
                DocumentListProjection.records(snapshot, destination: destination, query: matching == nil ? query : "", sort: sort, groupNotebookIDs: groupIDs, tags: tags, selectedTags: selectedTags, tagMatch: tagMatch)
            }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            records = result
            selectedDocuments.formIntersection(Set(result.map(\.id)))
            guard !newNote else { return }
            if displayedDestination != destination {
                displayedDestination = destination
                if !result.contains(where: { $0.id == model.selectedID }) { await model.select(result.first?.id) }
            } else if (groupIDs != nil || !selectedTags.isEmpty), let id = model.selectedID, !result.contains(where: { $0.id == id }) {
                await model.select(nil)
            }
        }
        .fileImporter(isPresented: $pickingPDF, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { Task { await model.importPDF(url) } }
        }
        .alert("Identical document found", isPresented: $model.showDuplicateChoice) {
            Button("Import Anyway") { Task { await model.retainDuplicate() } }
            if model.duplicateMatches.contains(where:{ $0.status == .trashed }) { Button("Restore Trashed Document") { Task { await model.restoreDuplicate() } } }
            Button("Skip") { model.cancelDuplicate() }
            Button("Cancel Import", role: .cancel) { model.cancelDuplicate() }
        } message: { Text(model.duplicateDescription) }
        .confirmationDialog("Analyze incomplete extraction?", isPresented: $confirmingPartialAnalysis) {
            Button("Analyze Available Text") { Task { await model.analyze(allowPartialAnalysis: true) } }
            Button("Keep Reviewing", role: .cancel) {}
        } message: { Text("AI will use available text only. Missing pages remain marked; your review draft is preserved.") }
        .confirmationDialog(trashConfirmation,isPresented:$confirmingTrash,titleVisibility:.visible) {
            if case .restore = trashAction {
                Button("Restore") { Task { await model.changeTrash(trashAction,selections:trashRequests) } }
            } else {
                Button(trashActionTitle,role:.destructive) { Task { await model.changeTrash(trashAction,selections:trashRequests) } }
            }
            Button("Cancel",role:.cancel) { trashRequests=[] }
        } message: { Text(trashActionTitle == "Delete Permanently" ? "This removes owned document copies and history. Minimal deletion tombstones, source ENEX archives and independent backups remain. This cannot be undone in this library." : "Original documents and assignments remain protected. The action applies only to the confirmed selection.") }
        .confirmationDialog("Cancel this import?", isPresented: $confirmingCancellation) {
            Button("Cancel Import", role: .destructive) { Task { await model.cancelSelected() } }
            Button("Keep Reviewing", role: .cancel) {}
        } message: { Text("The copy and review draft are retained in Cancelled. The original is unchanged.") }
        .sheet(isPresented: $showingCleanup) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Cleanup Preview").font(.title2.bold())
                Text("No files are deleted. Originals and recovery data remain protected.")
                if let preview = model.cleanupPreview {
                    Text("\(preview.candidates.count) candidates · Audit \(preview.id.uuidString)").font(.caption).textSelection(.enabled)
                    ScrollView { VStack(alignment: .leading) {
                        ForEach(preview.candidates, id: \.path) { Text("\($0.path) · \($0.bytes) bytes").font(.caption).textSelection(.enabled) }
                        ForEach(preview.warnings, id: \.self) { Text($0).font(.caption) }
                    } }.frame(minHeight: 120)
                }
                Button("Done") { showingCleanup = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width: 560)
        }
    }
    private var moveToTrashCommand:(@MainActor ()->Void)? {
        guard !model.busy, !selectedDocuments.isEmpty, destination != "trash" else { return nil }
        return { requestTrash(.moveToTrash,ids:selectedDocuments) }
    }
    private func documentContextMenu(_ record:DocumentMetadata) -> some View { NoteActionMenu(actions:noteActions(moveSelection(record))) }
    private func setPanes(_ value:String) {
        panes=value
        visibility=value == "all" ? .all : .doubleColumn
    }
    private var libraryActions:[String:()->Void] {
        var result:[String:()->Void]=[
            "PDF Diagnostic…":{ openWindow(id:"diagnostics") },
            "Inspect ENEX Files…":{ openWindow(id:"enex-inspection") },
            "Toggle Navigation Sidebar":{ setPanes(panes == "all" ? "notes" : "all") },
            "Expand / Restore Note":{ setPanes(panes == "note" ? "all" : "note") }
        ]
        if model.isOpen {
            result["Show Library in Finder"]={ model.revealLibrary() }
            result["Background OCR…"]={ backgroundOCRSheet=true }
            result["iPhone / iPad Capture…"]={ phoneCapture=true }
            result["Scan from Scanner…"]={ nativeScanning=true }
            if !model.busy {
                result["Import PDF…"]={ pickingPDF=true }
                result["Import from Evernote…"]={ openWindow(id:"evernote-migration") }
                result["Rebuild Search Index"]={ Task { await model.rebuildSearch() } }
                result["Cleanup Preview…"]={ Task { await model.previewCleanup(); showingCleanup=true } }
                if model.selected?.migration == nil { result["Prepare / Merge PDFs…"]={ preparingPDF=true } }
            }
        }
        return result
    }
    private func noteActions(_ ids:Set<UUID>) -> NoteActions {
        var actions=NoteActions(notebooks:model.notebooks)
        let selection=ids.compactMap { model.document($0) }
        if model.canCreateNote { actions.commands[.newNote]={ beginWorkspaceNote() } }
        guard !selection.isEmpty else { return actions }
        actions.inTrash=selection.allSatisfy { $0.status == .trashed }
        if !model.busy && !selection.contains(where:{ $0.status == .processing }) {
            if actions.inTrash {
                actions.commands[.restore]={ requestTrash(.restore,ids:ids) }
                actions.commands[.permanent]={ requestTrash(.deletePermanently,ids:ids) }
            } else if selection.allSatisfy({ $0.status != .trashed }) {
                actions.commands[.trash]={ requestTrash(.moveToTrash,ids:ids) }
                actions.commands[.tags]={ selectedDocuments=ids; managingTags=true }
            }
            if let request=model.notebookMove(ids) { actions.move={ notebook in Task { await model.moveDocuments(request,to:notebook) } } }
        }
        if selection.count == 1,let record=selection.first,record.id == model.selectedID {
            actions.commands[.info]={ toggleInspector() }
            if !model.busy,![.processing,.cancelled,.trashed].contains(record.status) {
                actions.commands[.attach]={ Task { await addAttachmentToNote(model) } }
            }
            actions.commands.merge(contentActions,uniquingKeysWith:{ _,new in new })
            if !model.busy, record.status != .approved,record.status != .cancelled,record.status != .trashed,record.migration == nil,record.sourceFormat == "pdf" {
                actions.commands[.analyze]={ analyze() }
            }
            // Reuse the verified native PDF URL. Other export formats await the unified viewer.
            if record.sourceFormat == "pdf",record.migration == nil,let url=model.previewURL {
                actions.commands[.export]={ exportPDF(url) }
                actions.commands[.pdf]={ exportPDF(url) }
                actions.commands[.printNote]={
                    guard let document=PDFDocument(url:url),let operation=document.printOperation(for:NSPrintInfo.shared,scalingMode:.pageScaleDownToFit,autoRotate:true) else { return }
                    operation.run()
                }
            }
        }
        return actions
    }
    private func exportPDF(_ url:URL) {
        let panel=NSSavePanel(); panel.allowedContentTypes=[.pdf]; panel.nameFieldStringValue=url.lastPathComponent
        guard panel.runModal() == .OK,let target=panel.url else { return }
        do { try Data(contentsOf:url).write(to:target,options:.atomic) } catch { model.errorMessage="The PDF copy could not be exported. The library original is unchanged." }
    }
    private func beginWorkspaceNote() {
        guard !newNote else { return }
        newNote=true
        let notebook=UUID(uuidString:destination).flatMap { id in model.notebooks.contains(where:{ $0.id == id }) ? id : nil }
        Task {
            defer { newNote=false }
            if await model.beginWorkspaceNote(notebookID:notebook) {
                query="";selectedTags=[]
                if notebook == nil { destination="inbox" }
            }
        }
    }
    @ViewBuilder private func documentContent(_ record:DocumentMetadata) -> some View {
        Group {
                        if record.sourceFormat == "pdf",record.migration == nil { PDFNoteWorkspace(record:record,model:model,attachmentsChanged:{ id,actions in if model.selectedID == id { attachmentActions=actions } }).id(record.id) }
                        else if record.migration != nil || record.note != nil { NoteDocumentWorkspace(record:record,model:model,startEditing:model.newWorkspaceNoteID == record.id,attachmentsChanged:{ id,actions in if model.selectedID == id { attachmentActions=actions } },actionsChanged:{ id,commands in if model.selectedID == id { contentActions=commands } },controlsChanged:{ id,controls in if model.selectedID == id { noteControls=controls } }).equatable().id(record.id) }
                        else { PDFWorkspace(url: model.previewURL, suggestedRotations: Dictionary(uniqueKeysWithValues: (model.extraction?.pages ?? []).compactMap { page in page.suggestedPreviewRotation.map { (page.number,$0) } })) }
        }.focusedSceneValue(\.noteAttachments,attachmentActions)
    }
    private var startupNotice:some View {
        VStack(alignment:.leading,spacing:6) {
            if let failure=model.startupFailure {
                Label("Library unavailable",systemImage:"exclamationmark.triangle").font(.headline)
                Text(failure).textSelection(.enabled)
                Text("Check folder access and downloads, then retry or select the library in Settings.")
                Button("Retry Opening Library") { Task { if model.isOpen { await model.reloadProductionLibrary() } else { await model.open() } } }
            } else {
                Text(model.isOpen ? "Preparing library for editing" : "Opening library…").font(.headline)
                if model.startupStatus.phase == "waiting" {
                    Label("Waiting for library access or synchronization — time estimate unavailable",systemImage:"exclamationmark.triangle")
                } else {
                    TimelineView(.periodic(from:.now,by:1)) { _ in
                        let now=ProcessInfo.processInfo.systemUptime
                        VStack(alignment:.leading,spacing:4) {
                            if let fraction=model.startupEstimate.fraction(at:now) {
                                ProgressView(value:fraction,total:1).progressViewStyle(.linear)
                            } else { ProgressView().progressViewStyle(.linear) }
                            Text(model.startupEstimate.caption(at:now)).font(.caption)
                        }
                    }
                    if model.startupStatus.total > 0,model.startupStatus.phase == "checking" {
                        Text("Checked \(model.startupStatus.processed) of \(model.startupStatus.total) records").font(.caption)
                    }
                }
                Text(model.startupStatus.message)
                Text("New Note will be available when the library is safe to edit. Cached notes remain readable.").font(.caption)
                if model.isOpen,model.startupStatus.phase == "waiting" { Button("Reload Synchronized Changes") { Task { await model.reloadProductionLibrary() } } }
            }
        }.font(.callout).padding(12).frame(maxWidth:.infinity,alignment:.leading)
    }
    private func noteHeading(_ record:DocumentMetadata) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:5) {
                Button("All Notes") { destination="all" }.buttonStyle(.plain)
                if let notebook=model.notebooks.first(where:{ $0.id == fields(record).notebookID }) {
                    ForEach(model.notebookCatalog.path(to:model.notebookCatalog.notebooks.first(where:{ $0.id == notebook.id })?.parentGroupID)) { group in
                        Image(systemName:"chevron.right").font(.caption2)
                        Button(group.name) { destination="group:"+group.id.uuidString }.buttonStyle(.plain)
                    }
                    Image(systemName:"chevron.right").font(.caption2)
                    Button(notebook.name) { destination=notebook.id.uuidString }.buttonStyle(.plain)
                }
                Spacer(minLength:8)
            }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text("Edited "+record.contentModifiedAt.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
            if !(record.importSource == "native-note" && record.status == .awaitingReview) { Text(record.displayTitle).font(.title.bold()).textSelection(.enabled).lineLimit(3) }
        }.padding(.horizontal,20).padding(.vertical,12).frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
            .contextMenu { NoteActionMenu(actions:noteActions(moveSelection(record))) }
            .help("Right-click for note actions. The same actions are available in the Note menu.")
    }
    private var trashActionTitle:String {
        switch trashAction { case .moveToTrash:"Move to Trash"; case .restore:"Restore"; case .deletePermanently:"Delete Permanently" }
    }
    private var trashConfirmation:String { "\(trashActionTitle): \(trashRequests.count) document(s)?" }
    private func requestTrash(_ action:DocumentTrashAction,ids:Set<UUID>,empty:Bool = false) {
        Task {
            do { trashRequests=try await model.prepareTrashAction(action,ids:ids,empty:empty); guard !trashRequests.isEmpty else { return }; trashAction=action; confirmingTrash=true }
            catch { model.errorMessage=error.localizedDescription }
        }
    }
    private func moveSelection(_ record:DocumentMetadata) -> Set<UUID> {
        selectedDocuments.contains(record.id) ? selectedDocuments : [record.id]
    }
    private func moveDocumentsFromRow(_ record:DocumentMetadata,to notebook:UUID?) {
        if let request = model.notebookMove(moveSelection(record)) { Task { await model.moveDocuments(request,to:notebook) } }
    }
    private func toggleInspector() {
        if workspaceWidth < 1120 { compactInspector.toggle() } else { inspectorVisible.toggle() }
    }
    private func analyze() {
        if model.extraction?.hasIncompletePages == true && model.extraction?.configuration == model.extractionConfiguration { confirmingPartialAnalysis = true }
        else { Task { await model.analyze() } }
    }
    private var processingBanner: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                OperationProgressView(stage:model.cancellationRequested ? "Cancelling safely…" : (model.processingID == nil ? "Updating library" : "Processing on this Mac"))
                if model.cancellationRequested { Text("Cancelling… completed work is being retained.") }
                else if let progress = model.analysisProgress {
                    Text(progress.isRefiningFilename ? "Refining descriptive filename…" : progress.plannedChunks == 0 ? "Preparing bounded analysis…" : "\(progress.mode.label) · \(progress.completedChunks)/\(progress.plannedChunks) chunks · \(progress.analyzedPages)/\(progress.totalPages) pages")
                } else if let progress = model.extractionProgress {
                    Text("\(progress.stage) · \(progress.completedPages)/\(progress.totalPages) pages").accessibilityIdentifier("ocrProgress")
                } else { Text(model.processingID == nil ? "Checking library information and synchronization…" : "Preparing document processing…") }
                if let id = model.processingID, let record = model.documents.first(where: { $0.id == id }) { Text(fields(record).filename).font(.caption).foregroundStyle(.primary).lineLimit(1) }
            }.font(.callout)
            Spacer()
            if model.processingID != nil { Button("Cancel") { model.cancelProcessing() }.disabled(model.cancellationRequested).accessibilityIdentifier("cancelExtraction") }
        }.padding(12).background(.quaternary.opacity(0.4))
    }
    private func inspector(_ record: DocumentMetadata) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Document Details").font(.headline)
                Spacer()
                Text(model.processingID == record.id ? "Processing" : record.status.label).font(.caption).foregroundStyle(.primary).accessibilityIdentifier("inboxProcessingStatus")
            }.padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.isSaved { savedPrimary(record.approved ?? record.editableFields) }
                    else { primaryReview.disabled(!model.canReview).id(record.id) }
                    if model.savingDraft { Text("Saving draft…").font(.caption) }
                    if model.canReview && model.sanitizedFilename != model.draft.filename {
                        Text("Will save as: \(model.sanitizedFilename)").font(.caption).textSelection(.enabled)
                    }
                    InspectorSection("Document Information") {
                        LabeledContent("Created",value:record.contentCreatedAt.formatted(date:.abbreviated,time:.shortened))
                        LabeledContent("Modified",value:record.contentModifiedAt.formatted(date:.abbreviated,time:.shortened))
                        LabeledContent("Imported",value:record.importedAt.formatted(date:.abbreviated,time:.shortened))
                        if model.isSaved { savedInformation(record.approved ?? record.editableFields) }
                        else { documentInformation.disabled(!model.canReview) }
                    }
                    InspectorSection("Additional Metadata") {
                        if model.isSaved {
                            let fields = record.approved ?? record.editableFields
                            if let title = fields.title { LabeledContent("Title", value: title) }
                            if let date = fields.documentDate { LabeledContent("Date precision", value: date.precision.rawValue.capitalized) }
                            if let currency = fields.amount?.currency { LabeledContent("Currency code", value: currency) }
                        } else { additionalMetadata.disabled(!model.canReview) }
                    }
                    InspectorSection("AI Suggestions") {
                        if let suggestion = record.suggested {
                            Text(suggestion.filename).font(.callout).textSelection(.enabled)
                            if let summary = suggestion.summary { Text(summary).font(.callout).textSelection(.enabled) }
                            if !model.isSaved && record.status != .cancelled {
                                Button("Use Latest AI Suggestions") { model.useLatestSuggestion() }.disabled(model.busy)
                            }
                            if model.isSaved { Text(record.status == .trashed ? "In Trash — restore before editing." : "Saved metadata reflects manual approval.").font(.caption) }
                        } else { Text("No AI suggestions recorded. You can review and file manually.").font(.callout) }
                    }
                    InspectorSection("Evidence & Warnings") {
                        if record.reviewWarnings.isEmpty && record.failureCode == nil && record.evidence.isEmpty {
                            Text("No recorded evidence or warnings.").font(.callout)
                        }
                        ForEach(record.reviewWarnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.callout).textSelection(.enabled) }
                        if let failure = record.failureCode { Text("\(failure). Retry or file manually.").font(.callout) }
                        evidence(record)
                    }
                    if !record.reviewWarnings.isEmpty || record.failureCode != nil {
                        Label("Review recorded warnings before approving.", systemImage: "exclamationmark.triangle").font(.caption)
                    }
                    if record.sourceFormat == "pdf" && record.migration == nil { processingDetails(record) }
                    InspectorSection("Provenance & Diagnostics") {
                        Text("Original: \(record.originalFilename)\nSHA-256: \(record.sha256)").font(.caption).textSelection(.enabled)
                        if let run = model.analysisRun {
                            Text("Provider: \(run.provider)\nExtraction: \(run.extractionArtifact)\nSubmitted pages: \(run.coverage.submittedPages.map(String.init).joined(separator: ", "))\nOmitted: \(run.coverage.omittedPages.map(String.init).joined(separator: ", "))\nUnsuccessful: \(run.coverage.unsuccessfulAnalysisPages.map(String.init).joined(separator: ", "))").font(.caption).textSelection(.enabled)
                            if let instructions = run.aiInstructions { Text("AI configuration revision: \(instructions.revisionID.uuidString)\nEffective SHA-256: \(instructions.effectiveFingerprint)").font(.caption).textSelection(.enabled) }
                            if let naming = run.filenameReview { Text("Filename review (\(naming.status.rawValue)): \(naming.initialFilename) → \(naming.acceptedFilename ?? "manual review")").font(.caption).textSelection(.enabled) }
                            if let assessment = run.filenameAssessment { Text(String(describing: assessment)).font(.caption).textSelection(.enabled) }
                            Text(run.comprehensiveSummary).font(.caption).textSelection(.enabled)
                            ForEach(Array(run.conflicts.enumerated()), id: \.offset) { _, conflict in Text("Conflict: \(conflict.field): \(conflict.values.joined(separator: ", "))").font(.caption).foregroundStyle(.orange) }
                            ForEach(Array(run.chunks.flatMap { $0.result?.sections ?? [] }.enumerated()), id: \.offset) { _, section in Text("\(section.title) · Page \(section.page): \(section.excerpt ?? "")").font(.caption) }
                        }
                        if let extraction = model.extraction {
                            ExtractionResultView(result: extraction, isActive: model.busy, showSummary: false)
                            InspectorSection("Extracted Text") { Text(extraction.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                        }
                    }
                    Text(model.readiness?.message ?? "Checking on-device AI…").font(.caption).foregroundStyle(.primary)
                    Text("AI is optional. Originals are never rewritten.").font(.caption).foregroundStyle(.primary)
                }.padding(16).textFieldStyle(.roundedBorder)
            }.accessibilityIdentifier("metadataInspector")
            Divider()
            if record.status == .trashed {
                HStack {
                    Button("Restore…") { requestTrash(.restore,ids:[record.id]) }
                    Spacer()
                    Button("Delete Permanently…",role:.destructive) { requestTrash(.deletePermanently,ids:[record.id]) }
                }.disabled(model.busy).padding(14)
            } else if record.status == .cancelled {
                Button("Restore to Inbox") { Task { await model.restoreSelected() } }.disabled(model.busy).padding(14)
            } else if !model.isSaved {
                VStack(spacing: 10) {
                    HStack {
                        Button("Cancel Import…") { confirmingCancellation = true }.accessibilityIdentifier("cancelInboxImport")
                        Spacer(minLength: 4)
                        Button("Approve & Save") { Task { await model.approve() } }.buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("approveInboxDocument").disabled(!model.draft.validationIssues.isEmpty)
                    }
                }.disabled(model.busy).padding(14)
            } else { Label("Saved · Original preserved", systemImage: "checkmark.seal").font(.caption).foregroundStyle(.primary).padding(14) }
        }.background(.background)
    }
    private func processingDetails(_ record: DocumentMetadata) -> some View {
        InspectorSection("Extraction & Analysis", isExpanded: $extractionControlsExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                if let diagnostic = record.processingDiagnostic { Text(diagnostic.reason).font(.caption).textSelection(.enabled) }
                if let coverage = record.analysisCoverage { Text(coverage.label).font(.caption.bold()).accessibilityIdentifier("analysisCoverage") }
                if let extraction = model.extraction { ExtractionResultView(result: extraction, isActive: model.processingID == record.id, showDiagnostics: false) }
                Picker("Analysis", selection: $model.analysisMode) { ForEach(AnalysisMode.allCases, id: \.self) { Text($0.label).tag($0) } }.accessibilityIdentifier("analysisMode")
                ExtractionOptionsView(configuration: $model.extractionConfiguration, vertical: true).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Extract / Re-extract") { Task { await model.extract() } }.accessibilityIdentifier("extractInboxDocument")
                    if !model.isSaved { Button("Analyze / Reanalyze") { analyze() }.accessibilityIdentifier("analyzeInboxDocument") }
                }
                if let diagnostic = record.processingDiagnostic { Text(diagnostic.reason).font(.caption).textSelection(.enabled) }
                if let coverage = record.analysisCoverage { Text("\(coverage.status.rawValue) · \(coverage.requestCount) requests · \(coverage.durationSeconds, specifier: "%.1f")s. Coverage does not guarantee factual completeness.").font(.caption) }
            }.disabled(model.busy || record.status == .cancelled || record.status == .trashed)
        }
    }
    private var primaryReview: some View {
        VStack(alignment: .leading, spacing: 14) {
            metadataField("Descriptive filename", text: $model.draft.filename, multiline: true).accessibilityIdentifier("reviewFilename")
            Picker("Notebook", selection: $model.draft.notebookID) {
                Text("Unassigned").tag(UUID?.none)
                ForEach(model.notebooks) { Text(model.notebookLabel($0)).tag(Optional($0.id)) }
                if let id = model.draft.notebookID, !model.notebooks.contains(where: { $0.id == id }) { Text("Unresolved notebook (\(id.uuidString.prefix(8)))").tag(Optional(id)) }
            }.accessibilityIdentifier("reviewNotebook")
            Button("New Notebook…") { notebookAction = .create(assign: true) }.font(.caption).accessibilityIdentifier("newNotebookDuringReview")
            TagChipControl(tags: Binding(get: { model.draft.tags }, set: { values in model.draft.tags = values; model.draft.tagIDs = values.map(model.tagCatalog.resolve) }), catalog: model.tagCatalog)
            metadataField("Summary", text: optionalString(\.summary), multiline: true).accessibilityIdentifier("reviewSummary")
            ForEach(Array(model.draft.validationIssues.enumerated()), id: \.offset) { _, issue in Label(issue, systemImage: "exclamationmark.triangle").font(.caption) }
        }
    }
    private func savedPrimary(_ fields: FilingMetadata) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(fields.filename).font(.title3.weight(.semibold)).textSelection(.enabled).accessibilityIdentifier("savedFilename")
            if let notebook = model.notebooks.first(where: { $0.id == fields.notebookID }) { Label(model.notebookLabel(notebook), systemImage: "book.closed") }
            else { Text(fields.notebookID == nil ? "Unassigned notebook" : "Unresolved notebook") }
            if model.selected?.status != .trashed {
                Button("Move to Notebook…") {
                    if let record = model.selected { notebookAction = .move(record) }
                }.disabled(model.busy).accessibilityIdentifier("moveApprovedNotebook")
            }
            TagChipControl(tags: .constant(fields.tags), editable: false)
            Text("Summary").font(.caption.weight(.medium))
            Text(fields.summary ?? "No summary recorded.").font(.callout).textSelection(.enabled)
        }
    }
    private func savedInformation(_ fields: FilingMetadata) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let type = fields.documentType { LabeledContent("Type", value: type) }
            if let date = fields.documentDate { LabeledContent("Document date", value: WorkspacePresentation.date(date, locale: locale)) }
            if let period = fields.billingPeriod { LabeledContent("Billing period", value: WorkspacePresentation.date(.init(value: period, precision: .month), locale: locale)) }
            if let merchant = fields.merchant { LabeledContent("Organization", value: merchant) }
            if let amount = fields.amount { LabeledContent("Amount", value: "\(amount.value) \(amount.currency ?? "")") }
        }.font(.callout).textSelection(.enabled)
    }
    private var documentInformation: some View {
        VStack(alignment: .leading, spacing: 14) {
            metadataField("Document type", text: optionalString(\.documentType))
            metadataField("Organization", text: optionalString(\.merchant))
            metadataField("Document date (\(dateInputFormat))", text: Binding(get: { model.draft.documentDate?.value ?? "" }, set: { value in
                model.draft.documentDate = value.isEmpty ? nil : .init(value: value, precision: model.draft.documentDate?.precision ?? .day)
            })).help("Use the displayed ISO format. Change date precision under Additional Metadata for a month or year only.").accessibilityIdentifier("reviewDocumentDate")
            metadataField("Billing period (YYYY-MM)", text: optionalString(\.billingPeriod))
            metadataField("Amount (decimal)", text: Binding(get: { model.draft.amount?.value ?? "" }, set: { value in
                model.draft.amount = value.isEmpty ? nil : .init(value: value, currency: model.draft.amount?.currency)
            }))
        }
    }
    private var dateInputFormat: String {
        switch model.draft.documentDate?.precision ?? .day { case .year: "YYYY"; case .month: "YYYY-MM"; case .day: "YYYY-MM-DD" }
    }
    private var additionalMetadata: some View {
        VStack(alignment: .leading, spacing: 14) {
            metadataField("Title", text: optionalString(\.title)).accessibilityIdentifier("reviewTitle")
            Picker("Date precision", selection: Binding(get: { model.draft.documentDate?.precision ?? .day }, set: { value in
                if let date = model.draft.documentDate { model.draft.documentDate = .init(value: date.value, precision: value) }
            })) { ForEach(DocumentDate.Precision.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.disabled(model.draft.documentDate == nil)
            metadataField("Currency code", text: Binding(get: { model.draft.amount?.currency ?? "" }, set: { value in
                if let amount = model.draft.amount { model.draft.amount = .init(value: amount.value, currency: value.isEmpty ? nil : value.uppercased()) }
            })).disabled(model.draft.amount == nil)
        }
    }
    private func metadataField(_ title: String, text: Binding<String>, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(Color(nsColor: .labelColor))
            TextField(title, text: text, axis: multiline ? .vertical : .horizontal).lineLimit(multiline ? 3...5 : 1...1).accessibilityLabel(title)
        }
    }
    private func optionalString(_ path: WritableKeyPath<FilingMetadata, String?>) -> Binding<String> {
        Binding(get: { model.draft[keyPath: path] ?? "" }, set: { model.draft[keyPath: path] = $0.isEmpty ? nil : $0 })
    }
    @ViewBuilder private func evidence(_ record: DocumentMetadata) -> some View {
        ForEach(Array(record.evidence.enumerated()), id: \.offset) { _, item in
            VStack(alignment: .leading, spacing: 3) {
                Text("\(item.field) evidence: \(item.validation.match.rawValue), \(item.disposition.rawValue)").font(.caption.bold())
                if let warning = item.validation.warning { Text(warning).foregroundStyle(.orange).font(.caption) }
                if let excerpt = item.excerpt { Text(excerpt).font(.caption).textSelection(.enabled) }
                if item.validation.isSourceMatched {
                    if let methods = item.validation.sourceMethods { Text("Source: " + methods.map(\.rawValue).joined(separator: ", ")).font(.caption) }
                    Text("Text matched on page(s) \(item.validation.matchingPages.map(String.init).joined(separator: ", ")); this does not verify the proposed interpretation.").font(.caption).foregroundStyle(.primary)
                } else { Text("Unverified AI excerpt — compare with source PDF.").font(.caption).foregroundStyle(.orange) }
            }
        }
    }
}

private enum NotebookAction: Identifiable {
    case create(assign: Bool), rename(NotebookChoice), move(DocumentMetadata)
    var id: String { switch self { case .create: "create"; case .rename(let n): "rename-" + n.id.uuidString; case .move(let d): "move-" + d.id.uuidString } }
    var title: String { switch self { case .create: "New Notebook"; case .rename: "Rename Notebook"; case .move: "Move to Notebook" } }
}

private struct NotebookEditor: View {
    let action: NotebookAction
    @ObservedObject var model: LibraryViewModel
    let dismiss: () -> Void
    @State private var name = ""
    @State private var target: UUID?
    @State private var error: String?
    @State private var saving = false
    @FocusState private var nameFocused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(action.title).font(.headline)
            if case .move(let record) = action {
                Text(record.approved?.filename ?? record.originalFilename).lineLimit(3)
                Picker("Notebook", selection: $target) {
                    Text("Unassigned").tag(UUID?.none)
                    ForEach(model.notebooks) { Text(model.notebookLabel($0)).tag(Optional($0.id)) }
                    if let target, !model.notebooks.contains(where: { $0.id == target }) {
                        Text("Unresolved notebook — choose another destination").tag(Optional(target))
                    }
                }.disabled(saving).accessibilityIdentifier("moveNotebookPicker")
                Text("Only the notebook assignment changes. The PDF and approved filename stay unchanged.").font(.callout)
            } else {
                TextField("Notebook name", text: $name).textFieldStyle(.roundedBorder).focused($nameFocused)
                    .accessibilityIdentifier("notebookNameEntry").disabled(saving)
                Text("Display names can contain Unicode, spaces and punctuation. Notebook identity remains unchanged when renamed.").font(.callout)
            }
            if let error { Text(error).foregroundStyle(.primary).accessibilityIdentifier("notebookValidationError") }
            HStack {
                Spacer()
                Button("Cancel", action: dismiss).keyboardShortcut(.cancelAction).disabled(saving)
                Button(action.title == "Move to Notebook" ? "Move" : "Save") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).disabled(saving).accessibilityIdentifier("saveNotebookAction")
            }
        }.padding(24).frame(width: 400).fixedSize(horizontal: false, vertical: true)
            .interactiveDismissDisabled(saving)
            .onAppear {
                switch action { case .rename(let n): name = n.name; case .move(let d): target = d.approved?.notebookID; case .create: break }
                nameFocused = true
            }
    }
    private func save() async {
        saving = true; defer { saving = false }
        let success: Bool
        switch action {
        case .create(let assign):
            if let notebook = await model.createNotebook(name) {
                if assign && model.canReview { model.draft.notebookID = notebook.id; model.draftChanged() }
                success = true
            } else { success = false }
        case .rename(let notebook): success = await model.renameNotebook(notebook.id, name: name)
        case .move(let document): success = await model.moveApproved(document, to: target)
        }
        if success { dismiss() } else { error = model.errorMessage ?? "The change could not be saved. Try again." }
    }
}
