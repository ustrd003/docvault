import SwiftUI
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

@MainActor
final class PromptTestingModel: ObservableObject {
    @Published var results: [PromptTrialResult?] = [nil, nil]
    @Published var sourceName: String?
    @Published var busy = false
    @Published var status = "Select a PDF. Tests never save instructions or change documents."
    @Published var error: String?
    private var session: PromptTrialSession?
    private var scopedURL: URL?
    private var task: Task<Void, Never>?
    private var cancellation = ExtractionCancellation()

    func select(url: URL, cached: ExtractedPDF?, notebooks: [NotebookChoice], revision: UUID? = nil, tags: AITagContext? = nil) {
        guard !busy else { return }
        releaseSource()
        if url.startAccessingSecurityScopedResource() { scopedURL = url }
        session = PromptTrialSession(url: url, notebooks: notebooks, catalogRevision: revision,
                                     cachedExtraction: cached, configuration: cached?.configuration ?? .init(), tags: tags)
        results = [nil, nil]; sourceName = url.lastPathComponent; error = nil
        status = "Ready · notebook catalog pinned for this document. Extraction is reused between tests."
    }
    func run(slots: [Int], choices: [PromptTrialChoice], draft: AIInstructionConfiguration?, mode: AnalysisMode) {
        guard !busy, let session else { return }
        busy = true; error = nil; cancellation = ExtractionCancellation()
        let cancellation = cancellation
        task = Task {
            defer { busy = false; task = nil }
            do {
                // Resolve both selections before either request; edits during execution cannot hot-swap them.
                let saved = slots.contains { choices[$0] == .saved } ? try await AIConfigurationStore.shared.snapshot() : nil
                let snapshots = try slots.map { slot in (slot, try choices[slot].resolve(saved: saved, draft: draft), choices[slot].rawValue) }
                for (slot, snapshot, label) in snapshots {
                    try Task.checkCancellation()
                    status = "\(slot == 0 ? "Left" : "Right") · \(label) · preparing…"
                    let result = try await session.run(instructions: snapshot, label: label, mode: mode, cancellation: cancellation,
                        extractionProgress: { value in Task { @MainActor [weak self] in self?.status = "Extracting · \(value.completedPages)/\(value.totalPages) pages" } },
                        analysisProgress: { value in Task { @MainActor [weak self] in self?.status = "Analyzing · \(value.completedChunks)/\(value.plannedChunks) chunks" } })
                    results[slot] = result
                }
                status = "Completed. Highlighted fields differ; neither result is scored or automatically applied."
            } catch {
                if cancellation.isCancelled || error is CancellationError { status = "Cancelled. Previously completed results retained." }
                else {
                    self.error = (error as? AIConfigurationError)?.localizedDescription ?? (error as? PromptTrialError)?.localizedDescription ?? (error as? PDFExtractionError)?.localizedDescription ?? "Test could not complete. Check the PDF and on-device model availability; previous results are retained."
                    status = "Test stopped. No documents or saved instructions were changed."
                }
            }
        }
    }
    func cancel() { cancellation.cancel(); task?.cancel() }
    func close() async {
        cancel(); await task?.value
        await session?.clear(); session = nil; results = [nil, nil]; releaseSource()
    }
    private func releaseSource() { scopedURL?.stopAccessingSecurityScopedResource(); scopedURL = nil }
}

