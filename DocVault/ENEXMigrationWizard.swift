import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

/// Visible import state only. The existing service retains plans/checkpoints internally.
@MainActor final class ENEXImportModel:ObservableObject {
    @Published var notebooks:[NotebookChoice]=[]
    @Published var notebook=""
    @Published var resumablePlans:[ENEXWizardPlan]=[]
    @Published var exports:[WizardExportPlan]=[]
    @Published var targets:[UUID:String]=[:]
    @Published var names:[UUID:String]=[:]
    @Published var sourceName="No file selected"
    @Published var policy="copy"
    @Published var duplicateCount=0
    @Published var trashCount=0
    @Published var busy=false
    @Published var prepared=false
    @Published var finished=false
    @Published var message=""
    @Published var update=MigrationExecutionProgress(completed:0,total:0,stage:"Choose an ENEX file")
    @Published var report:ENEXWizardReport?
    @Published var started:Date?
    private var service:ENEXMigrationWizardService?
    private var plan:ENEXWizardPlan?
    private var store:LocalLibraryStore?
    private weak var library:LibraryViewModel?
    private var cancellation=ExtractionCancellation()
    private var task:Task<Void,Never>?
    private var closeTask:Task<Void,Never>?
    private var deleted:[UUID:[MigrationDeletedNote]]=[:]
    var planIsConfirmed:Bool { plan?.confirmed == true }
    var destination:String { library?.rootPath ?? "" }
    var total:Int { plan.map { $0.exports.reduce(0) { $0+($1.preview?.notes.count ?? 0) } } ?? update.total }
    var imported:Int { report?.exports.reduce(0) { $0+($1.counts?.imported ?? 0)+($1.counts?.alreadyImported ?? 0) } ?? update.imported }
    var skipped:Int { report?.exports.reduce(0) { $0+($1.counts?.skipped ?? 0) } ?? update.skipped }
    var failed:Int { report?.exports.reduce(0) { $0+$1.notes.filter { $0.status == "failed" || $0.status == "unresolved" }.count } ?? update.failed }
    var pending:Int { report?.exports.flatMap(\.notes).filter { !["imported","skipped","failed","unresolved"].contains($0.status) }.count ?? 0 }
    var attachments:Int { report?.exports.flatMap(\.notes).reduce(0) { $0+$1.verifiedAttachments } ?? 0 }
    var fraction:Double? {
        if finished, failed == 0, pending == 0, !(report?.exports.contains { $0.counts?.cancelled == true || $0.counts?.indexPending == true || $0.error != nil } ?? false) { return 1 }
        guard update.stage == "Importing notes" || update.stage == "Verifying attachments", update.total > 0 else { return nil }
        return min(0.94,Double(update.completed)/Double(update.total)*0.94)
    }
    var canImport:Bool { prepared && !busy && !exports.isEmpty && exports.allSatisfy { entry in
        guard let target=targets[entry.id] else { return false }
        return target != "new" || !(names[entry.id] ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    } }
    func attach(_ model:LibraryViewModel) async {
        await closeTask?.value; closeTask=nil
        guard library == nil else { return }; library=model
        do {
            let active=try model.migrationDestination(); store=active
            notebooks=try await active.snapshot().notebooks
            resetPresentation()
            resumablePlans=try await active.savedProductionMigrationPlans().filter { $0.confirmed && $0.status != "complete" }.sorted { $0.updatedAt > $1.updatedAt }
            // Opening the window means a new import. Retained work is never
            // discarded or loaded implicitly; the user chooses Resume explicitly.
        } catch { message=error.localizedDescription }
    }
    private func resetPresentation() {
        plan=nil; exports=[]; targets=[:]; names=[:]; deleted=[:]
        prepared=false; finished=false; report=nil; message=""
        sourceName="No files selected"; notebook=""; policy="copy"
        duplicateCount=0; trashCount=0; started=nil
        update = .init(completed:0,total:0,stage:"Choose ENEX files")
    }
    func resume(_ saved:ENEXWizardPlan) {
        guard !busy,let store else { return }
        busy=true; resetPresentation()
        task=Task {
            defer { busy=false }
            do {
                await service?.close()
                service=try await .activeImport(store:store,resume:saved.id)
                try await load()
            } catch { message=error.localizedDescription }
        }
    }
    func chooseFile() {
        guard !busy, let store else { return }
        let panel=NSOpenPanel(); panel.allowedContentTypes=[UTType(filenameExtension:"enex") ?? .xml]; panel.allowsMultipleSelection=true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }; let urls=panel.urls
        resetPresentation()
        busy=true; library?.importBusy=true; started=Date(); cancellation=ExtractionCancellation()
        sourceName=urls.map(\.lastPathComponent).joined(separator:", ")
        update = .init(completed:0,total:0,stage:"Reading export and verifying source archive")
        task=Task {
            defer { busy=false; library?.importBusy=false }
            let access=urls.filter { $0.startAccessingSecurityScopedResource() }; defer { access.forEach { $0.stopAccessingSecurityScopedResource() } }
            do {
                await service?.close(); service=nil
                let hashes=try await Task.detached(priority:.utility) { try urls.map { try LocalLibraryStore.checksum(of:$0) } }.value
                let pending=try await store.savedProductionMigrationPlans().filter { $0.simpleImport == true && $0.confirmed && $0.status != "complete" && Set($0.exports.map(\.sha256)) == Set(hashes) }.sorted { $0.updatedAt > $1.updatedAt }.first
                service=try await .activeImport(store:store,resume:pending?.id)
                if pending == nil { try await service?.addSources(urls,cancelled:{ [cancellation] in cancellation.isCancelled }) }
                try await load()
            } catch { message=error.localizedDescription; prepared=false }
        }
    }
    private func load() async throws {
        guard let service else { return }
        let current=await service.currentPlan(); plan=current
        guard let entry=current.exports.first, entry.preview != nil else { throw LibraryStorageError.invalid(current.exports.first?.error ?? "Export preparation did not finish. Select the source file again to retry.") }
        guard current.exports.allSatisfy({ $0.preview != nil }) else { throw LibraryStorageError.invalid("One or more exports could not be prepared. Reselect readable exports; retained archives are preserved.") }
        exports=current.exports
        sourceName=current.exports.map(\.sourceName).joined(separator:", ")
        deleted=try await service.deletedNoteOptions()
        duplicateCount=current.exports.reduce(0) { count,item in count+Set((item.preview?.notes ?? []).filter { !$0.potentialDuplicates.isEmpty }.map(\.id)).union((deleted[item.id] ?? []).map(\.id)).count }
        trashCount=deleted.values.flatMap { $0 }.filter { $0.state == .trashed }.count
        for item in current.exports {
            let proposal=current.notebooks.first { $0.id == item.targetNotebookID }
            targets[item.id]=current.confirmed ? item.targetNotebookID?.uuidString : (proposal == nil ? item.targetNotebookID?.uuidString : "new")
            names[item.id]=proposal?.name ?? (item.sourceName as NSString).deletingPathExtension
        }
        notebook=entry.targetNotebookID?.uuidString ?? ""
        update = .init(completed:0,total:total,stage:"Ready to import")
        prepared=true
        if current.confirmed {
            let verified=try await service.report(); report=verified
            switch verified.continuation {
            case .complete:
                finished=true; message="Import complete. All notes are accounted for; no resume is needed."
            case .indexing:
                message="Notes are imported. Search indexing or finalization remains pending; continuing will not create duplicate notes."
            case .needsAttention:
                message="This saved import needs attention. Review Details before retrying; completed notes are retained."
            case .interrupted:
                message="An unfinished import has notes remaining. Continue safely using its retained destination."
            }
        }
    }
    func run() {
        guard canImport, let service, var draft=plan, let entry=draft.exports.first else { return }
        busy=true; library?.importBusy=true; finished=false; message=""; report=nil; started=Date(); cancellation=ExtractionCancellation()
        task=Task {
            var selected:UUID?; var executed=false
            defer { busy=false; library?.importBusy=false }
            do {
                if !draft.confirmed {
                    draft.groups=[]; draft.notebooks=[]
                    for index in draft.exports.indices {
                        let item=draft.exports[index]
                        let target:UUID
                        if targets[item.id] == "new" {
                            let proposal=WizardNotebookProposal(name:try NotebookCatalog.validatedName(names[item.id] ?? ""))
                            draft.notebooks.append(proposal); target=proposal.id
                        } else {
                            guard let id=UUID(uuidString:targets[item.id] ?? "") else { throw LibraryStorageError.invalid("Select a destination for every export.") }
                            target=id
                        }
                        if index == 0 { selected=target }
                        draft.exports[index].targetNotebookID=target
                        draft.exports[index].tagPolicy = .preserveDistinctSpellings
                        draft.exports[index].decisions.skipOrdinals=[]; draft.exports[index].decisions.deletedNotes=nil
                        let choices=deleted[item.id] ?? []
                        let duplicates=Set((item.preview?.notes ?? []).filter { !$0.potentialDuplicates.isEmpty }.map(\.id)).union(choices.map(\.id))
                        if policy == "skip" { draft.exports[index].decisions.skipOrdinals=duplicates }
                        if policy == "restore" {
                            draft.exports[index].decisions.deletedNotes=Dictionary(uniqueKeysWithValues:choices.filter { $0.state == .trashed }.map { ($0.id,MigrationDeletedDecision($0)) })
                        }
                    }
                    try await service.updateDraft(draft); _ = try await service.review(); try await service.confirm(destinationLibraryID:draft.libraryID)
                } else { selected=entry.targetNotebookID }
                report=try await service.execute(retryFailed:true,cancelled:{ [cancellation] in cancellation.isCancelled },progress:{ [weak self] value in Task { @MainActor in self?.update=value } })
                plan=await service.currentPlan()
                executed=true
                if report?.exports.contains(where:{ $0.counts?.cancelled == true }) == true { message="Import paused. Completed notes are retained; Import continues safely from its checkpoint." }
                else if failed > 0 || report?.exports.contains(where:{ $0.error != nil || $0.counts?.indexPending == true }) == true { message="Some notes need attention. Completed notes are retained; retrying does not create duplicate copies." }
                else { message="Import complete." }
            } catch {
                message="Import paused: "+error.localizedDescription
                report=try? await service.report(); plan=await service.currentPlan()
            }
            update = .init(completed:update.completed,total:update.total,stage:"Refreshing library and destination notebook")
            if let actual=plan?.exports.first?.targetNotebookID { notebook=actual.uuidString }
            if let store { notebooks=(try? await store.snapshot().notebooks) ?? notebooks; await library?.migrationDidChange(store,notebookID:selected) }
            finished=executed
        }
    }
    func cancel() { cancellation.cancel(); message="Stopping at a safe checkpoint; completed notes remain available." }
    func another() {
        guard !busy else { return }
        task=Task { await service?.close(); service=nil; plan=nil; prepared=false; finished=false; report=nil; message=""; sourceName="No file selected"; if let store { notebooks=(try? await store.snapshot().notebooks) ?? notebooks }; chooseFile() }
    }
    func close() {
        cancellation.cancel(); let running=task
        closeTask=Task {
            await running?.value; await service?.close(); service=nil; store=nil; plan=nil
            library?.importBusy=false; library=nil; prepared=false; finished=false
        }
    }
}

