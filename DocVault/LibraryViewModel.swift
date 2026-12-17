import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published var trashRevisions:[UUID:UUID] = [:]
    @Published var pendingPermanentDeletions=0
    @Published var notebooks: [NotebookChoice] = []
    @Published var notebookCatalog = NotebookCatalog()
    @Published var tagCatalog = TagCatalog()
    @Published var tagCounts: [UUID: Int] = [:]
    @Published var tagRecoveryRequired = false
    @Published var tagStatus: String?
    @Published var groupCounts: [UUID: Int] = [:]
    @Published var snapshotVersion = 0
    @Published var libraryKind: LibraryStorageKind = .test
    @Published var storageMessage: String?
    @Published var backupMessage = "No backup has been created in this session."
    @Published var storageBusy = false
    private var libraryAccessURL: URL?
    private var backupOperation = UUID()
    private var loadedRecordRevision: UUID?
    private var loadedDraftBase: ReviewDraftBaseline?
    private var lastContentVersion:Int?
    private var lastSyncProgress=Date.distantPast
    private var lastSyncPhase=""
    private var transientCatalogError:(library:UUID?,message:String)?
    private var refreshGeneration = UUID()
    private var draftSaveGeneration = UUID()
    @Published var libraryID: UUID?
    @Published private(set) var notebookLabels: [UUID: String] = [:]
    @Published private(set) var notebookCounts: [UUID: Int] = [:]
    @Published var documents: [DocumentMetadata] = [] { didSet { documentsByID=Dictionary(uniqueKeysWithValues:documents.map { ($0.id,$0) }) } }
    private var documentsByID:[UUID:DocumentMetadata]=[:]
    func document(_ id:UUID) -> DocumentMetadata? { documentsByID[id] }
    @Published var libraryWarnings: [String] = []
    @Published var newWorkspaceNoteID:UUID?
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
    @Published var cancellationRequested = false
    @Published var busy = false
    @Published var processingID: UUID?
    @Published var searchMessage: String?
    @Published var errorMessage: String?
    @Published var rootPath = "Opening isolated local test library…"
    @Published var duplicateMatches: [DuplicateMatch] = []
    @Published var showDuplicateChoice = false
    var inlineFlush:(@MainActor () async -> Bool)?
    var inlineOwner:UUID?
    @Published var savingDraft = false
    @Published var importBusy=false
    @Published var requestedNotebook:UUID?
    @Published var notebookNavigationVersion=UUID()
    private var duplicateURL: URL?
    private var store: LocalLibraryStore?
    @Published var captureSnapshot: FolderCaptureSnapshot?
    @Published var captureMessage: String?
    @Published var captureChecking = false
    private var captureService: FolderCaptureService?
    private var captureTask: Task<Void,Never>?
    private var backgroundTask:Task<Void,Never>?
    @Published var backgroundText:BackgroundTextStatus?
    @Published var backgroundIndexVersion=0
    @Published var backgroundWarnings:[String]=[]
    private var lastBackgroundProgress=Date.distantPast
    func setBackgroundPaused(_ paused:Bool) async {
        do { try await store?.setBackgroundTextPaused(paused);backgroundText=try await store?.backgroundTextStatus() }
        catch { backgroundWarnings=[error.localizedDescription] }
    }
    func retryBackgroundText() async {
        do { try await store?.retryBackgroundTextFailures();await setBackgroundPaused(false) }
        catch { backgroundWarnings=[error.localizedDescription] }
    }
    private func startBackgroundText() {
        guard backgroundTask == nil else { return }
        backgroundTask=Task { [weak self] in
            while !Task.isCancelled {
                guard let self,let store=self.store else { return }
                do {
                    if !self.busy && !self.importBusy {
                        _ = try await store.runBackgroundTextStep { [weak self] status in
                            Task { @MainActor in
                                guard let self,self.store === store,Date().timeIntervalSince(self.lastBackgroundProgress) >= 1 else { return }
                                self.lastBackgroundProgress=Date();self.backgroundText=status
                            }
                        }
                    }
                    let status=try await store.backgroundTextStatus()
                    guard !Task.isCancelled,self.store === store else { return }
                    if self.backgroundText?.generation != status.generation || self.backgroundText?.indexPending != status.indexPending { self.backgroundIndexVersion += 1 }
                    if self.backgroundText != status { self.backgroundText=status }
                    if status.failed+status.partial+status.waiting > 0 { self.backgroundWarnings=try await store.backgroundTextWarnings() } else if !self.backgroundWarnings.isEmpty { self.backgroundWarnings=[] }
                    try await Task.sleep(for:.seconds(status.paused || status.completed+status.partial+status.failed >= status.total ? 3 : 0.3))
                } catch is CancellationError { return }
                catch { self.backgroundWarnings=[error.localizedDescription];try? await Task.sleep(for:.seconds(3)) }
            }
        }
    }
    private var draftWrite: Task<Void, Never>?
    private var loadedID: UUID?
    private var failedDraftID: UUID?
    private let retainedDraftMessage = "Your review draft could not be saved. It remains open here. Check storage and permissions, then edit or retry before switching documents or processing."
    private let provider: any LocalAIProvider
    let demonstration: Bool
    private var selectionGeneration = UUID()
    init(demonstration: Bool = false) {
        self.demonstration = demonstration
        #if DEBUG
        if let root = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: root) != nil,
           ProcessInfo.processInfo.arguments.contains("--ui-ai-unavailable") {
            provider = UnavailableUITestProvider()
        } else { provider = AppleLocalAIProvider() }
        #else
        provider = AppleLocalAIProvider()
        #endif
    }

    static var productionBookmarkKey: String {
        #if DEBUG
        return "storage.development.disabled-bookmark"
        #else
        return "storage.library.bookmark"
        #endif
    }
    static var defaultLibraryFolder: String {
        #if DEBUG
        return "DevelopmentTestLibrary-v2"
        #else
        return "V2SetupLibrary"
        #endif
    }
    func migrationDidChange(_ destination:LocalLibraryStore,notebookID:UUID? = nil) async {
        guard store === destination else { return }
        // Migration borrows this store. Own writes deliberately do not look like remote
        // synchronization events; adopt its verified snapshot without discarding drafts.
        do { try await refresh(); if let notebookID { requestedNotebook=notebookID; notebookNavigationVersion=UUID() } } catch { show(error) }
    }
    func migrationDestination() throws -> LocalLibraryStore {
        guard let store, !demonstration, !busy, processingID == nil, !storageBusy else { throw LibraryStorageError.pending("Open the intended library and finish active processing first.") }; return store
    }
    var libraryLabel: String { demonstration ? LibraryStorageKind.demonstration.label : libraryKind.label }
    @Published var libraryWritable=false
    @Published var startupStatus=LibrarySynchronizationStatus()
    @Published var startupEstimate=StartupEstimate()
    @Published var startupFailure:String?
    var canCreateNote:Bool { isOpen && libraryWritable && !busy && !storageBusy }
    var isOpen: Bool { store != nil }
    var selected: DocumentMetadata? { selectedID.flatMap { documentsByID[$0] } }
    var isSaved: Bool { selected?.status == .approved || selected?.status == .trashed }
    var canReview: Bool { !tagRecoveryRequired && selected != nil && !isSaved && selected?.status != .cancelled && selected?.status != .processing && selectedID != processingID }
    var sanitizedFilename: String { FilenamePolicy.sanitize(draft.filename, fileExtension: selected?.sourceFormat ?? "pdf") }
    var duplicateDescription: String {
        "Identical content already exists:\n" + duplicateMatches.map { "\($0.title) — \($0.status.label) (\($0.id.uuidString.prefix(8)))" }.joined(separator: "\n") + "\nKeep a separate UUID copy or cancel this import. Nothing will be overwritten."
    }

    func open() async {
        guard store == nil, !busy else { return }
        lastContentVersion=nil
        startupFailure=nil;libraryWritable=false;startupStatus=LibrarySynchronizationStatus();startupEstimate=StartupEstimate()
        busy = true
        defer { busy = false }
        do {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            var root = support.appendingPathComponent("DocVault", isDirectory: true)
            // UI tests get an independent, sandbox-contained test library. No arbitrary path override.
            if let name = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: name) != nil {
                root.appendPathComponent("UITestLibraries", isDirectory: true)
                root.appendPathComponent(name, isDirectory: true)
                if demonstration { root.appendPathComponent("Demonstration", isDirectory: true) }
            } else {
                root.appendPathComponent(demonstration ? "DemonstrationLibrary-v1" : Self.defaultLibraryFolder, isDirectory: true)
            }
            if !demonstration, ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"] == nil,
               let data = WorkspacePreferences.store.data(forKey:Self.productionBookmarkKey) {
                var stale = false
                root = try URL(resolvingBookmarkData:data,options:[.withSecurityScope,.withoutUI],relativeTo:nil,bookmarkDataIsStale:&stale)
                _ = root.startAccessingSecurityScopedResource(); libraryAccessURL = root
                libraryKind = .privateProduction; rootPath = root.path
                libraryKind = try LibraryStorageService.descriptor(at:root).kind ?? .test
                if stale { WorkspacePreferences.store.set(try root.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil),forKey:Self.productionBookmarkKey) }
            }
            let isNewDemo = demonstration && !FileManager.default.fileExists(atPath: root.appendingPathComponent("library.json").path)
            if demonstration { store=try await LocalLibraryStore.open(at:root) }
            else { store=try await LocalLibraryStore.openIndexed(at:root) }
            if isNewDemo, let store { try await DemonstrationLibrary.seed(store) }
            rootPath = root.path
            try await refresh()
            if !demonstration { startCaptureMonitoring() }
            busy = false
            readiness = await provider.readiness()
        } catch { startupFailure=error.localizedDescription;show(error) }
    }
    private func refresh() async throws {
        guard let store else { return }
        let generation = UUID(); refreshGeneration = generation
        let snapshot = try await store.snapshot()
        guard refreshGeneration == generation else { return }
        if libraryWritable != snapshot.synchronization.writable { libraryWritable=snapshot.synchronization.writable }
        if libraryWritable { startupFailure=nil }
        if !libraryWritable { startupStatus=snapshot.synchronization }
        startupEstimate.observe(phase:snapshot.synchronization.phase,processed:snapshot.synchronization.processed,total:snapshot.synchronization.total,writable:snapshot.synchronization.writable,at:ProcessInfo.processInfo.systemUptime)
        let changed=libraryID != snapshot.libraryID || lastContentVersion != snapshot.contentVersion
        if trashRevisions != snapshot.trashRevisions { trashRevisions=snapshot.trashRevisions }
        if pendingPermanentDeletions != snapshot.pendingPermanentDeletions { pendingPermanentDeletions=snapshot.pendingPermanentDeletions }
        if tagRecoveryRequired != snapshot.tagRecoveryRequired { tagRecoveryRequired=snapshot.tagRecoveryRequired }
        if libraryWarnings != snapshot.warnings { libraryWarnings=snapshot.warnings }
        if storageMessage != snapshot.synchronization.message { storageMessage=snapshot.synchronization.message }
        if let pending=transientCatalogError,pending.library == snapshot.libraryID,
           snapshot.synchronization.phase == "current",snapshot.synchronization.writable,
           snapshot.warnings.isEmpty,!snapshot.tagRecoveryRequired {
            if errorMessage == pending.message { errorMessage=nil }
            transientCatalogError=nil
        }
        if changed {
            tagCatalog=snapshot.tagCatalog; tagCounts=snapshot.tagCounts; notebookCatalog=snapshot.notebookCatalog
            groupCounts=snapshot.groupCounts; libraryKind=snapshot.kind; libraryID=snapshot.libraryID
            documents=snapshot.documents; notebookCounts=snapshot.notebookCounts; notebooks=snapshot.notebooks
            notebookLabels=Dictionary(uniqueKeysWithValues:notebooks.map { ($0.id,$0.classificationName) })
            lastContentVersion=snapshot.contentVersion
        }
        do { try await store.checkpointLocalIndex() } catch { searchMessage="Local index unavailable; originals are retained. Rebuild from the Tools menu." }
        guard refreshGeneration == generation else { return }
        await reconcileReviewEditor(snapshot.documents,generation:generation)
        guard refreshGeneration == generation else { return }
        if changed { snapshotVersion += 1 }
    }
    private func reconcileReviewEditor(_ latest:[DocumentMetadata],generation:UUID) async {
        guard let id = selectedID, loadedID == id, !savingDraft, let baseline = loadedDraftBase,
              let record = latest.first(where:{ $0.id == id }), baseline.record.revision.id != record.revision.id else { return }
        if baseline.hasEdits(draft) {
            // Keep real edits, including those made just before automatic processing began.
            if canReview { draftChanged() }
            return
        }
        let updated = ReviewDraftBaseline(record)
        loadedDraftBase = updated; loadedRecordRevision = record.revision.id; draft = updated.fields
        guard let store else { return }
        let run = try? await store.analysisRun(id), text = try? await store.extractedText(id)
        guard refreshGeneration == generation, loadedID == id, selectedID == id,
              loadedDraftBase?.record.revision.id == record.revision.id else { return }
        analysisRun = run; extraction = text
        extractionConfiguration = record.extractionConfiguration ?? text?.configuration ?? .init()
    }
    func select(_ id: UUID?) async {
        if id != selectedID,let flush=inlineFlush,!(await flush()) { return }
        // Capture a final field edit before any asynchronous selection work.
        draftChanged()
        let previousID = selectedID
        let generation = UUID(); selectionGeneration = generation
        await draftWrite?.value
        guard selectionGeneration == generation, ensureDraftSaved(previousID) else { return }
        if let newWorkspaceNoteID,id != newWorkspaceNoteID { self.newWorkspaceNoteID=nil }
        selectedID = id; loadedID = nil; previewURL = nil; extraction = nil; analysisRun = nil
        guard let id, let store else { return }
        do {
            let record = try await store.document(id)
            let url = try await store.documentURL(id)
            let run:AnalysisRun?
            let text:ExtractedPDF?
            if libraryKind.isProduction {
                do { run = try await store.analysisRun(id) } catch { run = nil; errorMessage = "Verified original is available; analysis is still synchronizing or needs integrity review. " + error.localizedDescription }
                do { text = try await store.extractedText(id) } catch { text = nil; errorMessage = "Verified original is available; extracted text is still synchronizing or needs integrity review. " + error.localizedDescription }
            } else { run = try await store.analysisRun(id); text = try await store.extractedText(id) }
            guard selectionGeneration == generation, selectedID == id else { return }
            let baseline = ReviewDraftBaseline(record)
            loadedDraftBase = baseline; draft = baseline.fields
            loadedID = id; loadedRecordRevision = record.revision.id; previewURL = url; analysisRun = run; extraction = text
            extractionConfiguration = record.extractionConfiguration ?? text?.configuration ?? .init()
        } catch { if selectionGeneration == generation { show(error) } }
    }
    /// Read-only access for isolated prompt trials; never flushes drafts or starts Inbox processing.
    func trialSource(_ id: UUID) async throws -> (URL, ExtractedPDF?, [NotebookChoice], UUID, AITagContext) {
        guard let store else { throw LibraryError.unsuitableRoot }
        let snapshot = try await store.snapshot()
        guard try await store.document(id).migration == nil else { throw LibraryError.invalidState }
        return (try await store.documentURL(id), try? await store.extractedText(id), snapshot.notebooks, snapshot.notebookCatalogRevision, snapshot.tagCatalog.aiContext)
    }
    func draftChanged() {
        guard (!busy || (processingID != nil && processingID != selectedID)), loadedID == selectedID, let id = selectedID, let store, canReview,
              let baseline = loadedDraftBase, baseline.record.id == id, baseline.hasEdits(draft) else { return }
        let preceding = draftWrite
        let value = draft
        savingDraft = true
        let saveGeneration = UUID(); draftSaveGeneration = saveGeneration
        draftWrite = Task {
            await preceding?.value
            defer { if draftSaveGeneration == saveGeneration { savingDraft = false } }
            do {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ui-fail-draft-save"),
                   let root = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: root) != nil {
                    throw CocoaError(.fileWriteNoPermission)
                }
                #endif
                let basis = loadedDraftBase
                try await store.saveDraft(id, draft: value, expectedRevision:basis?.record.revision.id,editingBase:basis)
                let saved = try await store.document(id)
                if loadedID == id {
                    loadedRecordRevision = saved.revision.id; loadedDraftBase = ReviewDraftBaseline(saved)
                    if draft == value { draft = loadedDraftBase!.fields }
                }
                if failedDraftID == id { failedDraftID = nil; errorMessage = nil }
                if errorMessage == retainedDraftMessage { errorMessage = nil }
                try await refresh()
            } catch {
                if let latest = try? await store.document(id), latest.status == .processing {
                    // The capture owns this revision temporarily. Completion refresh will retry
                    // real edits against their unchanged manual-draft basis.
                    return
                }
                failedDraftID = id; show(error)
            }
        }
    }
    func importPDF(_ url: URL, retainDuplicate: Bool = false) async {
        guard let store, !busy else { return }
        draftChanged()
        busy = true; errorMessage = nil
        defer { busy = false }
        await draftWrite?.value
        guard ensureDraftSaved(selectedID) else { return }
        do {
            let record = try await store.importPDF(from: url, retainDuplicate: retainDuplicate)
            duplicateURL = nil; showDuplicateChoice = false
            try await refresh(); await select(record.id)
        } catch LibraryError.duplicate(let matches) {
            duplicateMatches = matches; duplicateURL = url; showDuplicateChoice = true
        } catch { show(error) }
    }
    func retainDuplicate() async { if let duplicateURL { await importPDF(duplicateURL, retainDuplicate: true) } }
    func restoreDuplicate() async {
        guard let store, let match=duplicateMatches.first(where:{ $0.status == .trashed }) else { return }
        do {
            let snapshot=try await store.snapshot(), record=try await store.document(match.id)
            let result=try await store.performTrashAction(.restore,selections:[.init(id:record.id,metadataRevision:record.revision.id,trashRevision:snapshot.trashRevisions[record.id])])
            guard result.succeeded == 1 else { throw LibraryError.staleRevision }
            cancelDuplicate(); try await refresh(); await select(record.id)
        } catch { show(error) }
    }
    func cancelDuplicate() { duplicateURL = nil; duplicateMatches = []; showDuplicateChoice = false }
    func analyze(allowPartialAnalysis: Bool = false) async { await runProcessing(extractOnly: false, allowPartialAnalysis: allowPartialAnalysis) }
    func extract() async { await runProcessing(extractOnly: true, allowPartialAnalysis: false) }
    func cancelProcessing() { cancellationRequested = true; extractionCancellation?.cancel(); processingTask?.cancel() }
    private func runProcessing(extractOnly: Bool, allowPartialAnalysis: Bool) async {
        guard let store, let selectedID, !busy, selected?.migration == nil else { return }
        let id:UUID
        if libraryKind.isProduction, extractOnly, selected?.status == .approved {
            do { id = try await store.createLocalExtractionCopy(selectedID).id; try await refresh(); await select(id) }
            catch { show(error); return }
        } else { id = selectedID }
        draftChanged()
        busy = true; cancellationRequested = false; errorMessage = nil; processingID = id; extractionProgress = nil; analysisProgress = nil
        let cancellation = ExtractionCancellation(); extractionCancellation = cancellation
        defer { busy = false; cancellationRequested = false; processingID = nil; extractionCancellation = nil; processingTask = nil }
        await draftWrite?.value
        guard ensureDraftSaved(id) else { return }
        let configuration = extractionConfiguration
        let mode = analysisMode
        let provider = self.provider
        let onProgress: @Sendable (ExtractionProgress) -> Void = { [weak self] progress in
            Task { @MainActor in if self?.processingID == id { self?.extractionProgress = progress } }
        }
        let onAnalysisProgress: @Sendable (AnalysisProgress) -> Void = { [weak self] value in
            Task { @MainActor in if self?.processingID == id { self?.analysisProgress = value } }
        }
        let task = Task {
            try await InboxProcessor(store: store, provider: provider, configurationStore: .shared).process(id, configuration: configuration,
                extractOnly: extractOnly, allowPartialAnalysis: allowPartialAnalysis, analysisMode: mode,
                analysisProgress: onAnalysisProgress, cancellation: cancellation, progress: onProgress)
        }
        processingTask = task
        do { try await task.value; try await refresh(); if selectedID == id { await select(id) }; readiness = await provider.readiness() }
        catch { try? await refresh(); if selectedID == id { await select(id) }; if !cancellation.isCancelled { show(error) } }
    }
    func approve() async {
        guard let store, let id = selectedID, !busy else { return }
        busy = true; errorMessage = nil
        defer { busy = false }
        await draftWrite?.value
        do {
            let current = try await store.document(id)
            _ = try await store.approve(id, fields: draft, expectedRevision: current.revision.id)
            failedDraftID = nil
            try await refresh(); await select(id)
        } catch { show(error) }
    }
    func cancelSelected() async {
        guard let store, let id = selectedID, !busy else { return }
        draftChanged()
        busy = true; defer { busy = false }
        await draftWrite?.value
        guard ensureDraftSaved(id) else { return }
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
    func createNotebook(_ name: String, parentGroupID: UUID? = nil) async -> NotebookChoice? {
        guard let store, !busy else { return nil }
        errorMessage = nil
        do { let notebook = try await store.createNotebook(name: name, parentGroupID: parentGroupID); try await refresh(); return notebook }
        catch { show(error); return nil }
    }
    func changeTags(_ operation: TagOperation?, resume: Bool = false) async {
        guard let store, !busy else { return }
        if !resume { draftChanged(); await draftWrite?.value; guard ensureDraftSaved(selectedID) else { return } }
        errorMessage = nil; tagStatus = nil
        busy = true; defer { busy = false }
        do {
            let report: TagMutationReport
            if resume { report = try await store.resumeTagChanges() }
            else if let operation { report = try await store.performTagOperation(operation) }
            else { return }
            tagStatus = report.message
            try await refresh()
            if let selected { draft = selected.approved ?? selected.editableFields }
        } catch { show(error) }
    }
    func organizeNotebooks(_ action: NotebookOrganizationAction) async -> Bool {
        guard let store, !busy else { return false }
        errorMessage = nil
        do { try await store.organizeNotebooks(action); try await refresh(); return true }
        catch { show(error); return false }
    }
    func groupNotebookIDs(_ destination: String) -> Set<UUID>? {
        guard destination.hasPrefix("group:"), let id = UUID(uuidString: String(destination.dropFirst(6))) else { return nil }
        return notebookCatalog.descendantNotebookIDs(of: id)
    }
    func renameNotebook(_ id: UUID, name: String) async -> Bool {
        guard let store, !busy else { return false }
        errorMessage = nil
        do { try await store.renameNotebook(id, name: name); try await refresh(); return true }
        catch { show(error); return false }
    }
    func moveApproved(_ record: DocumentMetadata, to notebookID: UUID?) async -> Bool {
        guard let store, !busy else { return false }
        errorMessage = nil
        busy = true; defer { busy = false }
        do {
            try await store.moveApprovedDocument(record.id, to: notebookID, expectedRevision: record.revision.id)
            try await refresh()
            if selectedID == record.id { await select(record.id) }
            return true
        } catch { show(error); return false }
    }
    func notebookLabel(_ choice: NotebookChoice) -> String { notebookLabels[choice.id] ?? choice.name }
    func notebookCount(_ id: UUID) -> Int {
        notebookCounts[id, default: 0]
    }
    func previewCleanup() async {
        guard let store, !busy else { return }
        do { cleanupPreview = try await store.cleanupPreview() } catch { show(error) }
    }
    func thumbnailURL(_ id: UUID) async -> URL? { try? await store?.documentURL(id) }
    func revealLibrary() {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: rootPath)])
    }
    private func ensureDraftSaved(_ id: UUID?) -> Bool {
        guard let id else { return true }
        let dirty = loadedID == id && loadedDraftBase?.hasEdits(draft) == true
        guard failedDraftID == id || dirty else { return true }
        errorMessage = retainedDraftMessage
        return false
    }

    private func show(_ error: Error) {
        transientCatalogError=nil
        if case .pending(let detail) = error as? LibraryStorageError,
           detail == "Checking the library’s catalogs and deletion/conflict state. Cached documents remain readable; retry editing after synchronization." {
            transientCatalogError=(libraryID,error.localizedDescription)
        }
        if let error = error as? TagManagementError { errorMessage = error.localizedDescription }
        else if let error = error as? AIConfigurationError { errorMessage = error.localizedDescription }
        else if let error = error as? NotebookError { errorMessage = error.localizedDescription }
        else if let error = error as? LibraryError { errorMessage = error.localizedDescription }
        else if let error = error as? PDFExtractionError { errorMessage = error.localizedDescription }
        else if error is MetadataCodingError { errorMessage = "Metadata could not be safely decoded. Files have been preserved." }
        else if let storage = error as? LibraryStorageError { errorMessage = storage.localizedDescription }
        else { let value = error as NSError; errorMessage = "The operation failed (\(value.domain), code \(value.code)). Files are retained. Retry after checking storage access and synchronization." }
    }
}