struct PromptTestingWorkspace: View {
    @ObservedObject var library: LibraryViewModel
    @ObservedObject var settings: AISettingsModel
    @StateObject private var model = PromptTestingModel()
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var selectedDocument: UUID?
    @State private var choosing = false
    @State private var compare = true
    @State private var choices: [PromptTrialChoice] = [.factory, .draft]
    @State private var mode: AnalysisMode = .quick
    @State private var editCapability = AIInstructionCapability.summary
    private let factory = try? AIFactoryInstructions.load()
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Test AI Instructions").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Read-only, on-device trials. Results are temporary; closing this workspace clears them.").font(.callout)
            HStack {
                Picker("Library PDF", selection: $selectedDocument) {
                    Text("Select a document").tag(nil as UUID?)
                    ForEach(library.documents.filter { $0.sourceFormat == "pdf" }) { document in
                        Text(document.approved?.filename ?? document.reviewDraft?.filename ?? document.originalFilename).tag(Optional(document.id))
                    }
                }.frame(maxWidth: 480).disabled(model.busy || choosing).accessibilityIdentifier("trialLibraryPDF")
                Button("Choose External PDF…") { importing = true }.disabled(model.busy || choosing)
                Spacer()
                Picker("Analysis", selection: $mode) { Text("Quick").tag(AnalysisMode.quick); Text("Deep").tag(AnalysisMode.deep) }.frame(width: 160).disabled(model.busy)
            }
            if let source = model.sourceName { Text(source).font(.headline).textSelection(.enabled) }
            HStack {
                Toggle("Compare two configurations", isOn: $compare).disabled(model.busy)
                Spacer()
                if model.busy { ProgressView().controlSize(.small); Button("Cancel") { model.cancel() } }
                else { Button(compare ? "Run comparison" : "Run test") { run(compare ? [0, 1] : [0]) }.disabled(model.sourceName == nil || choosing).accessibilityIdentifier("runPromptTrial") }
            }
            Text(model.status).font(.callout).accessibilityIdentifier("promptTrialStatus")
            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            if let left = model.results[0], let right = model.results[1], left.mode != right.mode {
                Text("These retained results use different analysis modes; compare their coverage before interpreting differences.").font(.callout)
            }
            HStack(alignment: .top, spacing: 12) {
                pane(0)
                if compare { Divider(); pane(1) }
            }.frame(maxHeight: .infinity)
            DisclosureGroup("Edit unsaved instructions") {
                HStack {
                    Picker("Capability", selection: $editCapability) {
                        ForEach(AIInstructionCapability.allCases) { capability in Text(factory?.capabilities[capability.rawValue]?.title ?? capability.rawValue).tag(capability) }
                    }.frame(maxWidth: 330)
                    Text("Edits update the Settings draft only. Run explicitly to test; Save in Settings to persist.").font(.caption)
                }
                TextEditor(text: Binding(get: { settings.text(editCapability) }, set: { settings.edit($0, capability: editCapability) }))
                    .font(.body.monospaced()).frame(height: 110).border(Color.primary.opacity(0.3))
            }
        }.padding(20).frame(minWidth: 900, idealWidth: 1100, minHeight: 650, idealHeight: 760)
            .modifier(WorkspaceAppearance())
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url): model.select(url: url, cached: nil, notebooks: library.notebooks, tags: library.tagCatalog.aiContext)
                case .failure: model.error = "The PDF selection could not be read. Nothing was imported."
                }
            }
            .onChange(of: selectedDocument) { _, id in
                guard let id else { return }
                choosing = true
                Task {
                    defer { choosing = false }
                    do {
                        let (url, cached, notebooks, revision, tags) = try await library.trialSource(id)
                        model.select(url: url, cached: cached, notebooks: notebooks, revision: revision, tags: tags)
                    } catch { model.error = "This library PDF is unavailable. Check that it is downloaded and try again." }
                }
            }
            .onDisappear { Task { await model.close() } }
    }
    private func run(_ slots: [Int]) { model.run(slots: slots, choices: choices, draft: settings.draft, mode: mode) }
    private func pane(_ slot: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker(slot == 0 ? "Left" : "Right", selection: $choices[slot]) {
                    ForEach(PromptTrialChoice.allCases) { Text($0.rawValue).tag($0) }
                }.disabled(model.busy)
                Button("Run \(slot == 0 ? "left" : "right")") { run([slot]) }.disabled(model.busy || choosing || model.sourceName == nil)
            }
            if let result = model.results[slot] {
                Text("\(result.label) · \(result.mode.label)\nRevision \(result.instructions.revisionID.uuidString.prefix(8)) · \(result.instructions.effectiveFingerprint.prefix(12))")
                    .font(.caption).textSelection(.enabled)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(result.fields.enumerated()), id: \.offset) { _, field in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack { Text(field.0).font(.headline); if differs(field, slot: slot) { Text("Different").font(.caption) } }
                                Text(field.1).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(8).background(differs(field, slot: slot) ? Color.yellow.opacity(0.13) : Color.clear).clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            } else { ContentUnavailableView("No result yet", systemImage: "doc.text.magnifyingglass", description: Text("Select a PDF and run explicitly. No analysis starts when instructions change.")) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func differs(_ field: (String, String), slot: Int) -> Bool {
        guard compare, let left = model.results[slot], let other = model.results[1 - slot], left.sourceSHA256 == other.sourceSHA256 else { return false }
        return other.fields.first { $0.0 == field.0 }?.1 != field.1
    }
}
