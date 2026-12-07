import SwiftUI
import PDFKit
import DocVaultCore

struct LibraryView: View {
    @ObservedObject var model: LibraryViewModel
    @Environment(\.openWindow) private var openWindow
    @State private var destination = "all"
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var query = ""
    @State private var records: [DocumentMetadata] = []
    @State private var displayedDestination = "all"
    @AppStorage("workspace.sort", store: WorkspacePreferences.store) private var sort = "import"
    @AppStorage("workspace.inspector", store: WorkspacePreferences.store) private var inspectorVisible = true
    @State private var pickingPDF = false
    @State private var confirmingPartialAnalysis = false
    @State private var confirmingCancellation = false
    @State private var showingCleanup = false
    @State private var extractionControlsExpanded = false
    @State private var workspaceWidth: CGFloat = 1320
    @State private var compactInspector = false

    private var destinations: [(String, String, String)] {
        [("inbox", "Inbox", "tray"), ("all", "All Documents", "doc.on.doc"),
         ("review", "Needs Review", "checkmark.bubble"), ("saved", "Saved", "checkmark.seal"),
         ("cancelled", "Cancelled — Retained", "archivebox")]
    }
    private func matches(_ record: DocumentMetadata, destination: String) -> Bool {
        switch destination {
        case "inbox": record.status != .approved && record.status != .cancelled
        case "all": record.status != .cancelled
        case "review": [.awaitingReview, .failed].contains(record.status)
        case "saved": record.status == .approved
        case "cancelled": record.status == .cancelled
        default: record.status != .cancelled && fields(record).notebookID?.uuidString == destination
        }
    }
    private func fields(_ record: DocumentMetadata) -> FilingMetadata { record.approved ?? record.editableFields }
    private var destinationTitle: String { destinations.first { $0.0 == destination }?.1 ?? model.notebooks.first { $0.id.uuidString == destination }?.name ?? "Documents" }
    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: $destination) {
                Section("Library") {
                    ForEach(destinations, id: \.0) { item in
                        Label { HStack { Text(item.1).lineLimit(2).fixedSize(horizontal: false, vertical: true); Spacer(); Text(model.documents.count { matches($0, destination: item.0) }, format: .number).foregroundStyle(.primary).monospacedDigit() } } icon: { Image(systemName: item.2) }
                            .tag(item.0).accessibilityIdentifier("sidebar-\(item.0)")
                    }
                }
                Section("Notebooks") {
                    ForEach(model.notebooks) { notebook in
                        Label(notebook.name, systemImage: "book.closed").tag(notebook.id.uuidString)
                    }
                }
            }
            .listStyle(.sidebar).navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
            .safeAreaInset(edge: .bottom) {
                Label(model.demonstration ? "Fictional Demonstration" : "Local Test Library", systemImage: "externaldrive")
                    .font(.caption).foregroundStyle(.primary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
        } content: {
            VStack(spacing: 0) {
                HStack {
                    Text(destinationTitle).font(.headline)
                    Spacer()
                    Menu { Picker("Sort documents", selection: $sort) {
                        Text("Import date · Newest first").tag("import")
                        Text("Document date · Newest first").tag("date")
                        Text("Name · A to Z").tag("name")
                    } } label: { Image(systemName: "arrow.up.arrow.down") }
                        .menuStyle(.borderlessButton).fixedSize().help("Sort documents").accessibilityLabel("Sort documents")
                }.padding(.horizontal, 14).padding(.vertical, 12)
                TextField("Filter filenames and titles", text: $query).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Filter filenames and titles").accessibilityIdentifier("metadataFilter").padding(.horizontal, 12).padding(.bottom, 10)
                List(selection: Binding(get: { model.selectedID }, set: { id in
                    guard let id, id != model.selectedID, !model.busy || model.processingID != nil else { return }
                    Task { await model.select(id) }
                })) {
                    ForEach(records) { record in
                        DocumentRow(record: record, notebook: model.notebooks.first { $0.id == fields(record).notebookID }?.name ?? (fields(record).notebookID == nil ? nil : "Unresolved notebook"),
                                    processing: model.processingID == record.id, model: model).tag(record.id)
                    }
                }.listStyle(.inset).accessibilityLabel("Documents").accessibilityIdentifier("persistentDocuments")
                if records.isEmpty { Text(query.isEmpty ? "No documents here" : "No matching filenames or titles").foregroundStyle(.primary).font(.callout).padding() }
                Text("\(records.count) documents").font(.caption).foregroundStyle(.primary).padding(8)
            }.navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
        } detail: {
            VStack(spacing: 0) {
                if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout).padding(10).textSelection(.enabled) }
                if !model.libraryWarnings.isEmpty {
                    DisclosureGroup("Library warnings (\(model.libraryWarnings.count))") { ForEach(model.libraryWarnings, id: \.self) { Text($0).font(.caption).textSelection(.enabled) } }.padding(10)
                }
                if model.busy { processingBanner }
                if let record = model.selected {
                    PDFWorkspace(url: model.previewURL).frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
                        .inspector(isPresented: Binding(get: { inspectorVisible && workspaceWidth >= 1120 }, set: { if workspaceWidth >= 1120 { inspectorVisible = $0 } })) {
                            inspector(record).inspectorColumnWidth(min: 280, ideal: 320, max: 420)
                        }
                } else {
                    ContentUnavailableView("Select a document", systemImage: "doc.text.viewfinder", description: Text("Import a PDF, analyze it on-device, and review before saving."))
                }
            }
            .navigationTitle(model.demonstration ? "DocVault · Demonstration" : "DocVault · Local Test Library")
        }
        .focusedSceneValue(\.toggleMetadataInspector, { toggleInspector() })
        .navigationTitle("DocVault")
        .navigationSubtitle(model.demonstration ? "Fictional Demonstration · Local Test Library" : "Local Test Library")
        .background(SplitPersistence(name: "DocVault.workspace"))
        .background(WindowSizeObserver(width: $workspaceWidth, preferenceKey: model.demonstration ? "workspace.demoWindowSize" : "workspace.windowSize"))
        .sheet(isPresented: $compactInspector) {
            if let record = model.selected {
                VStack(spacing: 0) {
                    HStack { Spacer(); Button("Done") { compactInspector = false }.keyboardShortcut(.cancelAction) }.padding(12)
                    inspector(record)
                }.frame(width: 380, height: 600)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { pickingPDF = true } label: { Label("Import PDF", systemImage: "square.and.arrow.down") }
                    .help("Import a PDF into the local test library").accessibilityIdentifier("importInboxPDF").disabled(model.busy || !model.isOpen)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Quick Analysis") { model.analysisMode = .quick; analyze() }
                    Button("Deep Analysis") { model.analysisMode = .deep; analyze() }
                } label: { Label("Analyze", systemImage: "sparkles") }.help("Analyze the selected PDF on-device").accessibilityIdentifier("analyzeDocumentMenu")
                    .disabled(model.busy || model.selected == nil || model.isSaved || model.selected?.status == .cancelled)
            }
            if model.processingID != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { model.cancelProcessing() } label: { Label("Cancel Processing", systemImage: "xmark.circle") }
                        .help("Cancel processing and retain completed work").disabled(model.cancellationRequested)
                        .accessibilityIdentifier("cancelProcessingToolbar")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { toggleInspector() } label: { Label("Metadata Inspector", systemImage: "sidebar.right") }
                    .help("Show or hide metadata inspector (⌥⌘I)")
                    .accessibilityIdentifier("toggleInspector").disabled(model.selected == nil)
            }
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Button("PDF Diagnostic…") { openWindow(id: "diagnostics") }
                    Button("Cleanup Preview…") { Task { await model.previewCleanup(); showingCleanup = true } }.disabled(model.busy)
                    Button("Show Library in Finder") { model.revealLibrary() }.disabled(!model.isOpen)
                } label: { Label("Library Tools", systemImage: "ellipsis.circle") }.help("Library tools and diagnostics")
            }
        }
        .task { await model.open() }
        .onChange(of: model.draft) { model.draftChanged() }
        .onChange(of: destination) { query = ""; records = [] }
        .task(id: DocumentListQuery(version: model.snapshotVersion, destination: destination, filter: query, sort: sort)) {
            let snapshot = model.documents
            let destination = self.destination, query = self.query, sort = self.sort
            let worker = Task.detached(priority: .userInitiated) {
                DocumentListProjection.records(snapshot, destination: destination, query: query, sort: sort)
            }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            records = result
            if displayedDestination != destination {
                displayedDestination = destination
                if !result.contains(where: { $0.id == model.selectedID }) { await model.select(result.first?.id) }
            }
        }
        .fileImporter(isPresented: $pickingPDF, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { Task { await model.importPDF(url) } }
        }
        .alert("Identical document found", isPresented: $model.showDuplicateChoice) {
            Button("Keep Separate Copy") { Task { await model.retainDuplicate() } }
            Button("Cancel Import", role: .cancel) { model.cancelDuplicate() }
        } message: { Text(model.duplicateDescription) }
        .confirmationDialog("Analyze incomplete extraction?", isPresented: $confirmingPartialAnalysis) {
            Button("Analyze Available Text") { Task { await model.analyze(allowPartialAnalysis: true) } }
            Button("Keep Reviewing", role: .cancel) {}
        } message: { Text("AI will use available text only. Missing pages remain marked; your review draft is preserved.") }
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
    private func toggleInspector() {
        if workspaceWidth < 1120 { compactInspector.toggle() } else { inspectorVisible.toggle() }
    }
    private func analyze() {
        if model.extraction?.hasIncompletePages == true && model.extraction?.configuration == model.extractionConfiguration { confirmingPartialAnalysis = true }
        else { Task { await model.analyze() } }
    }
    private var processingBanner: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 3) {
                if model.cancellationRequested { Text("Cancelling… completed work is being retained.") }
                else if let progress = model.analysisProgress {
                    Text(progress.isRefiningFilename ? "Refining descriptive filename…" : progress.plannedChunks == 0 ? "Preparing bounded analysis…" : "\(progress.mode.label) · \(progress.completedChunks)/\(progress.plannedChunks) chunks · \(progress.analyzedPages)/\(progress.totalPages) pages")
                } else if let progress = model.extractionProgress {
                    Text("\(progress.stage) · \(progress.completedPages)/\(progress.totalPages) pages").accessibilityIdentifier("ocrProgress")
                } else { Text(model.processingID == nil ? "Opening local library…" : "Preparing document processing…") }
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
                VStack(alignment: .leading, spacing: 20) {
                    processingDetails(record)
                    if model.isSaved { savedMetadata(record.approved ?? record.editableFields) }
                    else { reviewForm.disabled(!model.canReview) }
                    if model.savingDraft { Text("Saving draft…").font(.caption).foregroundStyle(.primary) }
                    if model.canReview { Text("Will save as: \(model.sanitizedFilename)").font(.caption).foregroundStyle(.primary).textSelection(.enabled) }
                    if !record.reviewWarnings.isEmpty || record.failureCode != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Warnings", systemImage: "exclamationmark.triangle").font(.headline)
                            ForEach(record.reviewWarnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                            if let failure = record.failureCode { Text("\(failure). Retry or file manually.").font(.caption).foregroundStyle(.orange) }
                        }
                    }
                    if !record.evidence.isEmpty { InspectorSection("Supporting Evidence") { evidence(record) } }
                    InspectorSection("Provenance & Diagnostics") {
                        Text("Original: \(record.originalFilename)\nSHA-256: \(record.sha256)").font(.caption).textSelection(.enabled)
                        if let run = model.analysisRun {
                            Text("Provider: \(run.provider)\nExtraction: \(run.extractionArtifact)\nSubmitted pages: \(run.coverage.submittedPages.map(String.init).joined(separator: ", "))\nOmitted: \(run.coverage.omittedPages.map(String.init).joined(separator: ", "))\nUnsuccessful: \(run.coverage.unsuccessfulAnalysisPages.map(String.init).joined(separator: ", "))").font(.caption).textSelection(.enabled)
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
            if record.status == .cancelled {
                Button("Restore to Inbox") { Task { await model.restoreSelected() } }.disabled(model.busy).padding(14)
            } else if !model.isSaved {
                VStack(spacing: 10) {
                    if record.suggested != nil { Button("Use Latest AI Suggestions") { model.useLatestSuggestion() }.disabled(model.busy) }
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
        VStack(alignment: .leading, spacing: 10) {
            if let coverage = record.analysisCoverage { Text(coverage.label).font(.caption.bold()).accessibilityIdentifier("analysisCoverage") }
            if let extraction = model.extraction { ExtractionResultView(result: extraction, isActive: model.processingID == record.id, showDiagnostics: false) }
            InspectorSection("Extraction & Analysis", isExpanded: $extractionControlsExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Analysis", selection: $model.analysisMode) { ForEach(AnalysisMode.allCases, id: \.self) { Text($0.label).tag($0) } }
                        .accessibilityIdentifier("analysisMode")
                    ExtractionOptionsView(configuration: $model.extractionConfiguration, vertical: true).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Extract / Re-extract") { Task { await model.extract() } }.accessibilityIdentifier("extractInboxDocument")
                        if !model.isSaved { Button("Analyze / Reanalyze") { analyze() }.accessibilityIdentifier("analyzeInboxDocument") }
                    }
                    if let coverage = record.analysisCoverage { Text("\(coverage.status.rawValue) · \(coverage.requestCount) requests · \(coverage.durationSeconds, specifier: "%.1f")s. Coverage does not guarantee factual completeness.").font(.caption).foregroundStyle(.primary) }
                }.disabled(model.busy || record.status == .cancelled)
            }
        }
    }
    private func savedMetadata(_ fields: FilingMetadata) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(fields.filename).font(.title3.weight(.semibold)).textSelection(.enabled).accessibilityIdentifier("savedFilename")
            if let title = fields.title, title.localizedStandardCompare((fields.filename as NSString).deletingPathExtension) != .orderedSame { Text(title).foregroundStyle(.primary).textSelection(.enabled) }
            if let name = model.notebooks.first(where: { $0.id == fields.notebookID })?.name { Label(name, systemImage: "book.closed").font(.callout) }
            else if let id = fields.notebookID { Label("Unresolved notebook (\(id.uuidString.prefix(8)))", systemImage: "book.closed").font(.callout) }
            if !fields.tags.isEmpty { tagChips(fields.tags) }
            if let type = fields.documentType { LabeledContent("Type", value: type) }
            if let date = fields.documentDate { LabeledContent("Document date", value: date.value) }
            if let period = fields.billingPeriod { LabeledContent("Billing period", value: period) }
            if let merchant = fields.merchant { LabeledContent("Organization", value: merchant) }
            if let amount = fields.amount { LabeledContent("Amount", value: "\(amount.value) \(amount.currency ?? "")") }
            if let summary = fields.summary { Text("Summary").font(.headline); Text(summary).font(.callout).textSelection(.enabled) }
        }.font(.callout)
    }
    private func tagChips(_ tags: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                Text(tag).font(.caption).lineLimit(2).padding(.horizontal, 9).padding(.vertical, 5).background(.quaternary, in: Capsule())
            }
        }.accessibilityElement(children: .combine).accessibilityLabel("Tags: " + tags.joined(separator: ", "))
    }
    private var reviewForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            metadataField("Filename", text: $model.draft.filename, multiline: true).accessibilityIdentifier("reviewFilename")
            metadataField("Title", text: optionalString(\.title)).accessibilityIdentifier("reviewTitle")
            metadataField("Document type", text: optionalString(\.documentType))
            metadataField("Document date", text: Binding(get: { model.draft.documentDate?.value ?? "" }, set: { value in
                model.draft.documentDate = value.isEmpty ? nil : .init(value: value, precision: model.draft.documentDate?.precision ?? .day)
            }))
            Picker("Date precision", selection: Binding(get: { model.draft.documentDate?.precision ?? .day }, set: { value in
                if let date = model.draft.documentDate { model.draft.documentDate = .init(value: date.value, precision: value) }
            })) { ForEach(DocumentDate.Precision.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.disabled(model.draft.documentDate == nil)
            metadataField("Billing month (YYYY-MM, optional)", text: optionalString(\.billingPeriod))
            Picker("Notebook", selection: $model.draft.notebookID) {
                Text("Unassigned").tag(UUID?.none)
                ForEach(model.notebooks) { Text($0.name).tag(Optional($0.id)) }
                if let id = model.draft.notebookID, !model.notebooks.contains(where: { $0.id == id }) {
                    Text("Unresolved notebook (\(id.uuidString.prefix(8)))").tag(Optional(id))
                }
            }
            if !model.draft.tags.isEmpty { tagChips(model.draft.tags.filter { !$0.isEmpty }) }
            metadataField("Tags (comma separated)", text: Binding(get: { model.draft.tags.joined(separator: ", ") }, set: { model.draft.tags = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
            metadataField("Merchant / organization", text: optionalString(\.merchant))
            metadataField("Amount (optional decimal)", text: Binding(get: { model.draft.amount?.value ?? "" }, set: { value in
                model.draft.amount = value.isEmpty ? nil : .init(value: value, currency: model.draft.amount?.currency)
            }))
            metadataField("Currency (optional)", text: Binding(get: { model.draft.amount?.currency ?? "" }, set: { value in
                if let amount = model.draft.amount { model.draft.amount = .init(value: amount.value, currency: value.isEmpty ? nil : value.uppercased()) }
            }))
            .disabled(model.draft.amount == nil)
            metadataField("Summary", text: optionalString(\.summary), multiline: true)
            ForEach(Array(model.draft.validationIssues.enumerated()), id: \.offset) { _, issue in Text(issue).foregroundStyle(.orange).font(.caption) }
        }
    }
    private func metadataField(_ title: String, text: Binding<String>, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.primary)
            TextField(title, text: text, axis: multiline ? .vertical : .horizontal).accessibilityLabel(title)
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