#if DEBUG
/// Explicit unavailable-provider seam, restricted to UUID-isolated UI test libraries.
private struct UnavailableUITestProvider: LocalAIProvider {
    func readiness() async -> ModelReadiness { .init(isAvailable: false, message: "On-device AI unavailable (isolated UI test)") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { .init(readiness: await readiness(), outcome: "Unavailable") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport { await runSyntheticDiagnostic() }
}
#endif


extension LibraryViewModel {
    private func publishSynchronization(_ status:LibrarySynchronizationStatus) {
        startupEstimate.observe(phase:status.phase,processed:status.processed,total:status.total,writable:status.writable,at:ProcessInfo.processInfo.systemUptime)
        if libraryWritable != status.writable { libraryWritable=status.writable }
        if !libraryWritable { startupStatus=status }
        guard status.phase != lastSyncPhase || Date().timeIntervalSince(lastSyncProgress) >= 1 else { return }
        lastSyncPhase=status.phase; lastSyncProgress=Date()
        let message=status.message+(status.total > 0 ? " (\(status.processed)/\(status.total))" : "")
        if storageMessage != message { storageMessage=message }
    }
    private func startCaptureMonitoring() {
        startBackgroundText()
        guard captureTask == nil else { return }
        captureTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    if let store=self.store {
                        // Routine polling must not publish transient checking/indexing
                        // phases to the entire workspace: that redraws native menus
                        // while the user is tracking a context or sort choice. Refresh
                        // below publishes final changes/warnings only. Explicit Reload
                        // retains its progress callback.
                        _ = await store.reconcileIndexed(progress:{ [weak self] status in Task { @MainActor in
                            guard let self,self.store === store else { return }
                            // Only startup/readiness changes redraw the window; routine progress stays quiet.
                            if !self.libraryWritable || self.libraryWritable != status.writable { self.publishSynchronization(status) }
                        } })
                        try await self.refresh()
                        if self.captureService == nil, try await store.snapshot().synchronization.writable {
                            self.captureService=try await FolderCaptureService.open(store:store,changed:{ [weak self] in Task { @MainActor in try? await self?.refresh() } })
                        }
                    }
                } catch { self.storageMessage=error.localizedDescription }
                if let service=self.captureService {
                    do { _ = try await service.scan() } catch { self.captureMessage=error.localizedDescription }
                    let next=await service.snapshot()
                    if self.captureSnapshot?.state.revision != next.state.revision || self.captureSnapshot?.statuses.mapValues(\.message) != next.statuses.mapValues(\.message) { self.captureSnapshot=next }
                }
                do { try await Task.sleep(for:.seconds(3)) } catch { return }
            }
        }
    }
    func preparePrintCapture() async throws {
        guard let captureService,let libraryID else { throw LibraryError.closed }
        let folder=PrintCapture.folder(libraryID)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        if !(await captureService.snapshot()).state.folders.contains(where:{ $0.displayPath == folder.path }) {
            try await captureService.addFolder(name:"Print to DocVault",url:folder)
            let snapshot=await captureService.snapshot()
            if let added=snapshot.state.folders.first(where:{ $0.displayPath == folder.path }) {
                try await captureService.setOption(folderID:added.id,option:.ocr(true))
                try await captureService.setOption(folderID:added.id,option:.ai(true))
            }
        }
        captureSnapshot=await captureService.snapshot()
    }
    func addCaptureFolder(name:String,url:URL) async {
        guard let captureService else { return }
        do { try await captureService.addFolder(name:name,url:url); captureMessage = nil; captureSnapshot = await captureService.snapshot() }
        catch { captureMessage = error.localizedDescription }
    }
    func changeCaptureFolder(_ id:UUID,option:CaptureFolderOption) async {
        guard let captureService else { return }
        do { try await captureService.setOption(folderID:id,option:option); captureMessage = nil; captureSnapshot = await captureService.snapshot() }
        catch { captureMessage = error.localizedDescription }
    }
    func removeCaptureFolder(_ id:UUID) async {
        guard let captureService else { return }
        do { try await captureService.removeFolder(id); captureSnapshot = await captureService.snapshot() }
        catch { captureMessage = error.localizedDescription }
    }
    func scanCaptureNow() async {
        guard let captureService, !captureChecking else { return }
        captureChecking = true; defer { captureChecking = false }
        do { _ = try await captureService.scan(forceVerification:true); captureMessage = "Folder check requested. Files need stable observations before capture."; captureSnapshot = await captureService.snapshot() }
        catch { captureMessage = error.localizedDescription }
    }
    func retryFolderCapture(_ id:UUID) async {
        guard let captureService else { return }
        do { try await captureService.retryCapture(id); captureSnapshot = await captureService.snapshot() }
        catch { captureMessage = error.localizedDescription }
    }
}

