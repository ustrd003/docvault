import Foundation
import DocVaultCore

public struct SavedMigrationPlan: Identifiable, Sendable {
    public let id: UUID, libraryRoot: URL, updatedAt: Date, exports: Int, status: String
    public init(id:UUID,libraryRoot:URL,updatedAt:Date,exports:Int,status:String) { self.id = id; self.libraryRoot = libraryRoot; self.updatedAt = updatedAt; self.exports = exports; self.status = status }
}
/// No access to the application's current library: destination is always an explicit isolated store.
public actor ENEXMigrationWizardService {
    public nonisolated let root: URL
    private let store: LocalLibraryStore
    private var plan: ENEXWizardPlan
    private var executing = false
    private var ownsStore = true
    private init(store: LocalLibraryStore, plan: ENEXWizardPlan) { self.store = store; self.root = store.root; self.plan = plan }
    public static func create(baseDirectory: URL, existingIsolatedRoot: URL? = nil) async throws -> ENEXMigrationWizardService {
        let root = existingIsolatedRoot ?? baseDirectory.appendingPathComponent("MigrationTestLibraries/\(UUID())")
        let store = try await LocalLibraryStore.openMigrationTestLibrary(at: root)
        do {
            let plan = ENEXWizardPlan(libraryID: try await store.snapshot().libraryID)
            try await store.saveWizardPlan(plan); return .init(store: store, plan: plan)
        } catch { await store.close(); throw error }
    }
    public static func resume(root: URL, id: UUID) async throws -> ENEXMigrationWizardService {
        let store = try await LocalLibraryStore.openMigrationTestLibrary(at: root)
        do { return .init(store: store, plan: try await store.readWizardPlan(id: id)) }
        catch { await store.close(); throw error }
    }
    public static func savedPlans(baseDirectory: URL) -> [SavedMigrationPlan] {
        let directory = baseDirectory.appendingPathComponent("MigrationTestLibraries"), fm = FileManager.default
        var result: [SavedMigrationPlan] = []
        for root in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? [] {
            guard UUID(uuidString: root.lastPathComponent) != nil, (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
            let folder = root.appendingPathComponent("wizard-plans")
            guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
            for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? [] {
                guard file.pathExtension == "json", UUID(uuidString:file.deletingPathExtension().lastPathComponent) != nil,
                      (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
                let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
                if let data = try? Data(contentsOf:file), let plan = try? decoder.decode(ENEXWizardPlan.self,from:data), plan.schemaVersion == 1 {
                    result.append(.init(id: plan.id, libraryRoot: root, updatedAt: plan.updatedAt, exports: plan.exports.count, status: plan.status))
                }
            }
        }
        return result.sorted { $0.updatedAt > $1.updatedAt }
    }
    public func currentPlan() -> ENEXWizardPlan { plan }
    public func catalog() async throws -> LibrarySnapshot { try await store.snapshot() }
    public static func production(store: LocalLibraryStore, destinationLibraryID: UUID, resume id: UUID? = nil) async throws -> ENEXMigrationWizardService {
        try await store.authorizeProductionMigration(destinationLibraryID:destinationLibraryID)
        do {
            let plan: ENEXWizardPlan
            if let id { plan = try await store.readWizardPlan(id:id) }
            else { plan = ENEXWizardPlan(libraryID:destinationLibraryID); try await store.saveWizardPlan(plan) }
            let service = ENEXMigrationWizardService(store:store,plan:plan)
            await service.borrowStore(); return service
        } catch { await store.endProductionMigration(); throw error }
    }
    public static func activeImport(store:LocalLibraryStore,resume id:UUID? = nil) async throws -> ENEXMigrationWizardService {
        let libraryID=try await store.snapshot().libraryID
        try await store.authorizeActiveLibraryImport(destinationLibraryID:libraryID)
        do {
            var plan:ENEXWizardPlan
            if let id { plan=try await store.readWizardPlan(id:id) }
            else { plan=ENEXWizardPlan(libraryID:libraryID); plan.simpleImport=true; try await store.saveWizardPlan(plan) }
            let service=ENEXMigrationWizardService(store:store,plan:plan); await service.borrowStore(); return service
        } catch { await store.endProductionMigration(); throw error }
    }
    private var sessionID:UUID? { plan.simpleImport == true ? plan.id : nil }
    private func borrowStore() { ownsStore = false }
    public func close() async { if ownsStore { await store.close() } else { await store.endProductionMigration() } }
    private func save() async throws { plan.updatedAt = Date(); try await store.saveWizardPlan(plan) }
    public static func sourceFiles(in directory: URL) throws -> [URL] {
        let fm = FileManager.default
        guard directory.isFileURL, (try directory.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else { throw LibraryError.unsafePath }
        let failed = ExtractionCancellation()
        guard let iterator = fm.enumerator(at:directory,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{ _,_ in failed.cancel(); return true }) else { throw LibraryError.invalidState }
        var urls: [URL] = []
        for case let url as URL in iterator where url.pathExtension.lowercased() == "enex" {
            let values = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
            if values.isRegularFile == true && values.isSymbolicLink != true { urls.append(url) }
        }
        guard !failed.isCancelled else { throw ENEXInspectionError.invalid("Some export folders could not be read. Choose readable files explicitly; none were silently omitted.") }
        return urls.sorted { $0.path < $1.path }
    }
    public func addSources(_ urls: [URL], cancelled: @escaping @Sendable () -> Bool = { false }) async throws {
        guard !plan.confirmed, !executing else { throw LibraryError.invalidState }
        for source in urls {
            if cancelled() { break }
            let hash: String
            do { hash = try LocalLibraryStore.checksum(of:source) }
            catch {
                var entry = WizardExportPlan(sourceName:source.lastPathComponent,sha256:"")
                entry.error = "Source could not be read; fingerprint and note count are unknown. Reselect a readable export."
                plan.exports.append(entry); try await save(); continue
            }
            if plan.exports.contains(where: { $0.sha256 == hash }) { throw ENEXInspectionError.invalid("An identical export is already in this plan; its notes remain included once. No distinct notes were discarded.") }
            let index = plan.exports.count
            plan.exports.append(.init(sourceName:source.lastPathComponent,sha256:hash)); try await save()
            do {
                let (_,preview) = try await store.prepareWizardExport(from:source,originalFilename:source.lastPathComponent,sessionID:sessionID,cancelled:cancelled)
                plan.exports[index].preview = preview
                let suggested = String(source.deletingPathExtension().lastPathComponent.prefix(100)).trimmingCharacters(in:.whitespacesAndNewlines)
                let notebook = WizardNotebookProposal(name:suggested.isEmpty ? "Imported notes" : suggested)
                plan.notebooks.append(notebook); plan.exports[index].targetNotebookID = notebook.id
            } catch { plan.exports[index].error = error is CancellationError ? "Preparation cancelled; resume from retained archive or reselect source." : "Export preparation failed: \(error.localizedDescription)" }
            try await save()
        }
    }
    public func retryPreparation(exportID: UUID, cancelled: @escaping @Sendable () -> Bool = { false }) async throws {
        guard !plan.confirmed, !executing, let index = plan.exports.firstIndex(where: { $0.id == exportID }) else { throw LibraryError.invalidState }
        let source = plan.exports[index]
        guard source.sha256.range(of:#"^[a-f0-9]{64}$"#,options:.regularExpression) != nil else { throw LibraryError.unsafePath }
        let (_,preview) = try await store.prepareWizardExport(from:root.appendingPathComponent("migrations/\(source.sha256)/source.enex"),originalFilename:source.sourceName,sessionID:sessionID,cancelled:cancelled)
        plan.exports[index].preview = preview; plan.exports[index].error = nil
        if plan.exports[index].targetNotebookID == nil {
            let notebook = WizardNotebookProposal(name:(source.sourceName as NSString).deletingPathExtension)
            plan.notebooks.append(notebook); plan.exports[index].targetNotebookID = notebook.id
        }
        try await save()
    }
    public func updateDraft(_ draft: ENEXWizardPlan) async throws {
        guard !plan.confirmed, !executing, draft.id == plan.id, draft.libraryID == plan.libraryID else { throw LibraryError.invalidState }
        guard draft.exports.allSatisfy({ candidate in plan.exports.contains { $0.id == candidate.id && $0.sha256 == candidate.sha256 } }) else { throw LibraryError.staleRevision }
        let existing = plan.exports
        plan.exports = draft.exports.map { candidate in
            var item = existing.first { $0.id == candidate.id }!; item.targetNotebookID = candidate.targetNotebookID; item.tagMappings = candidate.tagMappings; item.tagPolicy = candidate.tagPolicy; item.decisions = candidate.decisions; return item
        }
        plan.notebooks = draft.notebooks; plan.groups = draft.groups; plan.step = min(2,max(0,draft.step)); try await save()
    }
    private func validatedCatalog() async throws -> NotebookCatalog {
        let snapshot = try await store.snapshot(); var catalog = snapshot.notebookCatalog
        var remaining = plan.groups
        while !remaining.isEmpty {
            let previous = remaining.count
            for group in remaining where group.parentID == nil || catalog.groups.contains(where: { $0.id == group.parentID }) {
                if let existing = catalog.groups.first(where: { $0.id == group.id }) { guard existing.name == group.name && existing.parentGroupID == group.parentID else { throw LibraryError.staleRevision } }
                else { try catalog.createGroup(name:group.name,parent:group.parentID,id:group.id) }
                remaining.removeAll { $0.id == group.id }
            }
            guard remaining.count < previous else { throw NotebookError.circularGroup }
        }
        let selected = Set(plan.exports.compactMap(\.targetNotebookID))
        for notebook in plan.notebooks where selected.contains(notebook.id) {
            if let existing = catalog.notebooks.first(where: { $0.id == notebook.id }) { guard existing.name == notebook.name && existing.parentGroupID == notebook.parentID else { throw LibraryError.staleRevision } }
            else { try catalog.create(name:notebook.name,id:notebook.id,parentGroupID:notebook.parentID) }
        }
        for entry in plan.exports where entry.preview != nil {
            guard let id = entry.targetNotebookID, catalog.notebooks.contains(where: { $0.id == id }) else { throw LibraryError.invalidMetadata(["Every prepared export needs a confirmed notebook mapping."]) }
            var seen: Set<Data> = []
            for choice in entry.tagMappings {
                guard seen.insert(Data(choice.source.utf8)).inserted, snapshot.tagCatalog.active.contains(where: { $0.id == choice.targetID }) else { throw LibraryError.invalidMetadata(["Tag reconciliation contains a duplicate source or unavailable target."]) }
            }
            if entry.tagPolicy == .requireExplicitMapping {
                guard entry.preview!.sourceTags.allSatisfy({ tag in entry.tagMappings.contains { Data($0.source.utf8) == Data(tag.utf8) } }) else { throw LibraryError.invalidMetadata(["Map every tag or explicitly allow preserving unmapped spellings."]) }
            }
        }
        return catalog
    }
    public func review() async throws -> ENEXWizardPlan {
        guard !plan.confirmed, !plan.exports.isEmpty, plan.exports.contains(where: { $0.preview != nil }) else { throw LibraryError.invalidState }
        for index in plan.groups.indices { plan.groups[index].name = try NotebookCatalog.validatedName(plan.groups[index].name) }
        let selected = Set(plan.exports.compactMap(\.targetNotebookID))
        for index in plan.notebooks.indices where selected.contains(plan.notebooks[index].id) { plan.notebooks[index].name = try NotebookCatalog.validatedName(plan.notebooks[index].name) }
        _ = try await validatedCatalog()
        let exports = plan.exports
        for index in exports.indices {
            let entry = exports[index]
            let overlaps = (entry.preview?.notes ?? []).filter { note in exports.contains { other in other.sha256 != entry.sha256 && (other.preview?.notes.contains { $0.fingerprint == note.fingerprint } ?? false) } }.map(\.id)
            plan.exports[index].preview?.crossExportOverlapOrdinals = overlaps
        }
        plan.step = 2; try await save(); return plan
    }
    public func confirm(destinationLibraryID: UUID) async throws {
        guard !plan.confirmed, plan.step == 2, destinationLibraryID == plan.libraryID else { throw LibraryError.invalidState }
        _ = try await validatedCatalog(); plan.confirmed = true; plan.status = "confirmed"; plan.step = 3; try await save()
    }
    public func deletedNoteOptions() async throws -> [UUID:[MigrationDeletedNote]] {
        var result:[UUID:[MigrationDeletedNote]]=[:]
        for entry in plan.exports { result[entry.id]=try await store.deletedMigrationNotes(hash:entry.sha256,notes:entry.preview?.notes ?? [],includeActiveMatches:plan.simpleImport == true) }
        return result
    }
    public func updateDecisions(exportID: UUID, decisions: ENEXMigrationDecisions) async throws {
        guard !executing, let index = plan.exports.firstIndex(where: { $0.id == exportID }) else { throw LibraryError.invalidState }
        plan.exports[index].decisions = decisions; try await save()
    }
    public func execute(retryFailed: Bool = false, selectedExportHashes:Set<String>? = nil, cancelled: @escaping @Sendable () -> Bool = { false }, progress: @escaping @Sendable (MigrationExecutionProgress) -> Void = { _ in }) async throws -> ENEXWizardReport {
        guard plan.confirmed, !executing else { throw LibraryError.invalidState }
        executing = true; defer { executing = false }
        plan.status = "running"; plan.step = 3; try await save()
        do {
            let validated = try await validatedCatalog()
            var pending = plan.groups
            while !pending.isEmpty {
                let snapshot = try await store.snapshot()
                // Topological catalog order guarantees parents are created first.
                let candidates = pending.filter { group in group.parentID == nil || snapshot.notebookCatalog.groups.contains(where: { $0.id == group.parentID }) }
                guard !candidates.isEmpty else { throw NotebookError.circularGroup }
                for group in candidates { try await store.createWizardGroup(id:group.id,name:group.name,parentID:group.parentID); pending.removeAll { $0.id == group.id } }
            }
            let selected = Set(plan.exports.filter { selectedExportHashes?.contains($0.sha256) ?? true }.compactMap(\.targetNotebookID))
            for notebook in plan.notebooks where selected.contains(notebook.id) {
                let snapshot = try await store.snapshot()
                if !snapshot.notebooks.contains(where: { $0.id == notebook.id }) { _ = try await store.createNotebook(name:notebook.name,id:notebook.id,parentGroupID:notebook.parentID) }
            }
            let total = plan.exports.reduce(0) { $0 + ($1.preview?.notes.count ?? 0) }; var completed = 0
            for index in plan.exports.indices {
                if cancelled() { break }
                let entry = plan.exports[index]
                guard selectedExportHashes?.contains(entry.sha256) ?? true else { continue }
                guard entry.preview != nil, let notebookID = entry.targetNotebookID, let notebook = validated.notebooks.first(where: { $0.id == notebookID }) else { continue }
                let offset = completed
                progress(.init(completed:offset,total:total,stage:"Migrating export \(index+1) of \(plan.exports.count)"))
                do {
                    if retryFailed {
                        let results = try await store.wizardNoteResults(hash:entry.sha256,sessionID:sessionID)
                        let ordinals = Set(results.filter { $0.status == "failed" || $0.status == "unresolved" }.map(\.id))
                        // A new (or prepared-but-interrupted) import has no checkpoint yet.
                        // Only rebuild actual failed entries; executeWizardExport creates
                        // the first checkpoint from the verified prepared source below.
                        if !ordinals.isEmpty {
                            try await store.rebuildWizardUnpublishedNotes(hash:entry.sha256,ordinals:ordinals,sessionID:sessionID,cancelled:cancelled)
                        }
                    }
                    let result = try await store.executeWizardExport(hash:entry.sha256,mapping:.init(notebookID:notebookID,parentGroupID:notebook.parentGroupID,tagPolicy:entry.tagPolicy,tags:entry.tagMappings),decisions:entry.decisions,sessionID:sessionID,cancelled:cancelled,progress:{ value in
                        var update=MigrationExecutionProgress(completed:offset+value.completed,total:total,stage:value.stage)
                        update.noteTitle=value.noteTitle; update.imported=value.imported; update.skipped=value.skipped; update.failed=value.failed; progress(update)
                    })
                    plan.exports[index].latestRun = result; plan.exports[index].error = nil
                } catch { plan.exports[index].error = "Export interrupted or failed: \(error.localizedDescription)" }
                completed += entry.preview?.notes.count ?? 0; try await save()
            }
        } catch { plan.status = "needsAttention"; try await save(); throw error }
        let preliminary = try await report()
        var finalizing=MigrationExecutionProgress(completed:totalNoteCount,total:totalNoteCount,stage:"Finalizing and verifying import")
        finalizing.imported=preliminary.exports.reduce(0) { $0+($1.counts?.imported ?? 0)+($1.counts?.alreadyImported ?? 0) }
        finalizing.skipped=preliminary.exports.reduce(0) { $0+($1.counts?.skipped ?? 0) }
        finalizing.failed=preliminary.exports.reduce(0) { $0+($1.counts?.failed ?? 0)+($1.counts?.unresolved ?? 0) }; progress(finalizing)
        plan.status = cancelled() ? "cancelled" : preliminary.exports.allSatisfy({ $0.status == "complete" && $0.counts?.indexPending != true }) ? "complete" : "needsAttention"
        plan.step = 4; try await save(); return try await report()
    }
    /// Finish derived search only after every published package has reconciled.
    /// Never rerun migration or rewrite note checkpoints for an indexing-only status.
    public func finalizeCompletedSearch() async throws -> ENEXWizardReport {
        guard !executing,plan.confirmed else { throw LibraryError.invalidState }
        executing=true;defer { executing=false }
        let verified=try await report()
        guard verified.continuation == .indexing else { return verified }
        try await store.synchronizeSearchIndex()
        for result in verified.exports {
            guard let index=plan.exports.firstIndex(where:{$0.id == result.id}),var counts=result.counts else { throw LibraryError.invalidState }
            counts.indexPending = !(try await store.searchIndexContainsCurrentRevisions(result.notes.filter{$0.status == "imported"}.map(\.documentID)))
            if counts.indexPending == false { counts.diagnostics.removeAll { $0.hasPrefix("Imported content is retained; its search indexing") || $0.hasPrefix("Search index refresh pending;") } }
            plan.exports[index].latestRun=counts
        }
        let final=try await report();plan.status=final.continuation == .complete ? "complete" : "needsAttention"
        try await save();return try await report()
    }
    private var totalNoteCount:Int { plan.exports.reduce(0) { $0+($1.preview?.notes.count ?? 0) } }
    public func report() async throws -> ENEXWizardReport {
        var exports: [WizardExportReconciliation] = []
        for entry in plan.exports {
            let notes = try await store.wizardNoteResults(hash:entry.sha256,sessionID:sessionID)
            var counts = entry.latestRun
            if !notes.isEmpty {
                var current = ENEXMigrationReconciliation(exportSHA256:entry.sha256,total:notes.count)
                current.imported = min(entry.latestRun?.imported ?? 0,notes.filter { $0.status == "imported" }.count)
                current.alreadyImported = notes.filter { $0.status == "imported" }.count-current.imported
                current.failed = notes.filter { $0.status == "failed" }.count; current.skipped = notes.filter { $0.status == "skipped" }.count
                current.unresolved = current.total-current.imported-current.alreadyImported-current.failed-current.skipped
                current.cancelled = entry.latestRun?.cancelled ?? false; current.indexPending=entry.latestRun?.indexPending; current.diagnostics=entry.latestRun?.diagnostics ?? []; counts = current
            } else if let preview = entry.preview { var current = ENEXMigrationReconciliation(exportSHA256:entry.sha256,total:preview.notes.count); current.unresolved = preview.notes.count; counts = current }
            let status = entry.error != nil ? "failed" : counts.map { $0.failed == 0 && $0.unresolved == 0 && $0.indexPending != true ? "complete" : "needsAttention" } ?? "unprepared"
            exports.append(.init(id:entry.id,sourceName:entry.sourceName,sourceSHA256:entry.sha256,status:status,counts:counts,notes:notes,error:entry.error))
        }
        return .init(planID:plan.id,libraryID:plan.libraryID,status:plan.status,exports:exports)
    }
    public func portableReport() async throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(await report())
    }
}

extension ENEXMigrationWizardService {
    public func exportReport(to destination: URL) async throws {
        guard destination.isFileURL, destination.pathExtension.lowercased() == "json" else { throw LibraryError.unsafePath }
        var ancestor = destination.standardizedFileURL.resolvingSymlinksInPath().deletingLastPathComponent()
        while ancestor.path != "/" {
            if FileManager.default.fileExists(atPath: ancestor.appendingPathComponent(".git").path) || FileManager.default.fileExists(atPath: ancestor.appendingPathComponent("library.json").path) {
                throw ENEXInspectionError.invalid("Save reconciliation reports outside Git checkouts and DocVault library folders.")
            }
            ancestor.deleteLastPathComponent()
        }
        try await portableReport().write(to:destination,options:.atomic)
    }
}
