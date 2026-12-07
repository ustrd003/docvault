import SwiftUI
import AppKit
import DocVaultCore
import DocVaultServices

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published var documents: [DocumentMetadata] = []
    @Published var libraryWarnings: [String] = []
    @Published var selectedID: UUID?
    @Published var draft = FilingMetadata(filename: "")
    @Published var previewURL: URL?
    @Published var extraction: ExtractedPDF?
    @Published var extractionConfiguration = ExtractionConfiguration()
    @Published var analysisMode: AnalysisMode = .quick
    @Published var analysisRun: AnalysisRun?
    @Published var analysisProgress: AnalysisProgress?
    @Published var cleanupPreview: CleanupPreview?
    @Published var extractionProgress: ExtractionProgress?
    private var extractionCancellation: ExtractionCancellation?
    private var processingTask: Task<Void, Error>?
    @Published var readiness: ModelReadiness?
    @Published var busy = false
    @Published var processingID: UUID?
    @Published var errorMessage: String?
    @Published var rootPath = "Opening isolated local test library…"
    @Published var duplicateMatches: [DuplicateMatch] = []
    @Published var showDuplicateChoice = false
    @Published var savingDraft = false
    private var duplicateURL: URL?
    private var store: LocalLibraryStore?
    private var draftWrite: Task<Void, Never>?
    private var loadedID: UUID?
    private let provider = AppleLocalAIProvider()

    var isOpen: Bool { store != nil }
    var selected: DocumentMetadata? { documents.first { $0.id == selectedID } }
    var isSaved: Bool { selected?.status == .approved }
    var canReview: Bool { selected != nil && !isSaved && selected?.status != .cancelled && selected?.status != .processing }
    var sanitizedFilename: String { FilenamePolicy.sanitize(draft.filename, fileExtension: selected?.sourceFormat ?? "pdf") }
    var duplicateDescription: String {
        "Identical content already exists:\n" + duplicateMatches.map { "\($0.title) — \($0.status.label) (\($0.id.uuidString.prefix(8)))" }.joined(separator: "\n") + "\nKeep a separate UUID copy or cancel this import. Nothing will be overwritten."
    }

    func open() async {
        guard store == nil, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            var root = support.appendingPathComponent("DocVault", isDirectory: true)
            // UI tests get an independent, sandbox-contained test library. No arbitrary path override.
            if let name = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: name) != nil {
                root.appendPathComponent("UITestLibraries", isDirectory: true)
                root.appendPathComponent(name, isDirectory: true)
            } else {
                root.appendPathComponent("LocalTestLibrary", isDirectory: true)
            }
            store = try await LocalLibraryStore.open(at: root)
            rootPath = root.path
            try await refresh()
            readiness = await provider.readiness()
        } catch { show(error) }
    }
    private func refresh() async throws {
        guard let store else { return }
        let snapshot = try await store.snapshot()
        documents = snapshot.documents; libraryWarnings = snapshot.warnings
    }
    func select(_ id: UUID?) async {
        await draftWrite?.value
        selectedID = id; loadedID = nil; previewURL = nil; extraction = nil; analysisRun = nil
        guard let id, let store else { return }
        do {
            let record = try await store.document(id)
            draft = record.status == .approved ? (record.approved ?? record.editableFields) : record.editableFields
            loadedID = id
            previewURL = try await store.documentURL(id)
            analysisRun = try await store.analysisRun(id)
            extraction = try await store.extractedText(id)
            extractionConfiguration = record.extractionConfiguration ?? extraction?.configuration ?? .init()
        } catch { show(error) }
    }
    func draftChanged() {
        guard !busy, loadedID == selectedID, let id = selectedID, let store, canReview,
              draft != selected?.editableFields else { return }
        let preceding = draftWrite
        let value = draft
        savingDraft = true
        draftWrite = Task {
            await preceding?.value
            do {
                try await store.saveDraft(id, draft: value)
                try await refresh()
            } catch { show(error) }
            if draft == value { savingDraft = false }
        }
    }
    func importPDF(_ url: URL, retainDuplicate: Bool = false) async {
        guard let store, !busy else { return }
        busy = true; errorMessage = nil
        defer { busy = false }
        await draftWrite?.value
        do {
            let record = try await store.importPDF(from: url, retainDuplicate: retainDuplicate)
            duplicateURL = nil; showDuplicateChoice = false
            try await refresh(); await select(record.id)
        } catch LibraryError.duplicate(let matches) {
            duplicateMatches = matches; duplicateURL = url; showDuplicateChoice = true
        } catch { show(error) }
    }
    func retainDuplicate() async { if let duplicateURL { await importPDF(duplicateURL, retainDuplicate: true) } }
    func cancelDuplicate() { duplicateURL = nil; duplicateMatches = []; showDuplicateChoice = false }
    func analyze(allowPartialAnalysis: Bool = false) async { await runProcessing(extractOnly: false, allowPartialAnalysis: allowPartialAnalysis) }
    func extract() async { await runProcessing(extractOnly: true, allowPartialAnalysis: false) }
    func cancelProcessing() { extractionCancellation?.cancel(); processingTask?.cancel() }
    private func runProcessing(extractOnly: Bool, allowPartialAnalysis: Bool) async {
        guard let store, let id = selectedID, !busy else { return }
        busy = true; errorMessage = nil; processingID = id; extractionProgress = nil; analysisProgress = nil
        let cancellation = ExtractionCancellation(); extractionCancellation = cancellation
        defer { busy = false; processingID = nil; extractionCancellation = nil; processingTask = nil }
        await draftWrite?.value
        let configuration = extractionConfiguration
        let mode = analysisMode
        let provider = self.provider
        let onProgress: @Sendable (ExtractionProgress) -> Void = { [weak self] progress in
            Task { @MainActor in self?.extractionProgress = progress }
        }
        let onAnalysisProgress: @Sendable (AnalysisProgress) -> Void = { [weak self] value in
            Task { @MainActor in self?.analysisProgress = value }
        }
        let task = Task {
            try await InboxProcessor(store: store, provider: provider).process(id, configuration: configuration,
                extractOnly: extractOnly, allowPartialAnalysis: allowPartialAnalysis, analysisMode: mode,
                analysisProgress: onAnalysisProgress, cancellation: cancellation, progress: onProgress)
        }
        processingTask = task
        do { try await task.value; try await refresh(); await select(id); readiness = await provider.readiness() }
        catch { try? await refresh(); await select(id); if !cancellation.isCancelled { show(error) } }
    }
    func approve() async {
        guard let store, let id = selectedID, !busy else { return }
        busy = true; errorMessage = nil
        defer { busy = false }
        await draftWrite?.value
        do {
            let current = try await store.document(id)
            _ = try await store.approve(id, fields: draft, expectedRevision: current.revision.id)
            try await refresh(); await select(id)
        } catch { show(error) }
    }
    func cancelSelected() async {
        guard let store, let id = selectedID, !busy else { return }
        busy = true; defer { busy = false }
        await draftWrite?.value
        do { try await store.cancel(id); try await refresh(); await select(id) } catch { show(error) }
    }
    func restoreSelected() async {
        guard let store, let id = selectedID, !busy else { return }
        busy = true; defer { busy = false }
        do { try await store.restore(id); try await refresh(); await select(id) } catch { show(error) }
    }
    func useLatestSuggestion() {
        if let suggestion = selected?.suggested { draft = suggestion; draftChanged() }
    }
    func previewCleanup() async {
        guard let store, !busy else { return }
        do { cleanupPreview = try await store.cleanupPreview() } catch { show(error) }
    }
    func revealLibrary() {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: rootPath)])
    }
    private func show(_ error: Error) {
        if let error = error as? LibraryError { errorMessage = error.localizedDescription }
        else if let error = error as? PDFExtractionError { errorMessage = error.localizedDescription }
        else if error is MetadataCodingError { errorMessage = "Metadata could not be safely decoded. Files have been preserved." }
        else { errorMessage = "The operation could not be completed. Files have been retained; check local permissions and available disk space." }
    }
}