extension LibraryViewModel {
    func importPrepared(_ prepared: PreparedPDF, retainDuplicate: Bool = false) async throws {
        guard let store else { throw LibraryError.invalidState }
        let record = try await store.importPreparedPDF(prepared,retainDuplicate:retainDuplicate)
        try await refresh()
        // Do not replace or flush the current review draft; the user selects the new Inbox record explicitly.
        guard record.approved == nil else { throw LibraryError.invalidState }
    }
}

extension LibraryViewModel {
    func fullTextMatches(_ query:String) async -> Set<UUID>? {
        guard let store, !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        do { let ids = try await store.search(query); searchMessage = nil; return ids }
        catch { searchMessage = "Full-text search unavailable; showing filename/title matches. Rebuild Search Index from Library Tools."; return nil }
    }
    func rebuildSearch() async {
        guard let store else { return }
        do { try await store.synchronizeSearchIndex(rebuild:true); searchMessage = "Local search index rebuilt."; snapshotVersion += 1 }
        catch { searchMessage = error.localizedDescription }
    }
    func richNotePreview(_ id:UUID,original:Bool=false) async throws -> RichNotePreview { guard let store else { throw LibraryError.closed }; return try await store.richNotePreview(id,original:original,inlinePDFs:true,editingSupport:!original) }
    func inlineDraft(_ id:UUID) async throws -> InlineNoteDraft? { try await store?.inlineDraft(id) }
    func retainInlineDraft(_ id:UUID,_ draft:InlineNoteDraft) async throws { guard let store else { throw LibraryError.closed };try await store.retainInlineDraft(id,draft:draft) }
    func clearInlineDraft(_ id:UUID) async throws { try await store?.removeInlineDraft(id) }
    func inlinePreview(_ id:UUID,enml:String) async throws -> RichNotePreview { guard let store else { throw LibraryError.closed };return try await store.richNotePreview(id,inlinePDFs:true,draftENML:enml,editingSupport:true) }
    func editableNote(_ id:UUID) async throws -> RichNoteDocument { guard let store else { throw LibraryError.closed }; return try await store.editableNote(id) }
    func noteAsset(_ id:UUID,assetID:UUID) async throws -> (Data,String,String) { guard let store else { throw LibraryError.closed }; return try await store.richNoteAsset(id,assetID:assetID) }
    func noteContent(_ id:UUID) async throws -> SafeNoteContent { guard let store else { throw LibraryError.closed }; return try await store.noteContent(id) }
    func addNoteAttachment(_ asset:RichNoteAsset,to id:UUID,library:UUID?) async throws {
        guard let store,!busy,libraryID == library,selectedID == id else { throw LibraryError.invalidState }
        if let flush=inlineFlush,!(await flush()) { throw LibraryStorageError.pending("Keep the current note open until its draft is retained.") }
        let record=try await store.document(id)
        guard ![.processing,.cancelled,.trashed].contains(record.status) else { throw LibraryError.invalidState }
        let draft=try await store.inlineDraft(id)
        guard draft == nil || draft?.revision == record.revision.id else { throw LibraryError.staleRevision }
        let document:RichNoteDocument
        if let draft { document=draft.document } else { document=try await store.editableNote(id) }
        let updated=try RichNoteEditing.adding(asset,to:document,pdfCommentary:record.sourceFormat == "pdf" && record.migration == nil)
        guard libraryID == library,selectedID == id else { throw LibraryError.staleRevision }
        await select(nil)
        guard selectedID == nil else { throw LibraryError.staleRevision }
        busy=true;defer { busy=false }
        do {
            let title=record.importSource == "native-note" && record.status == .awaitingReview ? (draft?.title?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty == false ? draft!.title! : record.displayTitle) : nil
            _ = try await store.saveNote(id,text:updated.text,expectedRevision:record.revision.id,rich:updated,title:title)
            try await store.removeInlineDraft(id)
            try await refresh();if selectedID == nil { await select(id) }
        } catch { if selectedID == nil { await select(id) };throw error }
    }
    func beginWorkspaceNote(notebookID:UUID?) async -> Bool {
        guard let store,canCreateNote else { return false }
        do {
            if let flush=inlineFlush,!(await flush()) { return false }
            draftChanged();await draftWrite?.value
            guard ensureDraftSaved(selectedID) else { return false }
            let record=try await store.createNote(title:"Untitled note",text:"",rich:.init(enml:"<en-note><p><br/></p></en-note>",text:""),notebookID:notebookID)
            newWorkspaceNoteID=record.id
            try await refresh();await select(record.id)
            return selectedID == record.id
        } catch { show(error);return false }
    }
    func writeNote(id:UUID?,title:String,text:String,revision:UUID?,rich:RichNoteDocument?=nil) async throws {
        guard let store else { throw LibraryError.closed }
        let saved:DocumentMetadata
        if let id, let revision { let nativeDraft=document(id).map { $0.importSource == "native-note" && $0.status == .awaitingReview } ?? false
            saved = try await store.saveNote(id,text:text,expectedRevision:revision,rich:rich,title:nativeDraft ? title : nil) }
        else { saved = try await store.createNote(title:title,text:text,rich:rich) }
        try await refresh(); await select(saved.id)
    }
    func exportPrimaryPDF(_ id:UUID) async throws -> URL {
        guard let store else { throw LibraryError.closed }
        let record=try await store.document(id)
        guard record.sourceFormat == "pdf",record.migration == nil else { throw LibraryError.invalidState }
        let source=try await store.documentURL(id),data=try Data(contentsOf:source)
        guard (SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()) == record.sha256 else { throw LibraryError.integrityFailure }
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let target=folder.appendingPathComponent(FilenamePolicy.sanitize(record.originalFilename,fileExtension:"pdf"))
        try data.write(to:target,options:.atomic);return target
    }
    func exportNoteAsset(_ id:UUID,assetID:UUID) async throws -> URL {
        let (data,mime,name)=try await noteAsset(id,assetID:assetID)
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-Attachment-\(UUID())")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let ext=UTType(mimeType:mime)?.preferredFilenameExtension ?? "bin"
        let url=folder.appendingPathComponent(FilenamePolicy.sanitize(name.isEmpty ? "Attachment" : name,fileExtension:ext))
        try data.write(to:url,options:.withoutOverwriting)
        guard try LocalLibraryStore.checksum(of:url) == SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() else { try? FileManager.default.removeItem(at:folder);throw LibraryError.integrityFailure };return url
    }
    func portableNote(_ id:UUID) async throws -> Data {
        guard let store else { throw LibraryError.closed }
        return try await store.exportPortableNote(id)
    }
    func noteAttachment(_ id:UUID,index:Int,export:Bool = false) async throws -> URL {
        guard let store else { throw LibraryError.closed }
        if export { return try await store.exportAttachment(id,index:index) }; return try await store.attachmentURL(id,index:index)
    }
}

