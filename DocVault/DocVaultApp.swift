import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

@main
struct DocVaultApp: App {
    @NSApplicationDelegateAdaptor(InlineDraftTermination.self) private var inlineTermination
    @StateObject private var library = LibraryViewModel()
    @StateObject private var demonstration = LibraryViewModel(demonstration: true)
    private var diagnosticLaunch: Bool { ProcessInfo.processInfo.arguments.contains("--pdf-diagnostic") }
    var body: some Scene {
        WindowGroup {
            Group {
                if diagnosticLaunch { DiagnosticView() }
                else { LibraryView(model: ProcessInfo.processInfo.arguments.contains("--demonstration") ? demonstration : library) }
            }
            .frame(minWidth: 720, minHeight: 480)
            .modifier(WorkspaceAppearance())
        }
        .defaultSize(width: 1320, height: 860)
        .windowResizability(.contentMinSize)
        .commands { WorkspaceCommands() }
        Window("PDF Diagnostic", id: "diagnostics") {
            DiagnosticView().frame(minWidth: 640, minHeight: 480).modifier(WorkspaceAppearance())
        }.defaultSize(width: 840, height: 800)
        Window("Fictional Demonstration Library", id: "demonstration") {
            LibraryView(model: demonstration).frame(minWidth: 720, minHeight: 480).modifier(WorkspaceAppearance())
        }.defaultSize(width: 1320, height: 860).windowResizability(.contentMinSize)
        Window("ENEX Inspection", id: "enex-inspection") { ENEXInspectionWorkspace().modifier(WorkspaceAppearance()) }.defaultSize(width: 960, height: 740)
        Window("Import from Evernote", id: "evernote-migration") { ENEXMigrationWizard(library:library).modifier(WorkspaceAppearance()) }.defaultSize(width: 720, height: 560)
        Settings { WorkspaceSettings(model: ProcessInfo.processInfo.arguments.contains("--demonstration") ? demonstration : library) }
    }
}

struct WorkspaceCommands: Commands {
    @FocusedValue(\.noteAttachments) private var noteAttachments
    @FocusedValue(\.noteActions) private var noteActions
    @FocusedValue(\.libraryActions) private var libraryActions
    @ViewBuilder private func action(_ title:String) -> some View { Button(title) { libraryActions?[title]?() }.disabled(libraryActions?[title] == nil) }
    @FocusedValue(\.newNotebook) private var newNotebook
    @FocusedValue(\.newNote) private var newNote
    @FocusedValue(\.trashDocumentAction) private var trashDocumentAction
    @FocusedValue(\.nativeScan) private var nativeScan
    @FocusedValue(\.phoneCapture) private var phoneCapture
    @FocusedValue(\.preparePDF) private var preparePDF
    @FocusedValue(\.toggleMetadataInspector) private var toggleInspector
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") { newNote?() }.keyboardShortcut("n",modifiers:.command).disabled(newNote == nil)
            Button("Add Attachment…") { noteActions?.commands[.attach]?() }.disabled(noteActions?.commands[.attach] == nil)
            Button("New Notebook…") { newNotebook?() }.keyboardShortcut("n",modifiers:[.command,.shift]).disabled(newNotebook == nil)
            Divider()
            action("Import PDF…")
            action("Import from Evernote…")
        }
        CommandMenu("Format") {
            Button("Bold") { noteActions?.commands[.bold]?() }.keyboardShortcut("b",modifiers:.command).disabled(noteActions?.commands[.bold] == nil)
            Button("Italic") { noteActions?.commands[.italic]?() }.keyboardShortcut("i",modifiers:.command).disabled(noteActions?.commands[.italic] == nil)
            Button("Underline") { noteActions?.commands[.underline]?() }.keyboardShortcut("u",modifiers:.command).disabled(noteActions?.commands[.underline] == nil)
        }
        CommandMenu("Note") { NoteAttachmentsMenu(actions:noteAttachments ?? NoteAttachmentActions());Divider();NoteActionMenu(actions:noteActions ?? NoteActions()) }
        CommandGroup(after:.textEditing) {
            Button("Edit Note Tags…") { noteActions?.commands[.tags]?() }.disabled(noteActions?.commands[.tags] == nil)
            Button("Move to Trash…",role:.destructive) { trashDocumentAction?() }.keyboardShortcut(.delete,modifiers:.command).disabled(trashDocumentAction == nil)
        }
        CommandGroup(after: .sidebar) {
            Menu("Note View") {
                ForEach([NoteCommand.formattedView,.plainView,.originalView,.formattingCoverage],id:\.self) { command in
                    Button(command.rawValue) { noteActions?.commands[command]?() }.disabled(noteActions?.commands[command] == nil)
                }
            }
            Divider()

            action("Toggle Navigation Sidebar")
            action("Expand / Restore Note")
            Button("Toggle Metadata Inspector") { toggleInspector?() }
                .keyboardShortcut("i", modifiers: [.command, .option]).disabled(toggleInspector == nil)
        }
        CommandMenu("Capture") {
            action("iPhone / iPad Capture…")
            action("Scan from Scanner…")
            action("Prepare / Merge PDFs…")
        }
        CommandGroup(after:.saveItem) {
            Button("Save Note") { noteActions?.commands[.saveNote]?() }.keyboardShortcut("s",modifiers:.command).disabled(noteActions?.commands[.saveNote] == nil)
            Button("Focus Note Text") { noteActions?.commands[.editNote]?() }.keyboardShortcut("e",modifiers:.command).disabled(noteActions?.commands[.editNote] == nil)
        }
        CommandMenu("Tools") {
            action("Background OCR…")
            action("Rebuild Search Index")
            action("PDF Diagnostic…")
            action("Inspect ENEX Files…")
            action("Cleanup Preview…")
            action("Show Library in Finder")
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-window-validation"),
           let id = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: id) != nil {
            CommandMenu("UI Test Window") {
                Button("Standard Workspace") { resizeTestWindow(width: 1320, height: 860) }
                Button("Compact Workspace") { resizeTestWindow(width: 940, height: 680) }
                Button("Review Workspace") { resizeTestWindow(width: 1100, height: 740) }
                Button("Large Workspace") { resizeTestWindow(width: 1600, height: 1000) }
            }
        }
        #endif
        CommandMenu("Developer Tools") {
            Button("Fictional Demonstration Library…") { openWindow(id: "demonstration") }
        }
    }
}

