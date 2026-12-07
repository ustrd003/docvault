import SwiftUI
import DocVaultCore
import DocVaultServices

@main
struct DocVaultApp: App {
    var body: some Scene {
        WindowGroup {
            DiagnosticView()
                .frame(minWidth: 760, minHeight: 640)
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
    private let provider = AppleLocalAIProvider()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("DocVault").font(.largeTitle.bold())
                Text("Local AI proof of concept").font(.title2)
                Label("Synthetic data only • No documents are imported or filed", systemImage: "lock.shield")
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
                            if running { ProgressView().controlSize(.small); Text("Generating locally…") }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
                DisclosureGroup("Fictional source bill") {
                    Text(SyntheticBill.text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                if let report {
                    Text(report.outcome).textSelection(.enabled)
                    if let seconds = report.durationSeconds {
                        Text("Generation and validation: \(seconds, specifier: "%.2f") seconds").foregroundStyle(.secondary)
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
                        Text("Source: fictional page 1. Excerpt presence is checked; factual correctness still requires review.")
                            .font(.caption).foregroundStyle(.secondary)
                        let issues = editedIssues
                        if issues.isEmpty { Label("Current fields pass the synthetic checks", systemImage: "checkmark.circle") }
                        else { ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in Text(issue).foregroundStyle(.orange) } }
                    }
                }
                Text("You can inspect the fictional source when AI is unavailable. Manual document filing will be added in a later milestone.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
        .task { readiness = await provider.readiness() }
    }

    private var editedIssues: [String] {
        SyntheticBill.evaluationIssues(.init(filename: filename, documentType: documentType,
            billingPeriod: billingPeriod.isEmpty ? nil : billingPeriod, notebook: notebook,
            tags: tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) },
            summary: summary, billingPeriodEvidence: evidence.isEmpty ? nil : evidence))
    }

    private func runTest() {
        running = true
        report = nil
        Task {
            let result = await provider.runSyntheticDiagnostic()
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
