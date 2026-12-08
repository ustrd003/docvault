import SwiftUI
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

private struct InstructionJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw AIConfigurationTransferError.malformed }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

@MainActor
private final class InstructionHistoryModel: ObservableObject {
    @Published var record: AIConfigurationHistory?
    @Published var selection: UUID?
    @Published var preview: AIConfigurationImportPreview?
    @Published var previewBase: UUID?
    @Published var message: String?
    @Published var busy = false
    func load() async {
        do {
            let value = try await AIConfigurationStore.shared.history()
            record = value
            if !value.revisions.contains(where: { $0.configuration.revisionID == selection }) { selection = value.active.configuration.revisionID }
        } catch { message = error.localizedDescription }
    }
    func prepareImport(_ url: URL, notebooks: [NotebookChoice]) async {
        busy = true; message = nil; defer { busy = false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard attributes.isRegularFile == true, (attributes.fileSize ?? Int.max) <= 16 * 1024 * 1024 else { throw AIConfigurationTransferError.tooLarge }
            let current = try await AIConfigurationStore.shared.history()
            record = current
            let base = current.active
            let value = try await AIConfigurationStore.shared.previewImport(Data(contentsOf: url))
            let factory = try AIFactoryInstructions.load()
            for revision in [value.active] + value.history {
                try await AIInstructionCapacity.validate(AIInstructionIdentity.snapshot(revision, factory: factory), notebooks: notebooks)
            }
            previewBase = base.configuration.revisionID; preview = value
        } catch { message = error.localizedDescription }
    }
    func install(settings: AISettingsModel, notebooks: [NotebookChoice], importing: Bool) async {
        busy = true; message = nil; defer { busy = false }
        do {
            let installed: AIInstructionSnapshot
            if importing {
                guard let preview, let previewBase else { throw AIConfigurationTransferError.malformed }
                let factory = try AIFactoryInstructions.load()
                for revision in [preview.active] + preview.history {
                    try await AIInstructionCapacity.validate(AIInstructionIdentity.snapshot(revision, factory: factory), notebooks: notebooks)
                }
                installed = try await AIConfigurationStore.shared.installImport(preview, expectedRevision: previewBase)
                self.preview = nil; self.previewBase = nil
            } else {
                guard let record, let selection, let selected = record.revisions.first(where: { $0.configuration.revisionID == selection }) else { return }
                try await AIInstructionCapacity.validate(selected, notebooks: notebooks)
                installed = try await AIConfigurationStore.shared.restoreRevision(selection, expectedRevision: record.active.configuration.revisionID)
            }
            settings.acceptInstalled(installed)
            await load(); selection = installed.configuration.revisionID
            message = "Installed as a new local revision. Existing history and any unsaved Settings edits were retained."
        } catch { message = error.localizedDescription }
    }
}