#if DEBUG
@MainActor private func resizeTestWindow(width: CGFloat, height: CGFloat) {
    guard let window = NSApp.mainWindow ?? NSApp.keyWindow else { return }
    let available = window.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 860)
    let size = NSSize(width: min(width, available.width), height: min(height, available.height))
    var frame = window.frame
    frame.origin.y = min(max(frame.maxY - size.height, available.minY), available.maxY - size.height)
    frame.origin.x = min(max(frame.minX, available.minX), available.maxX - size.width)
    frame.size = size
    window.setFrame(frame, display: true)
}
#endif


struct DiagnosticView: View {
    @State private var readiness: ModelReadiness?
    @State private var report: DiagnosticReport?
    @State private var running = false
    @State private var filename = ""
    @State private var documentType = ""
    @State private var billingPeriod = ""
    @State private var notebook = ""
    @State private var tags = ""
    @State private var summary = ""
    @State private var evidence = ""
    @State private var showPDFPicker = false
    @State private var pdf: ExtractedPDF?
    @State private var extractionConfiguration = ExtractionConfiguration()
    @State private var extractionProgress: ExtractionProgress?
    @State private var extractionCancellation: ExtractionCancellation?
    @State private var sourceURL: URL?
    @State private var isExtracting = false
    @State private var confirmPartialAnalysis = false
    @State private var analysisMode: AnalysisMode = .quick
    @State private var analysisRun: AnalysisRun?
    @State private var analysisProgress: AnalysisProgress?
    @State private var analysisTask: Task<Void, Never>?
    @State private var analysisIncomplete = false
    @State private var sourceLabel = "Fictional source bill"
    @State private var extractionMessage = ""
    @State private var pdfSelected = false
    private let provider = AppleLocalAIProvider()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("DocVault").font(.largeTitle.bold())
                Text("Local AI proof of concept").font(.title2)
                Label("Read-only local analysis • No documents are filed", systemImage: "lock.shield")
                    .foregroundStyle(.secondary)
                GroupBox("On-device model") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(readiness?.message ?? "Checking availability…")
                            .accessibilityIdentifier("modelStatus")
                        HStack {
                            Button("Refresh Availability") {
                                Task { readiness = await provider.readiness() }
                            }.disabled(running)
                            Button("Run Synthetic AI Test") { runTest() }
                                .help("Fixed factory baseline diagnostic. Saved instructions apply to selected PDF and library analysis.")
                                .accessibilityIdentifier("runSyntheticTest")
                                .disabled(running || readiness?.isAvailable != true)
                            Button("Choose PDF…") { showPDFPicker = true }
                                .accessibilityIdentifier("choosePDF").disabled(running)
                            if running { ProgressView().controlSize(.small); Text("Generating locally…") }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
                Picker("Analysis", selection: $analysisMode) {
                    ForEach(AnalysisMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).disabled(running)
                if let progress = analysisProgress, running {
                    Text(progress.plannedChunks == 0 ? "Preparing bounded analysis…" : "\(progress.mode.label): \(progress.completedChunks)/\(progress.plannedChunks) chunks complete").font(.caption)
                    Button("Cancel Analysis") { extractionCancellation?.cancel(); analysisTask?.cancel() }
                }
                if let run = analysisRun {
                    Text(run.coverage.label).font(.caption.bold())
                    Text("\(run.status.rawValue); omitted pages: \(run.coverage.omittedPages.map(String.init).joined(separator: ", ")); failed extraction: \(run.coverage.failedExtractionPages.map(String.init).joined(separator: ", "))").font(.caption)
                    DisclosureGroup("Analysis details") {
                        if let filing = run.filing { Text("Proposed filename: \(filing.filename)\nTitle: \(filing.title ?? "")\nType: \(filing.documentType ?? "")").font(.caption).textSelection(.enabled) }
                        Text(run.comprehensiveSummary).font(.caption).textSelection(.enabled)
                    }
                }
                ExtractionOptionsView(configuration: $extractionConfiguration).disabled(running)
                if isExtracting {
                    if let progress = extractionProgress {
                        ProgressView(value: progress.fraction)
                        Text("\(progress.stage) — \(progress.completedPages)/\(progress.totalPages) pages").font(.caption)
                    }
                    Button("Cancel Extraction") { extractionCancellation?.cancel() }.accessibilityIdentifier("cancelDiagnosticExtraction")
                }
                if pdfSelected {
                    Text(sourceLabel).font(.headline)
                    Text(extractionMessage).accessibilityIdentifier("pdfExtractionStatus")
                    HStack {
                    Button("Re-extract Selected PDF") { if let sourceURL { performExtraction(sourceURL, preserveReview: true) } }
                        .disabled(running || sourceURL == nil)
                    Button("Analyze Selected PDF") {
                        if pdf?.hasIncompletePages == true { confirmPartialAnalysis = true }
                        else { runTest(usePDF: true) }
                    }
                        .accessibilityIdentifier("analyzePDF")
                        .disabled(running || readiness?.isAvailable != true || pdf?.hasUsableText != true || pdf?.configuration != extractionConfiguration)
                    }
                    if let pdf { ExtractionResultView(result: pdf, isActive: isExtracting) }
                    if pdf != nil && pdf?.configuration != extractionConfiguration { Text("Options changed. Re-extract before analyzing.").font(.caption).foregroundStyle(.orange) }
                    Text("Reanalysis preserves edited fields; fresh results remain in analysis details. Use the library workspace for persistent review.").font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup(pdfSelected ? "Extracted PDF text" : "Fictional source bill") {
                    Text(pdfSelected ? (pdf?.text ?? "No text loaded.") : SyntheticBill.text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                if let report {
                    if analysisIncomplete { Text("AI analysis used incomplete extraction. Review missing pages in the original PDF.").foregroundStyle(.orange) }
                    Text(report.outcome).textSelection(.enabled)
                    if let seconds = report.durationSeconds {
                        Text("Generation and validation: \(seconds, specifier: "%.2f") seconds").foregroundStyle(.secondary)
                    }
                    if report.suggestion == nil {
                        ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                            Text(issue).foregroundStyle(.orange)
                        }
                    }
                    if report.suggestion != nil {
                        GroupBox("Editable diagnostic suggestions — not approved or saved") {
                            Form {
                                TextField("Filename", text: $filename)
                                TextField("Document type", text: $documentType)
                                TextField("Billing period (YYYY-MM)", text: $billingPeriod)
                                TextField("Notebook", text: $notebook)
                                TextField("Tags (comma separated)", text: $tags)
                                TextField("Summary", text: $summary, axis: .vertical)
                                TextField("Billing-period source excerpt", text: $evidence, axis: .vertical)
                            }.padding(8)
                        }
                        Text("Evidence is checked for verbatim presence, not factual correctness. Compare the excerpt with the source pages.")
                            .font(.caption).foregroundStyle(.secondary)
                        let issues = editedIssues
                        if issues.isEmpty { Label("Current fields pass the diagnostic checks", systemImage: "checkmark.circle") }
                        else { ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in Text(issue).foregroundStyle(.orange) } }
                    }
                }
                Text("You can extract and inspect text when AI is unavailable. Manual filing is available in the library workspace.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
        .fileImporter(isPresented: $showPDFPicker, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): loadPDF(url)
            case .failure:
                // Cancellation leaves the current selection and report intact.
                break
            }
        }
        .confirmationDialog("Analyze incomplete extraction?", isPresented: $confirmPartialAnalysis) {
            Button("Analyze Available Text") { runTest(usePDF: true) }
            Button("Keep Reviewing", role: .cancel) {}
        } message: { Text("AI will use available pages only. Missing or failed pages remain explicitly marked.") }
        .task { readiness = await provider.readiness() }
    }

    private var editedIssues: [String] {
        let suggestion = MetadataSuggestion(filename: filename, documentType: documentType,
            billingPeriod: billingPeriod.isEmpty ? nil : billingPeriod, notebook: notebook,
            tags: tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) },
            summary: summary, billingPeriodEvidence: evidence.isEmpty ? nil : evidence)
        return pdfSelected
            ? suggestion.validationIssues(source: pdf?.text ?? "", allowedNotebooks: SyntheticBill.allowedNotebooks)
            : SyntheticBill.evaluationIssues(suggestion)
    }

    private func loadPDF(_ url: URL) { performExtraction(url, preserveReview: false) }
    private func performExtraction(_ url: URL, preserveReview: Bool) {
        if !preserveReview {
            report = nil; analysisIncomplete = false; analysisRun = nil; analysisProgress = nil
            filename = ""; documentType = ""; billingPeriod = ""; notebook = ""; tags = ""; summary = ""; evidence = ""
        }
        pdf = nil; sourceURL = url; pdfSelected = true; sourceLabel = url.lastPathComponent
        extractionMessage = "Extracting PDF text…"; running = true; isExtracting = true; extractionProgress = nil
        let cancellation = ExtractionCancellation(); extractionCancellation = cancellation
        let configuration = extractionConfiguration
        Task {
            do {
                let extracted = try await PDFTextExtractor.extract(from: url, configuration: configuration, cancellation: cancellation,
                    progress: { progress in Task { @MainActor in extractionProgress = progress } })
                pdf = extracted
                extractionMessage = "\(extracted.pages.count) page(s), \(extracted.text.count) characters. Demo notebook choices are used; nothing is filed. "
            } catch let error as PDFExtractionError { extractionMessage = error.localizedDescription }
            catch { extractionMessage = "Could not extract this PDF. Original bytes were not written; try another mode or review manually." }
            running = false; isExtracting = false; extractionCancellation = nil
        }
    }

    private func runTest(usePDF: Bool = false) {
        running = true
        report = nil
        analysisTask = Task {
            let result: DiagnosticReport
            if usePDF, let pdf {
                analysisIncomplete = pdf.hasIncompletePages
                let cancellation = ExtractionCancellation(); extractionCancellation = cancellation
                do {
                    let pinnedInstructions = try await AIConfigurationStore.shared.snapshot()
                    let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: pdf, documentID: UUID(),
                        sourceSHA256: pdf.sourceSHA256 ?? "diagnostic", extractionArtifact: "read-only diagnostic extraction", extractionSHA256: "in-memory",
                        mode: analysisMode, instructions: pinnedInstructions, cancellation: cancellation, progress: { value in Task { @MainActor in analysisProgress = value } })
                    analysisRun = run
                    let filing = run.filing
                    let suggestion = filing.map { MetadataSuggestion(filename: $0.filename, documentType: $0.documentType ?? "", billingPeriod: $0.billingPeriod,
                        notebook: DemoNotebooks.choices.first { $0.id == filing?.notebookID }?.name ?? "", tags: $0.tags, summary: $0.summary ?? "",
                        billingPeriodEvidence: run.chunks.flatMap { $0.result?.findings ?? [] }.first { $0.field == "billingPeriod" }?.excerpt) }
                    result = DiagnosticReport(readiness: await provider.readiness(), suggestion: suggestion, issues: run.warnings + run.chunks.compactMap(\.warning),
                        durationSeconds: run.durationSeconds, outcome: run.coverage.label)
                } catch { result = DiagnosticReport(readiness: await provider.readiness(), issues: ["Bounded analysis could not complete. Retry or use manual filing."], outcome: "Analysis interrupted") }
                extractionCancellation = nil
            } else {
                pdfSelected = false
                analysisIncomplete = false
                pdf = nil
                sourceLabel = "Fictional source bill"
                result = await provider.runSyntheticDiagnostic()
            }
            readiness = result.readiness
            if let s = result.suggestion, filename.isEmpty {
                filename = s.filename; documentType = s.documentType
                billingPeriod = s.billingPeriod ?? ""; notebook = s.notebook
                tags = s.tags.joined(separator: ", "); summary = s.summary
                evidence = s.billingPeriodEvidence ?? ""
            }
            report = result
            running = false
        }
    }
}

@MainActor final class InlineDraftTermination:NSObject,NSApplicationDelegate {
    static let shared=InlineDraftTerminationRegistry()
    func application(_ sender:NSApplication,open urls:[URL]) { PrintCapture.receive(urls) }

    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        let flushes=Array(Self.shared.flushes.values)
        guard !flushes.isEmpty else { return .terminateNow }
        Task {
            var success=true
            for flush in flushes { if !(await flush()) { success=false } }
            sender.reply(toApplicationShouldTerminate:success)
        }
        return .terminateLater
    }
}
@MainActor final class InlineDraftTerminationRegistry {
    var flushes:[UUID:@MainActor () async -> Bool]=[:]
}