extension LibraryViewModel {
    func useProductionLibrary(_ url:URL,allowTest:Bool = false) async throws {
        if let flush=inlineFlush,!(await flush()) { throw LibraryStorageError.pending("Retain the current note draft before switching libraries.") }
        #if DEBUG
        if !allowTest { throw LibraryStorageError.invalid("Development builds cannot open production libraries. Use the installed Release application.") }
        guard try LibraryStorageService.descriptor(at:url).kind?.isProduction != true else { throw LibraryError.unsuitableRoot }
        #endif
        guard !busy, !importBusy, processingID == nil, !storageBusy else { throw LibraryStorageError.pending("Finish active operations before switching libraries.") }
        draftChanged(); await draftWrite?.value
        guard ensureDraftSaved(selectedID) else { throw LibraryError.staleRevision }
        if store?.root.standardizedFileURL == url.standardizedFileURL { return }
        let bookmark = try url.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil)
        var stale = false
        let resolved = try URL(resolvingBookmarkData:bookmark,options:[.withSecurityScope,.withoutUI],relativeTo:nil,bookmarkDataIsStale:&stale)
        _ = resolved.startAccessingSecurityScopedResource()
        let replacement:LocalLibraryStore
        do {
            if !allowTest, try LibraryStorageService.descriptor(at:resolved).kind?.isProduction != true { throw LibraryStorageError.invalid("Choose a production DocVault library.") }
            replacement = try await LocalLibraryStore.openIndexed(at:resolved)
        }
        catch { resolved.stopAccessingSecurityScopedResource(); throw error }
        storageBusy = true; defer { storageBusy = false }
        backgroundTask?.cancel();await store?.stopBackgroundTextWork();await backgroundTask?.value;backgroundTask=nil;backgroundText=nil;backgroundWarnings=[]
        captureTask?.cancel(); await captureTask?.value; captureTask = nil
        await captureService?.shutdown(); captureService = nil; await store?.close()
        libraryAccessURL?.stopAccessingSecurityScopedResource(); libraryAccessURL = resolved
        store = replacement; selectedID = nil; loadedID = nil; loadedDraftBase = nil; previewURL = nil; extraction = nil; analysisRun = nil; draft = .init(filename:"")
        rootPath = resolved.path; captureSnapshot = nil
        if allowTest { WorkspacePreferences.store.removeObject(forKey:Self.productionBookmarkKey) } else { WorkspacePreferences.store.set(bookmark,forKey:Self.productionBookmarkKey) }
        backupMessage = "No backup has been created for this library in this session."
        try await refresh()
        startCaptureMonitoring()
        storageMessage = "Opened \(libraryLabel). Folder sharing and access permissions are managed in Finder/iCloud."
    }
    func reloadProductionLibrary() async {
        guard let store, !savingDraft, draft == selected?.editableFields || selected == nil else { storageMessage = "Save or preserve your review draft before reloading. It was not discarded."; return }
        storageMessage="Reloading synchronized changes in background; indexed notes and drafts are retained."
        do {
            _ = await store.reconcileIndexed(adoptForWriting:true,progress:{ [weak self] status in Task { @MainActor in if self?.store === store { self?.publishSynchronization(status) } } })
            try await refresh()
        }
        catch { storageMessage = error.localizedDescription }
    }
    func createProductionLibrary(at url:URL,kind:LibraryStorageKind) async {
        #if DEBUG
        storageMessage = "Create production libraries using the installed Release application."; return
        #endif
        do { try LibraryStorageService.create(at:url,kind:kind); try await useProductionLibrary(url) }
        catch { storageMessage = error.localizedDescription }
    }
    func transferTestLibrary(to url:URL,kind:LibraryStorageKind) async {
        #if DEBUG
        storageMessage = "Production transfer requires the installed Release application."; return
        #endif
        guard let store, !storageBusy, !busy else { return }
        storageBusy = true; defer { storageBusy = false }
        draftChanged(); await draftWrite?.value
        guard ensureDraftSaved(selectedID) else { storageMessage = "Draft must be saved before a production copy."; return }
        do { let copied = try await store.copyTestLibrary(toNewProduction:url,kind:kind); storageMessage = "Verified production copy created at \(copied.path). Source unchanged; open the copy explicitly." }
        catch { storageMessage = error.localizedDescription }
    }
    func createBackup(in destination:URL) async {
        guard let store, !storageBusy else { return }; storageBusy = true; defer { backupOperation = UUID(); storageBusy = false }
        draftChanged(); await draftWrite?.value
        guard ensureDraftSaved(selectedID) else { backupMessage = "Draft must be saved before backup."; return }
        let operation = UUID(); backupOperation = operation
        backupMessage = "Checking downloads and backup integrity…"
        do { let url = try await store.backup(to:destination,progress:{ [weak self] value in Task { @MainActor in if self?.backupOperation == operation && self?.storageBusy == true { self?.backupMessage = value } } }); backupMessage = "Complete — verified versioned backup: \(url.path)" }
        catch { backupMessage = "Backup NOT complete: \(error.localizedDescription). Partial copies are retained; retry after synchronization/access is restored." }
    }
    func verifyBackup(_ url:URL) async {
        guard !storageBusy else { return }; storageBusy = true; defer { storageBusy = false }
        do { let manifest = try await Task.detached { try LibraryBackupService.verify(url) }.value; backupMessage = "Verified \(manifest.files.count) files in backup \(manifest.id)." }
        catch { backupMessage = "Verification failed: \(error.localizedDescription)" }
    }
    func restoreBackup(_ backup:URL,to target:URL,kind:LibraryStorageKind) async {
        #if DEBUG
        backupMessage = "Production restore requires the installed Release application."; return
        #endif
        guard !storageBusy else { return }; storageBusy = true; defer { storageBusy = false }
        do { let result = try await Task.detached { try LibraryBackupService.restore(backup,toNewLibrary:target,kind:kind) }.value; backupMessage = "Restored verified files into a separate library: \(result.path). Active library unchanged; open the restored library explicitly." }
        catch { backupMessage = "Restore failed; active library unchanged: \(error.localizedDescription)" }
    }
}