struct AIInstructionHistoryWorkspace: View {
    @ObservedObject var settings: AISettingsModel
    let notebooks: [NotebookChoice]
    @StateObject private var model = InstructionHistoryModel()
    @Environment(\.dismiss) private var dismiss
    @State private var capability = AIInstructionCapability.summary
    @State private var includeHistory = false
    @State private var importing = false
    @State private var exporting = false
    @State private var exportDocument: InstructionJSONDocument?
    @State private var confirmRestore = false
    @State private var confirmImport = false
    private let factory = try? AIFactoryInstructions.load()
    private var selected: AIInstructionSnapshot? { model.record?.revisions.first { $0.configuration.revisionID == model.selection } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Instruction History & Portability").font(.title2.bold()); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
            Text("Restoring or importing creates a new active revision. Documents stay unchanged. Unsaved Settings edits are preserved.")
            if settings.dirty { Label("Unsaved Settings edits are separate from this active-configuration comparison.", systemImage: "pencil").font(.callout) }
            HStack {
                Button("Import JSON…") { importing = true }
                Button("Export Active JSON…") { export() }.disabled(model.record == nil)
                Toggle("Include revision history in export", isOn: $includeHistory)
                Spacer()
            }
            Text("Exports contain only selected instruction configuration data. Keep personal exports outside Git.").font(.caption)
            if model.busy { ProgressView("Validating configuration…").controlSize(.small) }
            if let message = model.message { Text(message).textSelection(.enabled).accessibilityIdentifier("instructionHistoryMessage") }
            if let record = model.record {
                ForEach(Array(record.warnings.enumerated()), id: \.offset) { _, warning in Label(warning, systemImage: "exclamationmark.triangle").font(.caption) }
                HStack(alignment: .top, spacing: 16) {
                    List(selection: $model.selection) {
                        ForEach(record.revisions, id: \.configuration.revisionID) { revision in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(revision.configuration.modifiedAt.timeIntervalSince1970 == 0 ? "Factory baseline" : revision.configuration.modifiedAt.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                                Text(revision.configuration.revisionID == record.active.configuration.revisionID ? "Active" : "Archived revision").font(.caption)
                                let changed = record.changedCategories(revision)
                                Text(changed.isEmpty ? "No category changes" : changed.map { factory?.capabilities[$0.rawValue]?.title ?? $0.rawValue }.joined(separator: ", ")).font(.caption)
                                Text(String(revision.configuration.revisionID.uuidString.prefix(8))).font(.caption.monospaced())
                            }.padding(.vertical, 4).tag(revision.configuration.revisionID)
                        }
                    }.frame(width: 245).accessibilityIdentifier("instructionRevisionList")
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Instruction category", selection: $capability) {
                            ForEach(AIInstructionCapability.allCases) { item in Text(factory?.capabilities[item.rawValue]?.title ?? item.rawValue).tag(item) }
                        }
                        if let selected {
                            let differs = selected.configuration.customInstructions[capability.rawValue] != record.active.configuration.customInstructions[capability.rawValue]
                            Text(differs ? "This category differs from active instructions." : "This category matches active instructions.").font(.callout)
                            HStack(alignment: .top, spacing: 12) {
                                instructionText("Selected revision", configuration: selected.configuration)
                                instructionText("Active configuration", configuration: record.active.configuration)
                            }
                            Button("Restore Selected Revision…") { confirmRestore = true }
                                .disabled(selected.configuration.revisionID == record.active.configuration.revisionID)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else { Spacer(); Text("History is unavailable. Existing files were retained."); Spacer() }
        }.padding(20).frame(minWidth: 920, idealWidth: 1100, minHeight: 600, idealHeight: 700)
            .modifier(WorkspaceAppearance()).disabled(model.busy)
            .task { await model.load() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { Task { await model.prepareImport(url, notebooks: notebooks) } }
                else if case .failure = result { model.message = "The selected JSON file could not be read. Nothing was installed." }
            }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "DocVault-AI-Instructions") { result in
                if case .failure = result { model.message = "Export could not be completed. The active configuration was not changed." }
                else { model.message = "Exported configuration only. No documents or analysis results were included." }
            }
            .confirmationDialog("Restore this revision as a new active configuration?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Restore Revision") { Task { await model.install(settings: settings, notebooks: notebooks, importing: false) } }
                Button("Cancel", role: .cancel) { }
            } message: { Text("All instruction categories will use the selected revision. Existing history and unsaved Settings edits are preserved. No documents are reanalyzed.") }
            .sheet(isPresented: Binding(get: { model.preview != nil }, set: { if !$0 { model.preview = nil; model.previewBase = nil } })) {
                importPreview
            }
    }
    private func instructionText(_ title: String, configuration: AIInstructionConfiguration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(configuration.customInstructions[capability.rawValue] == nil ? "Factory instructions" : (configuration.customInstructions[capability.rawValue] == "" ? "Custom · intentionally empty" : "Custom instructions")).font(.caption)
            ScrollView { Text(configuration.customInstructions[capability.rawValue] ?? factory?.text(capability) ?? "").font(.body.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8) }
                .frame(maxWidth: .infinity, maxHeight: .infinity).border(Color.primary.opacity(0.3))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var importPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Preview").font(.title2.bold())
            Text("Nothing is installed until you confirm. Imported identities are replaced with local IDs. Unsaved Settings edits and existing history are preserved.")
            if let preview = model.preview {
                Text("Active configuration plus \(preview.history.count) archived revisions. Factory: \(preview.active.factoryIdentity)").font(.callout)
                Picker("Preview category", selection: $capability) {
                    ForEach(AIInstructionCapability.allCases) { item in Text(factory?.capabilities[item.rawValue]?.title ?? item.rawValue).tag(item) }
                }
                HStack(alignment: .top, spacing: 12) {
                    instructionText("Imported active instructions", configuration: preview.active)
                    if let active = model.record?.active { instructionText("Current active instructions", configuration: active.configuration) }
                }
            }
            if let message = model.message { Text(message).textSelection(.enabled) }
            if model.busy { ProgressView("Installing…") }
            HStack {
                Button("Cancel") { model.preview = nil; model.previewBase = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Import as New Revision…") { confirmImport = true }
            }
        }.padding(20).frame(minWidth: 800, minHeight: 520).disabled(model.busy)
            .confirmationDialog("Install the previewed instructions?", isPresented: $confirmImport, titleVisibility: .visible) {
                Button("Import Configuration") { Task { await model.install(settings: settings, notebooks: notebooks, importing: true) } }
                Button("Cancel", role: .cancel) { }
            } message: { Text("A new local active revision will be created. Included history will be copied with new local identities; existing revisions remain intact.") }
    }
    private func export() {
        Task {
            model.busy = true; defer { model.busy = false }
            do {
                exportDocument = InstructionJSONDocument(data: try await AIConfigurationStore.shared.exportConfiguration(includeHistory: includeHistory))
                exporting = true
            } catch { model.message = error.localizedDescription }
        }
    }
}