struct ENEXMigrationWizard:View {
    @ObservedObject var library:LibraryViewModel
    @StateObject private var model=ENEXImportModel()
    @State private var details=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("Import from Evernote").font(.title2.bold())
            Text("Active library: \(library.rootPath)").font(.caption).textSelection(.enabled)
            if !model.resumablePlans.isEmpty {
                Menu("Resume Saved Import…") {
                    ForEach(model.resumablePlans) { saved in
                        Button(saved.exports.map(\.sourceName).joined(separator:", ")) { model.resume(saved) }
                    }
                }.disabled(model.busy)
            }
            if model.finished {
                Text(model.message).font(.headline)
                Text("\(model.imported) notes imported · \(model.skipped) skipped · \(model.failed) failed")
                Text("\(model.attachments) attachments verified")
                if model.pending > 0 { Text("\(model.pending) notes remain unprocessed; completed notes are retained.").font(.caption) }
            } else {
                HStack { Text(model.sourceName).lineLimit(2); Spacer(); Button("Select ENEX Files…") { model.chooseFile() }.disabled(model.busy) }
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        ForEach(model.exports) { entry in
                            VStack(alignment:.leading,spacing:6) {
                                Text(entry.sourceName).font(.headline)
                                Picker("Destination notebook",selection:Binding(get:{ model.targets[entry.id] ?? "new" },set:{ model.targets[entry.id]=$0 })) {
                                    ForEach(model.notebooks) { Text($0.classificationName).tag($0.id.uuidString) }
                                    Text("Create New Notebook…").tag("new")
                                }.disabled(model.busy || model.planIsConfirmed)
                                if model.targets[entry.id] == "new" {
                                    TextField("Notebook name",text:Binding(get:{ model.names[entry.id] ?? "" },set:{ model.names[entry.id]=$0 })).disabled(model.busy)
                                }
                            }
                        }
                    }
                }.frame(maxHeight:240)
                if model.duplicateCount > 0 {
                    Text("\(model.duplicateCount) possible duplicates or previously deleted notes. Copies are allowed.").font(.callout)
                    Picker("Apply to all duplicates in this file",selection:$model.policy) {
                        Text("Import Anyway — independent copies").tag("copy")
                        Text("Skip duplicates").tag("skip")
                        if model.trashCount > 0 { Text("Restore trashed notes; import other notes as new").tag("restore") }
                    }.disabled(model.busy || model.planIsConfirmed)
                    if model.policy == "restore" { Text("Restored notes retain their original notebook and tags.").font(.caption) }
                }
                if model.prepared, !model.busy { Text("\(model.total) notes · source formatting, tags and attachments preserved. No AI or OCR.").font(.caption) }
                if !model.message.isEmpty { Text(model.message).textSelection(.enabled) }
            }
            if model.busy {
                VStack(alignment:.leading,spacing:8) {
                    OperationProgressView(stage:model.update.stage,completed:model.fraction == nil ? nil : model.update.completed,total:model.update.total)
                    if let title=model.update.noteTitle { Text(title).lineLimit(2) }
                    Text("Imported \(model.update.imported) · Skipped \(model.update.skipped) · Failed \(model.update.failed)").font(.caption)
                    TimelineView(.periodic(from:.now,by:1)) { context in
                        let elapsed=model.started.map { context.date.timeIntervalSince($0) } ?? 0
                        let remaining=model.update.stage == "Importing notes" && model.update.completed >= 3 && model.update.completed < model.update.total ? elapsed/Double(model.update.completed)*Double(model.update.total-model.update.completed) : nil
                        Text("Elapsed \(Int(max(0,elapsed))) s · Remaining: \(remaining.map { "about \(Int($0)) s for notes; final verification follows" } ?? "estimating")").font(.caption)
                    }
                }
            }
            if model.finished, model.failed > 0 || model.pending > 0 || (model.report?.exports.contains { $0.counts?.cancelled == true || $0.counts?.indexPending == true || $0.error != nil } ?? false) { Button("Retry Unfinished Notes") { model.finished=false; model.run() } }
            if model.report != nil {
                DisclosureGroup("Details",isExpanded:$details) {
                    ScrollView { ForEach(model.report?.exports ?? []) { result in
                        if let error=result.error { Text(error).textSelection(.enabled) }
                        ForEach(Array((result.counts?.diagnostics ?? []).enumerated()),id:\.offset) { _,warning in Text(warning).font(.caption).textSelection(.enabled) }
                        ForEach(result.notes.filter { !$0.diagnostics.isEmpty }) { note in Text("Note \(note.id): \(note.diagnostics.joined(separator:"; "))").font(.caption).textSelection(.enabled) }
                    } }.frame(maxHeight:130)
                }
            }
            Spacer(minLength:4)
            HStack {
                if model.busy { Button("Cancel") { model.cancel() } }
                else if model.finished { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction); Button("Import More Files") { model.another() } }
                else { Button("Cancel") { dismiss() }; Spacer(); Button("Import") { model.run() }.keyboardShortcut(.defaultAction).disabled(!model.canImport) }
            }
        }.padding(22).frame(minWidth:620,minHeight:400)
        .task { await model.attach(library) }.onDisappear { model.close() }
        .interactiveDismissDisabled(model.busy)
    }
}
