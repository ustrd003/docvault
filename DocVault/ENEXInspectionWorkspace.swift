import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DocVaultServices

@MainActor private final class ENEXInspectionModel: ObservableObject {
    @Published var reports: [ENEXInspection] = []
    @Published var errors: [String] = []
    @Published var running = false
    @Published var selectedFile = 0
    @Published var page = 0
    @Published var notes: [ENEXNote] = []
    private var task: Task<Void,Never>?
    func choose() {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "enex") ?? .xml]
        guard panel.runModal() == .OK else { return }
        reports.forEach { $0.removeTemporaryResults() }; reports = []; errors = []; notes = []; page = 0; selectedFile = 0; running = true
        let urls = panel.urls
        task = Task {
            for url in urls {
                if Task.isCancelled { break }
                let access = url.startAccessingSecurityScopedResource()
                let worker = Task.detached(priority: .userInitiated) { try ENEXInspector.inspect(url, cancelled: { Task.isCancelled }) }
                do {
                    let report = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    if Task.isCancelled { report.removeTemporaryResults() } else { reports.append(report) }
                } catch { errors.append("\(url.lastPathComponent): \(error.localizedDescription)") }
                if access { url.stopAccessingSecurityScopedResource() }
            }
            running = false; loadPage()
        }
    }
    func cancel() { task?.cancel() }
    func loadPage() {
        notes = []
        guard reports.indices.contains(selectedFile) else { return }
        let report = reports[selectedFile]
        do { notes = try (page*50..<min(page*50+50,report.noteCount)).map { try report.note($0) } }
        catch { errors.append("Temporary results could not be read: \(error.localizedDescription)") }
    }
    func close() { cancel(); reports.forEach { $0.removeTemporaryResults() }; reports = []; notes = [] }
}
struct ENEXInspectionWorkspace: View {
    @StateObject private var model = ENEXInspectionModel()
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("ENEX Inspection").font(.title2.bold()); Spacer(); Button("Choose ENEX Files…") { model.choose() }.disabled(model.running) }
            Text("Read-only · No import, library changes, OCR or AI. Embedded content is shown as inert source text.").font(.callout)
            if model.running { HStack { ProgressView().controlSize(.small); Text("Inspecting exports locally…"); Button("Cancel") { model.cancel() } } }
            ForEach(model.errors, id: \.self) { Text($0).foregroundStyle(.red).textSelection(.enabled) }
            if !model.reports.isEmpty {
                Picker("Export", selection: $model.selectedFile) { ForEach(model.reports.indices, id: \.self) { i in Text(model.reports[i].sourceName).tag(i) } }.onChange(of: model.selectedFile) { _,_ in model.page = 0; model.loadPage() }
                if model.reports.indices.contains(model.selectedFile) { details(model.reports[model.selectedFile]) }
            } else if !model.running { ContentUnavailableView("Choose an Evernote export", systemImage: "doc.text.magnifyingglass", description: Text("Select one or more ENEX files. Notebook and stack placement may require an external mapping.")) }
        }.padding(20).frame(minWidth: 760, minHeight: 560).onDisappear { model.close() }
    }
    private func details(_ report: ENEXInspection) -> some View {
        VStack(alignment: .leading) {
            Text("\(report.noteCount) notes · \(ByteCountFormatter.string(fromByteCount: report.exportBytes, countStyle: .file)) · \(report.tags.count) unique tags").font(.headline)
            Text("Notebook/stack hierarchy is not guaranteed by ENEX. Supply a verified export-to-notebook mapping before migration.").font(.caption)
            if report.warningSummary.isEmpty { Text("No inspection warnings.").font(.callout) }
            else {
                DisclosureGroup("Warning summary · \(report.warningSummary.values.reduce(0,+)) occurrences · \(report.notesWithWarnings) of \(report.noteCount) notes") {
                    ScrollView { VStack(alignment: .leading) {
                        ForEach(report.warningSummary.keys.sorted(), id: \.self) { warning in
                            Text("\(report.warningSummary[warning,default:0]) × \(warning)").font(.caption).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 140)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DisclosureGroup("Export attributes and tag associations") {
                        Text(report.attributes.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value)" }.joined(separator: "\n"))
                        Text(report.tags.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value) notes" }.joined(separator: "\n"))
                    }
                    ForEach(report.warnings, id: \.self) { Text($0) }
                    ForEach(model.notes) { note in noteView(note) }
                }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Previous 50") { model.page -= 1; model.loadPage() }.disabled(model.page == 0)
                Text("Page \(model.page+1) of \(max(1,(report.noteCount+49)/50))")
                Button("Next 50") { model.page += 1; model.loadPage() }.disabled((model.page+1)*50 >= report.noteCount)
            }
        }
    }
    private func noteView(_ note: ENEXNote) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 7) {
                Text(note.title.isEmpty ? "Untitled note" : note.title).font(.headline)
                Text("Created: \(ENEXPresentation.timestamp(note.created)) · Modified: \(ENEXPresentation.timestamp(note.updated))").font(.caption)
                Text("\(note.classifications.joined(separator: " · "))\n\(ENEXPresentation.tags(note.tags))")
                ForEach(Array(note.warnings.enumerated()), id: \.offset) { _,warning in Text(warning).font(.caption).foregroundStyle(.orange) }
                DisclosureGroup("Attributes and original timestamps") {
                    Text("Created (original): \(note.created)\nModified (original): \(note.updated)")
                    Text(note.attributes.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value)" }.joined(separator: "\n"))
                }
                DisclosureGroup("ENML source (never rendered)") { Text(note.enml).font(.system(.caption, design: .monospaced)) }
                DisclosureGroup("Resources (\(note.resources.count))") {
                    ForEach(Array(note.resources.enumerated()), id: \.offset) { _,resource in
                        Text("\(resource.filename.isEmpty ? "Unnamed resource" : resource.filename) · \(resource.mime) · \(resource.decodedBytes) decoded bytes\n\(resource.attributes.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value)" }.joined(separator: "; "))\n\(resource.warnings.joined(separator: "\n"))").font(.caption)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
