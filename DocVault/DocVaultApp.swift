import SwiftUI
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

@main
struct DocVaultApp: App {
    @StateObject private var library = LibraryViewModel()
    @State private var selectedTab = ProcessInfo.processInfo.arguments.contains("--pdf-diagnostic") ? 1 : 0
    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                LibraryView(model: library).tabItem { Label("Test Library", systemImage: "tray") }.tag(0)
                DiagnosticView().tabItem { Label("PDF Diagnostic", systemImage: "doc.text.magnifyingglass") }.tag(1)
            }
            .frame(minWidth: 920, minHeight: 760)
        }
    }
}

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
                                .accessibilityIdentifier("runSyntheticTest")
                                .disabled(running || readiness?.isAvailable != true)
                            Button("Choose PDF…") { showPDFPicker = true }
                                .accessibilityIdentifier("choosePDF").disabled(running)
                            if running { ProgressView().controlSize(.small); Text("Generating locally…") }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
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
                    Text("Re-extraction preserves edited suggestions. Analyze requests fresh suggestions.").font(.caption).foregroundStyle(.secondary)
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
                Text("You can extract and inspect text when AI is unavailable. Manual filing is available in the Test Library tab.")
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
        if !preserveReview { report = nil; analysisIncomplete = false }
        pdf = nil; sourceURL = url; pdfSelected = true; sourceLabel = url.lastPathComponent
        extractionMessage = "Extracting PDF text…"; running = true; isExtracting = true; extractionProgress = nil
        let cancellation = ExtractionCancellation(); extractionCancellation = cancellation
        let configuration = extractionConfiguration
        Task {
            do {
                let extracted = try await PDFTextExtractor.extract(from: url, configuration: configuration, cancellation: cancellation,
                    progress: { progress in Task { @MainActor in extractionProgress = progress } })
                pdf = extracted
                let input = DocumentAnalysisInput(text: extracted.text, allowedNotebooks: SyntheticBill.allowedNotebooks)
                extractionMessage = "\(extracted.pages.count) page(s), \(extracted.text.count) characters. Demo notebook choices are used; nothing is filed. " + input.validationIssues.joined(separator: " ")
            } catch let error as PDFExtractionError { extractionMessage = error.localizedDescription }
            catch { extractionMessage = "Could not extract this PDF. Original bytes were not written; try another mode or review manually." }
            running = false; isExtracting = false; extractionCancellation = nil
        }
    }

    private func runTest(usePDF: Bool = false) {
        running = true
        report = nil
        Task {
            let result: DiagnosticReport
            if usePDF, let pdf {
                analysisIncomplete = pdf.hasIncompletePages
                result = await provider.analyze(.init(text: pdf.text, allowedNotebooks: SyntheticBill.allowedNotebooks))
            } else {
                pdfSelected = false
                analysisIncomplete = false
                pdf = nil
                sourceLabel = "Fictional source bill"
                result = await provider.runSyntheticDiagnostic()
            }
            readiness = result.readiness
            if let s = result.suggestion {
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