extension LibraryViewModel {
    func useLocalTestLibrary() async {
        do {
            var root = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("DocVault")
            if let id = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString:id) != nil { root.appendPathComponent("UITestLibraries/"+id) }
            else { root.appendPathComponent(Self.defaultLibraryFolder) }
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            try await useProductionLibrary(root,allowTest:true)
        } catch { storageMessage = error.localizedDescription }
    }
}

extension LibraryViewModel {
    func reviewMetadataConflict(_ id:UUID) async throws -> MetadataConflictRecoveryPlan {
        guard let store, !busy, !storageBusy, processingID == nil else { throw LibraryError.invalidState }
        return try await store.reviewMetadataConflict(id)
    }
    func resolveMetadataAncestors(_ plan:MetadataConflictRecoveryPlan) async {
        guard let store, !busy, !storageBusy else { return }
        storageBusy = true; defer { storageBusy = false }
        do {
            try await store.resolveMetadataAncestors(plan); try await refresh()
            storageMessage = "Verified older conflict versions resolved and retained, including private recovery copies. Originals and drafts preserved. Retry analysis explicitly."
        } catch { storageMessage = error.localizedDescription }
    }
}

extension LibraryViewModel {
    func copyLegacyInboxToLocal(_ id:UUID) async {
        guard let store, !busy, !storageBusy else { return }
        storageBusy = true; defer { storageBusy = false }
        do { try await store.copyLegacyInboxToLocal(id); try await refresh(); storageMessage = "Verified legacy Inbox copy recovered locally. Cloud source remains unchanged. Select the recovered document and retry explicitly." }
        catch { storageMessage = error.localizedDescription }
    }
}

