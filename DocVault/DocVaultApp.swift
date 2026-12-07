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
                if pdfSelected {
                    Text(sourceLabel).font(.headline)
                    Text(extractionMessage).accessibilityIdentifier("pdfExtractionStatus")
                    Button("Analyze Selected PDF") { runTest(usePDF: true) }
                        .accessibilityIdentifier("analyzePDF")
                        .disabled(running || readiness?.isAvailable != true || pdf == nil || !(pdf?.pagesWithoutText.isEmpty ?? false))
                }
                DisclosureGroup(pdfSelected ? "Extracted PDF text" : "Fictional source bill") {
                    Text(pdfSelected ? (pdf?.text ?? "No text loaded.") : SyntheticBill.text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                if let report {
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
                Text("You can choose and inspect a PDF when AI is unavailable. Manual document filing will be added in a later milestone.")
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

    private func loadPDF(_ url: URL) {
        report = nil
        pdf = nil
        pdfSelected = true
        sourceLabel = url.lastPathComponent
        extractionMessage = "Extracting existing PDF text…"
        running = true
        Task {
            do {
                let extracted = try await PDFTextExtractor.extract(from: url)
                pdf = extracted
                if !extracted.pagesWithoutText.isEmpty {
                    extractionMessage = "No text on page(s) \(extracted.pagesWithoutText.map(String.init).joined(separator: ", ")). OCR is needed and is not implemented yet. Analysis is disabled to avoid incomplete results."
                } else {
                    let input = DocumentAnalysisInput(text: extracted.text, allowedNotebooks: SyntheticBill.allowedNotebooks)
                    extractionMessage = "\(extracted.pages.count) page(s), \(extracted.text.count) characters. Demo notebook choices are used; nothing is filed. " + input.validationIssues.joined(separator: " ")
                }
            } catch let error as PDFExtractionError {
                extractionMessage = error.localizedDescription
            } catch {
                extractionMessage = "Could not read this PDF. Select a downloaded, readable PDF and try again."
            }
            running = false
        }
    }

    private func runTest(usePDF: Bool = false) {
        running = true
        report = nil
        Task {
            let result: DiagnosticReport
            if usePDF, let pdf {
                result = await provider.analyze(.init(text: pdf.text, allowedNotebooks: SyntheticBill.allowedNotebooks))
            } else {
                pdfSelected = false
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
