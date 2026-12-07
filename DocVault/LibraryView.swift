import SwiftUI
import PDFKit
import DocVaultCore

struct LibraryView: View {
    @ObservedObject var model: LibraryViewModel
    @State private var pickingPDF = false
    @State private var confirmingPartialAnalysis = false
    @State private var confirmingCancellation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("LOCAL TEST LIBRARY", systemImage: "externaldrive").font(.headline)
                Spacer()
                Button("Import PDF…") { pickingPDF = true }.accessibilityIdentifier("importInboxPDF").disabled(model.busy || !model.isOpen)
                Button("Cleanup Preview") { Task { await model.previewCleanup() } }.disabled(model.busy || !model.isOpen)
                Button("Show in Finder") { model.revealLibrary() }.disabled(model.rootPath.hasPrefix("Opening"))
                if model.busy { ProgressView().controlSize(.small) }
            }
            Text(model.rootPath).font(.caption).textSelection(.enabled).accessibilityIdentifier("testLibraryPath")
            Text("Isolated local storage — originals are copied; nothing is stored in iCloud.").font(.caption).foregroundStyle(.secondary)
            if let error = model.errorMessage { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            ForEach(Array(model.libraryWarnings.enumerated()), id: \.offset) { _, warning in Text(warning).foregroundStyle(.orange).font(.caption) }
            if let preview = model.cleanupPreview {
                DisclosureGroup("Cleanup preview: \(preview.candidates.count) candidates; no files deleted") {
                    Text("Audit: maintenance/cleanup-preview-\(preview.id.uuidString).json").font(.caption).textSelection(.enabled)
                    ForEach(preview.candidates, id: \.path) { item in Text("\(item.path) — \(item.bytes) bytes").font(.caption).textSelection(.enabled) }
                    ForEach(preview.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                }
            }
            HSplitView {
                List(selection: Binding(get: { model.selectedID }, set: { id in
                    guard !model.busy, let id, id != model.selectedID else { return }
                    Task { await model.select(id) }
                })) {
                    Section("Inbox") { rows(model.documents.filter { $0.status != .approved && $0.status != .cancelled }) }
                    Section("Saved Documents") { rows(model.documents.filter { $0.status == .approved }) }
                    Section("Cancelled — retained") { rows(model.documents.filter { $0.status == .cancelled }) }
                }.frame(minWidth: 210, idealWidth: 250, maxWidth: 320).disabled(model.busy).accessibilityIdentifier("persistentDocuments")
                if let record = model.selected {
                    detail(record).frame(minWidth: 430)
                } else {
                    ContentUnavailableView("Local test Inbox", systemImage: "tray", description: Text("Import a PDF to keep a recoverable copy, analyze it locally and review it before saving."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(16)
        .task { await model.open() }
        .onChange(of: model.draft) { model.draftChanged() }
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
        } message: { Text("Some pages are missing or failed. AI suggestions will be based on available text only and marked incomplete. Your review draft remains unchanged.") }
        .confirmationDialog("Cancel this import?", isPresented: $confirmingCancellation) {
            Button("Cancel Import", role: .destructive) { Task { await model.cancelSelected() } }
            Button("Keep Reviewing", role: .cancel) {}
        } message: { Text("The staged copy and metadata will be retained in Cancelled. You can restore them later. Your original will not be changed.") }
    }

    @ViewBuilder private func rows(_ records: [DocumentMetadata]) -> some View {
        ForEach(records) { record in
            VStack(alignment: .leading, spacing: 3) {
                Text(record.displayTitle).lineLimit(2)
                Text(model.processingID == record.id ? "Processing" : record.status.label).font(.caption).foregroundStyle(.secondary)
            }.tag(record.id)
        }
    }
    private func detail(_ record: DocumentMetadata) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.processingID == record.id ? ProcessingStatus.processing.label : record.status.label).font(.headline).accessibilityIdentifier("inboxProcessingStatus")
                Spacer()
                if model.savingDraft { Text("Saving draft…").font(.caption) }
            }
            Text("Original: \(record.originalFilename)").font(.caption).textSelection(.enabled)
            Picker("Analysis", selection: $model.analysisMode) {
                ForEach(AnalysisMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented).disabled(model.busy).accessibilityIdentifier("analysisMode")
            if let progress = model.analysisProgress, model.busy {
                Text(progress.plannedChunks == 0 ? "Preparing bounded analysis…" : "\(progress.mode.label): \(progress.completedChunks)/\(progress.plannedChunks) chunks; \(progress.analyzedPages)/\(progress.totalPages) pages analyzed").font(.caption)
            }
            if let coverage = record.analysisCoverage {
                Text(coverage.label).font(.caption.bold()).accessibilityIdentifier("analysisCoverage")
                Text("\(coverage.status.rawValue); \(coverage.requestCount) requests; \(coverage.durationSeconds, specifier: "%.1f") seconds; \(coverage.failedExtractionPages.count) pages unavailable. Coverage does not guarantee factual completeness.").font(.caption)
            }
            ExtractionOptionsView(configuration: $model.extractionConfiguration).disabled(model.busy || record.status == .cancelled)
            if let progress = model.extractionProgress, model.busy {
                ProgressView(value: progress.fraction)
                Text("\(progress.stage) — \(progress.completedPages)/\(progress.totalPages) pages; existing \(progress.nativePages), OCR \(progress.ocrPages)").font(.caption).accessibilityIdentifier("ocrProgress")
            }
            if model.processingID == record.id { Button("Cancel Processing") { model.cancelProcessing() }.accessibilityIdentifier("cancelExtraction") }
            if let extraction = model.extraction { ExtractionResultView(result: extraction, isActive: model.busy, showDiagnostics: false) }
            if let url = model.previewURL { ReadOnlyPDFPreview(url: url).frame(minHeight: 180, idealHeight: 240) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(record.reviewWarnings.enumerated()), id: \.offset) { _, warning in Text(warning).foregroundStyle(.orange).font(.caption) }
                    if let failure = record.failureCode { Text("Processing issue: \(failure). Retry or complete metadata manually.").foregroundStyle(.orange).font(.caption) }
                    reviewForm.disabled(!model.canReview || model.busy)
                    Text("Will save as: \(model.sanitizedFilename)").font(.caption).textSelection(.enabled)
                    evidence(record)
                    if let run = model.analysisRun {
                        DisclosureGroup("Analysis provenance and findings") {
                            Text("Source SHA-256: \(run.sourceSHA256)\nExtraction: \(run.extractionArtifact)\nProvider: \(run.provider)\nSubmitted: \(run.coverage.submittedPages.map(String.init).joined(separator: ", "))\nOmitted: \(run.coverage.omittedPages.map(String.init).joined(separator: ", "))\nUnsuccessful: \(run.coverage.unsuccessfulAnalysisPages.map(String.init).joined(separator: ", "))").font(.caption).textSelection(.enabled)
                            if let naming = run.filenameReview {
                                Text("Filename review (\(naming.status.rawValue)): \(naming.initialFilename) → \(naming.acceptedFilename ?? "retained for manual review")").font(.caption).textSelection(.enabled)
                            }
                            Text(run.comprehensiveSummary).font(.caption).textSelection(.enabled)
                            ForEach(Array(run.conflicts.enumerated()), id: \.offset) { _, conflict in Text("Conflict: \(conflict.field): \(conflict.values.joined(separator: ", ")); pages \(conflict.pages.map(String.init).joined(separator: ", "))").foregroundStyle(.orange).font(.caption) }
                            ForEach(Array(run.chunks.flatMap { $0.result?.sections ?? [] }.enumerated()), id: \.offset) { _, section in Text("\(section.title) — page \(section.page): \(section.excerpt ?? "")").font(.caption) }
                        }
                    }
                    if let extraction = model.extraction {
                        ExtractionResultView(result: extraction, isActive: model.busy, showSummary: false)
                        DisclosureGroup("Extracted text (\(extraction.pages.count) pages)") {
                            Text(extraction.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                    if model.isSaved { Text("Saved original bytes and portable JSON. Select this item after relaunch to reopen it.").font(.caption) }
                }.padding(4)
            }
            HStack {
                if record.status != .cancelled { Button("Extract / Re-extract") { Task { await model.extract() } }.accessibilityIdentifier("extractInboxDocument") }
                if record.status == .cancelled {
                    Button("Restore to Inbox") { Task { await model.restoreSelected() } }
                } else if !model.isSaved {
                    Button("Analyze / Reanalyze") {
                        if model.extraction?.hasIncompletePages == true && model.extraction?.configuration == model.extractionConfiguration { confirmingPartialAnalysis = true }
                        else { Task { await model.analyze() } }
                    }.accessibilityIdentifier("analyzeInboxDocument")
                    Button("Approve & Save") { Task { await model.approve() } }
                        .accessibilityIdentifier("approveInboxDocument").disabled(!model.draft.validationIssues.isEmpty)
                    Button("Cancel Import…") { confirmingCancellation = true }
                }
            }.disabled(model.busy)
            Text("Re-extraction preserves review edits. Original PDFs are never rewritten.").font(.caption).foregroundStyle(.secondary)
            Text(model.readiness?.message ?? "Checking local AI availability…").font(.caption).foregroundStyle(.secondary)
            if model.canReview { Text("AI is optional. Review and approve manually when unavailable. Edits are saved as a review draft; suggestions remain separate.").font(.caption).foregroundStyle(.secondary) }
        }.padding(.leading, 12)
    }
    private var reviewForm: some View {
        Form {
            TextField("Filename", text: $model.draft.filename).accessibilityIdentifier("reviewFilename")
            TextField("Title", text: optionalString(\.title)).accessibilityIdentifier("reviewTitle")
            TextField("Document type", text: optionalString(\.documentType))
            TextField("Document date", text: Binding(get: { model.draft.documentDate?.value ?? "" }, set: { value in
                model.draft.documentDate = value.isEmpty ? nil : .init(value: value, precision: model.draft.documentDate?.precision ?? .day)
            }))
            Picker("Date precision (enter date first)", selection: Binding(get: { model.draft.documentDate?.precision ?? .day }, set: { value in
                if let date = model.draft.documentDate { model.draft.documentDate = .init(value: date.value, precision: value) }
            })) { ForEach(DocumentDate.Precision.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.disabled(model.draft.documentDate == nil)
            TextField("Billing month (YYYY-MM, optional)", text: optionalString(\.billingPeriod))
            Picker("Notebook (test choices)", selection: $model.draft.notebookID) {
                Text("Unassigned").tag(UUID?.none)
                ForEach(DemoNotebooks.choices) { Text($0.name).tag(Optional($0.id)) }
            }
            TextField("Tags (comma separated)", text: Binding(get: { model.draft.tags.joined(separator: ", ") }, set: { model.draft.tags = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } }))
            TextField("Merchant / organization", text: optionalString(\.merchant))
            TextField("Amount (optional decimal)", text: Binding(get: { model.draft.amount?.value ?? "" }, set: { value in
                model.draft.amount = value.isEmpty ? nil : .init(value: value, currency: model.draft.amount?.currency)
            }))
            TextField("Currency (optional)", text: Binding(get: { model.draft.amount?.currency ?? "" }, set: { value in
                if let amount = model.draft.amount { model.draft.amount = .init(value: amount.value, currency: value.isEmpty ? nil : value.uppercased()) }
            }))
            .disabled(model.draft.amount == nil)
            TextField("Summary", text: optionalString(\.summary), axis: .vertical)
            if model.selected?.suggested != nil {
                Button("Use Latest AI Suggestions") { model.useLatestSuggestion() }
            }
            ForEach(Array(model.draft.validationIssues.enumerated()), id: \.offset) { _, issue in Text(issue).foregroundStyle(.orange).font(.caption) }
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
                    Text("Text matched on page(s) \(item.validation.matchingPages.map(String.init).joined(separator: ", ")); this does not verify the proposed interpretation.").font(.caption).foregroundStyle(.secondary)
                } else { Text("Unverified AI excerpt — compare with source PDF.").font(.caption).foregroundStyle(.orange) }
            }
        }
    }
}

struct ReadOnlyPDFPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView(); view.autoScales = true; view.displayMode = .singlePageContinuous; return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url { view.document = PDFDocument(url: url) }
    }
}