extension LibraryViewModel {
    func notebookMove(_ ids:Set<UUID>) -> NotebookDocumentMove? {
        guard let libraryID, !busy, !storageBusy else { return nil }
        let selected = ids.compactMap { documentsByID[$0] }
        guard selected.count == ids.count, !selected.isEmpty, selected.allSatisfy({ $0.status == .approved }) else { return nil }
        return .init(libraryID:libraryID,items:selected.map { .init(id:$0.id,revision:$0.revision.id) })
    }
    func canMoveDocuments(_ request:NotebookDocumentMove?,to target:UUID?) -> Bool {
        guard !busy, !storageBusy, let request, request.isValid(libraryID:libraryID,documents:documents) else { return false }
        return target == nil || notebooks.contains { $0.id == target }
    }
    func moveDocuments(_ request:NotebookDocumentMove,to target:UUID?) async {
        guard let store, canMoveDocuments(request,to:target) else { errorMessage = "Only current saved documents from this library can be moved. Reload if they changed."; return }
        busy = true; errorMessage = nil; defer { busy = false }
        var successes = 0, failures = 0
        for item in request.items {
            do { try await store.moveApprovedDocument(item.id,to:target,expectedRevision:item.revision); successes += 1 }
            catch { failures += 1 }
        }
        do { try await refresh(); if let id = selectedID { loadedID = nil; await select(id) } } catch { show(error) }
        if failures > 0 { errorMessage = "Assigned \(successes) of \(request.items.count) documents; \(failures) could not move. Files are preserved. Reload changed documents before retrying." }
    }
}

