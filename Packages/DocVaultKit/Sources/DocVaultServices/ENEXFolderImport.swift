import Foundation
import DocVaultCore

/// One-time operator tool orchestration; all publication remains in the migration service.
public enum ENEXFolderImport {
    public struct Source: Sendable { public let url:URL, relativePath:String, groups:[String], notebook:String }
    struct Item:Codable { var hash:String; var planID:UUID }
    struct Ledger:Codable { var schemaVersion=1; var libraryID:UUID; var sourceRoot:String; var items:[String:Item]=[:] }
    public static func discover(_ root:URL) throws -> [Source] {
        let fm=FileManager.default
        guard try root.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]).isDirectory == true,
              try root.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw LibraryError.unsafePath }
        var result:[Source]=[]
        func walk(_ directory:URL,_ groups:[String]) throws {
            for url in try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey],options:[]).sorted(by:{$0.lastPathComponent < $1.lastPathComponent}) {
                let values=try url.resourceValues(forKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey])
                guard values.isSymbolicLink != true else { throw LibraryError.unsafePath }
                if values.isDirectory == true { try walk(url,groups+[try NotebookCatalog.validatedName(url.lastPathComponent)]) }
                else if url.pathExtension.lowercased() == "enex" {
                    guard values.isRegularFile == true else { throw LibraryError.unsafePath }
                    result.append(.init(url:url,relativePath:(groups+[url.lastPathComponent]).joined(separator:"/"),groups:groups,notebook:try NotebookCatalog.validatedName(url.deletingPathExtension().lastPathComponent)))
                }
            }
        }
        try walk(root,[]); return result
    }
    public static func run(sourceRoot:URL,store:LocalLibraryStore,ledgerURL:URL,year:Int? = nil,auditOnly:Bool = false,cancelled:@escaping @Sendable()->Bool = {false},progress:@escaping @Sendable(String)->Void = {_ in}) async throws {
        guard !auditOnly || year != nil else { throw LibraryError.invalidState }
        let inventory=try discover(sourceRoot)
        var sources=inventory
        let snapshot=try await store.snapshot()
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];let decoder=JSONDecoder()
        var ledger:Ledger
        if FileManager.default.fileExists(atPath:ledgerURL.path) {
            ledger=try decoder.decode(Ledger.self,from:Data(contentsOf:ledgerURL))
            guard ledger.schemaVersion == 1,ledger.libraryID == snapshot.libraryID,ledger.sourceRoot == sourceRoot.resolvingSymlinksInPath().path else { throw LibraryError.staleRevision }
        } else { ledger=Ledger(libraryID:snapshot.libraryID,sourceRoot:sourceRoot.resolvingSymlinksInPath().path) }
        func save() throws {
            try FileManager.default.createDirectory(at:ledgerURL.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try encoder.encode(ledger).write(to:ledgerURL,options:.atomic)
            let h=try FileHandle(forWritingTo:ledgerURL);try h.synchronize();try h.close()
        }
        var fingerprints:[String:String]=[:]
        for (i,source) in sources.enumerated() {
            if cancelled() { return }
            fingerprints[source.relativePath]=try LocalLibraryStore.checksum(of:source.url)
            progress("Fingerprinting export \(i+1)/\(sources.count)")
        }
        let allHashes=Set(fingerprints.values)
        guard allHashes.count == sources.count else { throw LibraryStorageError.invalid("Identical exports appear at different source paths. Review their intended notebooks before importing; none were discarded.") }
        if let year {
            struct Decision:Codable { var source:String;var selected:Bool;var dates:ENEXRecency.Result }
            var decisions:[Decision]=[]
            for (index,source) in inventory.enumerated() {
                if cancelled() { return }
                let dates=try ENEXRecency.inspect(source.url,year:year,cancelled:cancelled)
                decisions.append(.init(source:source.relativePath,selected:dates.recentNotes > 0,dates:dates))
                progress("Date audit \(index+1)/\(inventory.count)")
            }
            try FileManager.default.createDirectory(at:ledgerURL.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try encoder.encode(decisions).write(to:ledgerURL.deletingLastPathComponent().appendingPathComponent("recency-\(year).json"),options:.atomic)
            let eligible=Set(decisions.filter(\.selected).map(\.source))
            sources=inventory.filter { eligible.contains($0.relativePath) }
            progress("Selected \(sources.count)/\(inventory.count) exports with a note created or modified in \(year)")
        }
        if auditOnly { progress("Date audit complete; no imports executed");return }
        let eligibleTotal=sources.count
        let eligibleHashes=Set(sources.compactMap { fingerprints[$0.relativePath] })
        var processed=Set<UUID>()
        for (i,source) in sources.enumerated() {
            if cancelled() { return }
            let hash=fingerprints[source.relativePath]!
            let saved=try await store.savedProductionMigrationPlans()
            let matching=saved.filter { $0.confirmed && $0.exports.contains { $0.sha256 == hash } }.sorted { $0.updatedAt > $1.updatedAt }
            if let item=ledger.items[source.relativePath],item.hash != hash { throw LibraryError.staleRevision }
            let prior=ledger.items[source.relativePath]?.planID ?? matching.first?.id
            if let prior,processed.contains(prior) { ledger.items[source.relativePath]=Item(hash:hash,planID:prior);try save();continue }
            let service:ENEXMigrationWizardService
            if let prior { service=try await .activeImport(store:store,resume:prior) }
            else { service=try await .production(store:store,destinationLibraryID:ledger.libraryID) }
            do {
                var plan=await service.currentPlan()
                ledger.items[source.relativePath]=Item(hash:hash,planID:plan.id);try save()
                if !plan.confirmed {
                    if plan.exports.isEmpty { try await service.addSources([source.url],cancelled:cancelled) }
                    plan=await service.currentPlan()
                    if let entry=plan.exports.first,entry.preview == nil { try await service.retryPreparation(exportID:entry.id,cancelled:cancelled);plan=await service.currentPlan() }
                    guard plan.exports.count == 1,plan.exports[0].sha256 == hash,plan.exports[0].preview != nil else { throw LibraryError.invalidState }
                    let catalog=try await store.snapshot().notebookCatalog
                    plan.groups=[];plan.notebooks=[]
                    var parent:UUID?
                    for name in source.groups {
                        let existing=catalog.groups.filter { $0.parentGroupID == parent && $0.name == name }
                        guard existing.count <= 1 else { throw LibraryError.invalidState }
                        if let group=existing.first { parent=group.id }
                        else { let group=WizardGroupProposal(name:name,parentID:parent);plan.groups.append(group);parent=group.id }
                    }
                    let existing=catalog.notebooks.filter { $0.parentGroupID == parent && $0.name == source.notebook }
                    guard existing.count <= 1 else { throw LibraryError.invalidState }
                    if let notebook=existing.first { plan.exports[0].targetNotebookID=notebook.id }
                    else { let notebook=WizardNotebookProposal(name:source.notebook,parentID:parent);plan.notebooks=[notebook];plan.exports[0].targetNotebookID=notebook.id }
                    plan.exports[0].tagPolicy = .preserveDistinctSpellings
                    try await service.updateDraft(plan);_ = try await service.review();try await service.confirm(destinationLibraryID:ledger.libraryID)
                } else {
                    guard plan.exports.allSatisfy({allHashes.contains($0.sha256)}) else { throw LibraryError.invalidState }
                    // Existing explicit mappings may not silently defeat folder replication.
                    let catalog=try await store.snapshot().notebookCatalog
                    for entry in plan.exports where eligibleHashes.contains(entry.sha256) {
                        guard let mappedSource=sources.first(where:{fingerprints[$0.relativePath] == entry.sha256}),
                              let notebook=catalog.notebooks.first(where:{$0.id == entry.targetNotebookID}),
                              catalog.path(to:notebook.parentGroupID).map(\.name) == mappedSource.groups else {
                            throw LibraryStorageError.invalid("An existing confirmed notebook mapping differs from its source folder. Review organization before continuing; no duplicate notes were created.")
                        }
                    }
                }
                progress("Verifying/importing export \(i+1)/\(sources.count)")
                var report=try await service.report()
                report.exports=report.exports.filter { eligibleHashes.contains($0.sourceSHA256) }
                if report.continuation == .indexing { report=try await service.finalizeCompletedSearch() ; report.exports=report.exports.filter { eligibleHashes.contains($0.sourceSHA256) } }
                if report.continuation != .complete {
                    report=try await service.execute(retryFailed:true,selectedExportHashes:eligibleHashes,cancelled:cancelled,progress:{ p in
                        progress("Export \(i+1)/\(eligibleTotal): \(p.stage), notes \(p.completed)/\(p.total), imported \(p.imported), failed \(p.failed)")
                    })
                }
                report.exports=report.exports.filter { eligibleHashes.contains($0.sourceSHA256) }
                let destination=ledgerURL.deletingLastPathComponent().appendingPathComponent("report-\(plan.id).json")
                let reportEncoder=JSONEncoder();reportEncoder.dateEncodingStrategy = .iso8601
                try reportEncoder.encode(report).write(to:destination,options:.atomic)
                guard report.continuation == .complete else { throw LibraryStorageError.invalid("Import has unresolved notes, failures or pending indexing. Retained plan/report must be reviewed before continuing.") }
                processed.insert(plan.id);try save();await service.close()
                progress("Export \(i+1)/\(sources.count) reconciled successfully")
            } catch { await service.close();throw error }
        }
        progress("All \(sources.count) source exports reconciled. Originals retained.")
    }
}