extension LibraryViewModel {
    func prepareTrashAction(_ action:DocumentTrashAction,ids:Set<UUID>,empty:Bool = false) async throws -> [DocumentTrashSelection] {
        guard let store, !busy, !storageBusy else { throw LibraryError.invalidState }
        draftChanged(); await draftWrite?.value
        guard ensureDraftSaved(selectedID) else { throw LibraryError.staleRevision }
        if empty { return try await store.trashSelections(includePendingPurges:true) }
        try await refresh()
        let selected=documents.filter { ids.contains($0.id) }
        guard selected.count == ids.count, !selected.isEmpty, selected.allSatisfy({ $0.status != .processing }) else { throw LibraryError.invalidState }
        return selected.map { .init(id:$0.id,metadataRevision:$0.revision.id,trashRevision:trashRevisions[$0.id]) }
    }
    func changeTrash(_ action:DocumentTrashAction,selections:[DocumentTrashSelection]) async {
        guard let store, !busy else { return }
        busy=true; defer { busy=false }
        do {
            let result=try await store.performTrashAction(action,selections:selections)
            try await refresh()
            if let id=selectedID, selections.contains(where:{ $0.id == id }) { loadedID=nil; await select(nil) }
            if result.failed > 0 || !result.messages.isEmpty { errorMessage="Completed \(result.succeeded) of \(selections.count). " + result.messages.joined(separator:"\n") }
        } catch { show(error) }
    }
    func deleteEmptyNotebook(_ id:UUID) async {
        guard let store,!busy else { return }; busy=true; defer { busy=false }
        do { try await store.deleteEmptyNotebook(id); try await refresh() } catch { show(error) }
    }
}

extension LibraryViewModel {
    func rowPreview(_ record:DocumentMetadata) async -> DocumentPreview? {
        guard let store, let libraryID else { return nil }
        let key=DocumentPreviewSource.identity(libraryID:libraryID,root:store.root,record:record)
        let directory=(await store.localDeviceStateURL() ?? store.root).appendingPathComponent("cache/previews")
        if let cached=await DocumentPreviewCache.shared.cached(key:key,directory:directory) { return cached }
        guard let source=try? await store.previewSource(record.id) else { return nil }
        return await DocumentPreviewCache.shared.preview(source)
    }
}
