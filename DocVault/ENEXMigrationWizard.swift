import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DocVaultCore
import DocVaultServices

@MainActor final class ENEXWizardModel: ObservableObject {
    @Published var plan: ENEXWizardPlan?
    @Published var catalog: LibrarySnapshot?
    @Published var report: ENEXWizardReport?
    @Published var deletedNotes:[UUID:[MigrationDeletedNote]] = [:]
    @Published var destination = "Default destination: a new isolated test library. Select the current production library explicitly to migrate there."
    @Published var busy = false
    @Published var message = ""
    @Published var fraction = 0.0
    @Published var stage = ""
    @Published var saved: [SavedMigrationPlan] = []
    private var service: ENEXMigrationWizardService?
    var productionStore: LocalLibraryStore?
    var libraryChanged:(@MainActor (LocalLibraryStore) async -> Void)?
    private var cancellation = ExtractionCancellation()
    private var task: Task<Void,Never>?
    private var base: URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("DocVault") }
    func boot() {
        if let productionStore { Task { do { saved = try await productionStore.savedProductionMigrationPlans().map { .init(id:$0.id,libraryRoot:productionStore.root,updatedAt:$0.updatedAt,exports:$0.exports.count,status:$0.status) } } catch { message = error.localizedDescription } } }
        else { saved = ENEXMigrationWizardService.savedPlans(baseDirectory:base) }
    }
    func useProduction(_ store: LocalLibraryStore) {
        guard !busy else { return }
        perform { [self] in
            try await persist(); await service?.close(); service = nil
            productionStore = store
            let id = try await store.snapshot().libraryID
            service = try await .production(store:store,destinationLibraryID:id); report = nil; try await refresh()
        }
    }
    private func refresh() async throws {
        guard let service else { return }; plan = await service.currentPlan(); catalog = try await service.catalog(); destination = service.root.path; deletedNotes = try await service.deletedNoteOptions()
        if plan?.confirmed == true { report = try await service.report() }
    }
    private func persist() async throws {
        guard let service, let plan else { return }
        if plan.confirmed { for entry in plan.exports { try await service.updateDecisions(exportID:entry.id,decisions:entry.decisions) } }
        else { try await service.updateDraft(plan) }
    }
    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }; busy = true; message = ""; cancellation = ExtractionCancellation()
        task = Task { do { try await action() } catch { message = error.localizedDescription; try? await refresh() }; busy = false; boot() }
    }
    func newPlan(existing: URL? = nil) {
        perform { [self] in try await persist(); await service?.close(); service = nil; plan = nil; productionStore = nil; service = try await .create(baseDirectory:base,existingIsolatedRoot:existing); report = nil; try await refresh() }
    }
    func resume(_ item: SavedMigrationPlan) {
        perform { [self] in try await persist(); await service?.close(); service = nil; plan = nil; if let productionStore { service = try await .production(store:productionStore,destinationLibraryID:try await productionStore.snapshot().libraryID,resume:item.id) } else { service = try await .resume(root:item.libraryRoot,id:item.id) }; report = nil; try await refresh() }
    }
    func chooseDestination() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.message = "Choose only an existing UUID library beneath MigrationTestLibraries. Personal libraries are rejected."
        panel.directoryURL = base.appendingPathComponent("MigrationTestLibraries")
        if panel.runModal() == .OK, let url = panel.url {
            guard url.deletingLastPathComponent().standardizedFileURL == base.appendingPathComponent("MigrationTestLibraries").standardizedFileURL else { message = "Choose an isolated library in this application's MigrationTestLibraries folder so its saved plans remain discoverable after restart."; return }
            newPlan(existing:url)
        }
    }
    func chooseSources(directory: Bool) {
        let panel = NSOpenPanel(); panel.canChooseFiles = !directory; panel.canChooseDirectories = directory; panel.allowsMultipleSelection = !directory
        if !directory { panel.allowedContentTypes = [UTType(filenameExtension:"enex") ?? .xml] }
        guard panel.runModal() == .OK else { return }; let urls = panel.urls
        perform { [self] in
            if service == nil { service = try await .create(baseDirectory:base) }; try await persist()
            let accesses = urls.map { $0.startAccessingSecurityScopedResource() }
            defer { for (index,url) in urls.enumerated() where accesses[index] { url.stopAccessingSecurityScopedResource() } }
            stage = "Inspecting and staging verified source copies…"
            let files = try directory ? ENEXMigrationWizardService.sourceFiles(in:urls[0]) : urls
            guard !files.isEmpty else { throw ENEXInspectionError.invalid("No readable ENEX files were found.") }
            try await service!.addSources(files,cancelled:{ [cancellation] in cancellation.isCancelled }); try await refresh()
        }
    }
    func save(step: Int? = nil, review: Bool = false) {
        if let step { plan?.step = step }
        perform { [self] in try await persist(); if review { _ = try await service?.review() }; try await refresh() }
    }
    func retryPreparation(_ id: UUID) {
        perform { [self] in try await persist(); try await service?.retryPreparation(exportID:id,cancelled:{ [cancellation] in cancellation.isCancelled }); try await refresh() }
    }
    func execute(confirm: Bool = false, retry: Bool = false) {
        perform { [self] in
            try await persist(); guard let service, let plan else { return }
            if confirm { try await service.confirm(destinationLibraryID:plan.libraryID) }
            self.plan = await service.currentPlan(); self.plan?.step = 3; fraction = 0; stage = "Preparing confirmed mapping…"
            do {
                report = try await service.execute(retryFailed:retry,cancelled:{ [cancellation] in cancellation.isCancelled },progress:{ [weak self] progress in
                    Task { @MainActor in self?.fraction = progress.total == 0 ? 0 : Double(progress.completed)/Double(progress.total); self?.stage = progress.stage }
                }); try await refresh()
            } catch {
                if let productionStore { await libraryChanged?(productionStore) }
                throw error
            }
            if let productionStore { await libraryChanged?(productionStore) }
        }
    }
    func authorizeDeleted(_ state:DocumentTrashState) {
        guard var draft=plan else { return }
        for i in draft.exports.indices {
            for note in deletedNotes[draft.exports[i].id] ?? [] where note.state == state {
                if draft.exports[i].decisions.deletedNotes == nil { draft.exports[i].decisions.deletedNotes=[:] }
                draft.exports[i].decisions.deletedNotes?[note.id] = .init(note)
                draft.exports[i].decisions.skipOrdinals.remove(note.id)
            }
        }
        plan=draft; save()
    }
    func cancel() { cancellation.cancel(); stage = "Cancellation requested; verified checkpoints are retained." }
    func exportReport() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.json]; panel.nameFieldStringValue = "DocVault-Migration-Reconciliation.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform { [self] in try await persist(); try await service?.exportReport(to:url); message = "Portable reconciliation report saved." }
    }
    func close() {
        cancel(); let running = task
        Task { [self] in await running?.value; try? await persist(); await service?.close(); service = nil; plan = nil; report = nil; boot() }
    }
}

struct ENEXMigrationWizard: View {
    @ObservedObject var library: LibraryViewModel
    @State private var productionConfirmation = false
    @StateObject private var model = ENEXWizardModel()
    @State private var acknowledged = false
    @State private var confirmation = false
    @State private var deletedConfirmation = false
    @State private var deletedAction:DocumentTrashState = .purged
    @State private var groupName = ""
    @State private var groupParent = ""
    private let steps = ["Select exports","Map destinations","Review plan","Migrate","Reconcile"]
    private var step: Int { model.plan?.step ?? 0 }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Import from Evernote").font(.title2.bold()); Spacer()
                Menu("Resume Saved Plan") { ForEach(model.saved) { item in Button("\(item.updatedAt.formatted(date:.abbreviated,time:.shortened)) · \(item.exports) exports · \(item.status)") { model.resume(item) } } }.disabled(model.busy || model.saved.isEmpty)
                if step < 4 { Button("Export Report…") { model.exportReport() }.disabled(model.busy || (model.plan?.exports.isEmpty ?? true)) }
                Button("New Plan") { model.newPlan() }.disabled(model.busy)
            }
            HStack { ForEach(steps.indices,id:\.self) { index in Text("\(index+1). \(steps[index])").font(.caption.weight(index == step ? .bold : .regular)).foregroundStyle(index == step ? Color.primary : Color.secondary); if index != 4 { Image(systemName:"chevron.right").font(.caption2) } } }
            GroupBox("Destination library") { Text(model.destination).font(.caption).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
            if !model.message.isEmpty { Text(model.message).font(.callout).textSelection(.enabled) }
            if model.busy { ProgressView(value:model.fraction); HStack { Text(model.stage).font(.caption); Spacer(); Button("Cancel") { model.cancel() } } }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if step >= 2 { deletedRecovery }
                    switch step {
                    case 0: selection
                    case 1: mapping
                    case 2: review
                    case 3: execution
                    default: reconciliation
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(2)
            }.disabled(model.busy)
            Divider(); footer
        }.padding(20).frame(minWidth:850,minHeight:620).task { model.libraryChanged = { changed in await library.migrationDidChange(changed) }; model.boot() }.onDisappear { model.close() }
        .confirmationDialog("Use the current production library for migration?",isPresented:$productionConfirmation,titleVisibility:.visible) {
            Button("Use Production Library") { do { model.useProduction(try library.migrationDestination()) } catch { model.message = error.localizedDescription } }
        } message: { Text("Destination: \(library.rootPath). Verify this location. Sources are staged here; final migration still requires mapping review and confirmation.") }
        .confirmationDialog("\(deletedAction == .trashed ? "Restore" : "Reimport") \(deletedCount(deletedAction)) previously deleted notes?",isPresented:$deletedConfirmation,titleVisibility:.visible) {
            Button(deletedAction == .trashed ? "Confirm Restore for All Eligible Notes" : "Confirm Reimport Previously Deleted Notes") { model.authorizeDeleted(deletedAction) }
            Button("Cancel",role:.cancel) { }
        } message: { Text("This saves an explicit decision for all eligible notes in this plan. Restore preserves retained assignments. Reimport creates new document identities from verified archives; deletion history remains. Changes occur only when you run the plan. No active duplicates will be created.") }
        .onChange(of:model.plan?.id) { _,_ in acknowledged = false }
        .onChange(of:model.plan?.step) { _,value in if value == 2 { acknowledged = false } }
        .confirmationDialog("Migrate into the displayed library?",isPresented:$confirmation,titleVisibility:.visible) {
            Button("Confirm and Migrate") { model.execute(confirm:true) }
            Button("Cancel",role:.cancel) { }
        } message: { Text("Only selected sources and confirmed catalog proposals will be migrated. Original ENEX files and unrelated documents remain unchanged. Potential duplicates require explicit decisions.") }
    }
    private func deletedCount(_ state:DocumentTrashState) -> Int { Set(model.deletedNotes.values.flatMap { $0 }.filter { $0.state == state }.map(\.documentID)).count }
    private var deletedRecovery: some View {
        GroupBox("Previously deleted notes") {
            VStack(alignment:.leading,spacing:8) {
                Text("In Trash: \(deletedCount(.trashed)) · Permanently deleted: \(deletedCount(.purged)). They remain skipped unless you explicitly authorize recovery.").font(.caption)
                HStack {
                    Button("Restore Trashed Notes…") { deletedAction = .trashed; deletedConfirmation = true }.disabled(deletedCount(.trashed) == 0)
                    Button("Reimport Previously Deleted Notes…") { deletedAction = .purged; deletedConfirmation = true }.disabled(deletedCount(.purged) == 0)
                }
                Text("Confirmed recovery decisions in this plan: \((model.plan?.exports ?? []).reduce(0) { $0 + ($1.decisions.deletedNotes?.count ?? 0) })").font(.caption)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    private var selection: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Select ENEX files or a directory. Filenames suggest notebook names; you must confirm every mapping. Verified private source copies allow restart without access to originals.")
            HStack { Button("Use Current Production Library…") { productionConfirmation = true }.disabled(!library.libraryKind.isProduction || model.busy || !(model.plan?.exports.isEmpty ?? true)); Button("Choose ENEX Files…") { model.chooseSources(directory:false) }; Button("Choose Export Directory…") { model.chooseSources(directory:true) }; Button("Use Existing Isolated Library…") { model.chooseDestination() }.disabled(!(model.plan?.exports.isEmpty ?? true)) }
            if let plan = model.plan { ForEach(plan.exports) { entry in
                GroupBox(entry.sourceName) { VStack(alignment:.leading) {
                    Text(entry.preview.map { "\($0.notes.count) notes · \($0.sourceTags.count) tags" } ?? "No complete inspection available.")
                    if let error = entry.error { Text(error).font(.caption); Button("Retry Preparation") { model.retryPreparation(entry.id) } }
                    Text("SHA-256: \(entry.sha256)").font(.caption.monospaced()).textSelection(.enabled)
                    Button("Remove from Plan",role:.destructive) { model.plan?.exports.removeAll { $0.id == entry.id }; model.save() }
                }.frame(maxWidth:.infinity,alignment:.leading) }
            } }
        }
    }
    private var mapping: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("No notebooks or groups are created until confirmation. Mapping edits are saved with Save Plan or Continue.").font(.caption)
            GroupBox("Proposed Notebook Groups") {
                VStack(alignment:.leading) {
                    HStack { TextField("Group name",text:$groupName); Picker("Parent",selection:$groupParent) { Text("Root").tag(""); groupOptions }; Button("Add Proposed Group") { model.plan?.groups.append(.init(name:groupName,parentID:UUID(uuidString:groupParent))); groupName = "" }.disabled(groupName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
                    ForEach(Array((model.plan?.groups ?? []).enumerated()),id:\.element.id) { index,group in Text("\(group.name) · \(group.parentID == nil ? "Root" : "Nested group")") }
                }
            }
            ForEach(Array((model.plan?.notebooks ?? []).enumerated()),id:\.element.id) { index,notebook in
                HStack { Text("Proposed notebook").font(.caption); TextField("Notebook name",text:notebookName(index)); Picker("Group",selection:notebookParent(index)) { Text("Root").tag(""); groupOptions } }
            }
            ForEach(Array((model.plan?.exports ?? []).enumerated()),id:\.element.id) { index,entry in
                GroupBox(entry.sourceName) { VStack(alignment:.leading,spacing:10) {
                    if entry.preview == nil { Text("Preparation failed; this export will be reported without a trusted note count.") }
                    else {
                        Picker("Notebook mapping",selection:targetNotebook(index)) {
                            Text("Choose notebook").tag("")
                            ForEach(model.catalog?.notebooks ?? []) { Text($0.classificationName).tag($0.id.uuidString) }
                            ForEach(model.plan?.notebooks ?? []) { Text("Proposed · \($0.name)").tag($0.id.uuidString) }
                        }
                        Toggle("Preserve unmapped tag spellings as distinct tags",isOn:tagPolicy(index))
                        Text("Existing tags can be selected below; new tags are created only under this confirmed preservation policy.").font(.caption)
                        ForEach(Array((entry.preview?.sourceTags ?? []).enumerated()),id:\.offset) { _,tag in
                            Picker(tag,selection:tagTarget(index,tag)) { Text("Unmapped").tag(""); ForEach(model.catalog?.tagCatalog.active ?? []) { Text("\($0.name) [\($0.id.uuidString.prefix(8))]").tag($0.id.uuidString) } }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading) }
            }
        }
    }
    private var groupOptions: some View {
        Group {
            ForEach(model.catalog?.notebookCatalog.groups ?? []) { group in Text(model.catalog?.notebookCatalog.path(to:group.id).map(\.name).joined(separator:" / ") ?? group.name).tag(group.id.uuidString) }
            ForEach(model.plan?.groups ?? []) { Text("Proposed · \($0.name)").tag($0.id.uuidString) }
        }
    }
    private var review: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Review and explicitly confirm the destination and mappings.").font(.headline)
            Text("Estimated total storage: \(ByteCountFormatter.string(fromByteCount:(model.plan?.exports ?? []).reduce(0) { $0+($1.preview?.estimatedBytes ?? 0) },countStyle:.file)). Includes archives, note packages and metadata allowance; not a quota.")
            ForEach(model.plan?.exports ?? []) { entry in
                VStack(alignment:.leading) {
                    Text(entry.sourceName).font(.headline)
                    if let preview = entry.preview { Text("\(preview.notes.count) inspected notes → \(notebookLabel(entry.targetNotebookID))") }
                    else { Text("Note count unknown; this export remains unprepared.") }
                    Text("Potential overlap notes: \(overlapCount(entry)); unresolved candidates will not be discarded.").font(.caption)
                    if let error = entry.error { Text(error).font(.caption) }
                    ForEach((entry.preview?.warnings.keys.sorted()) ?? [],id:\.self) { warning in Text("\(entry.preview?.warnings[warning] ?? 0) × \(warning)").font(.caption) }
                }
            }
            DisclosureGroup("Catalog changes on confirmation") {
                ForEach(model.plan?.groups ?? []) { Text("Create group: \($0.name)") }
                ForEach((model.plan?.notebooks ?? []).filter { proposal in model.plan?.exports.contains { $0.targetNotebookID == proposal.id } ?? false }) { Text("Create notebook: \(notebookLabel($0.id))") }
            }
            Text("Only selected proposed notebooks and the listed proposed groups are created. Existing source titles/content are preserved; no AI, OCR, renaming or classification runs.").font(.caption)
            Toggle("I confirm the displayed destination and notebook/group/tag mappings",isOn:$acknowledged)
        }
    }
    private var execution: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(model.busy ? "Migrating from verified archives…" : "Plan saved. Ready to start or resume.").font(.headline)
            Text("Cancellation takes effect at safe checkpoints. Completed packages are retained; restart the app and use Resume Saved Plan to continue.")
            Text("Status: \(model.plan?.status ?? "draft")")
        }
    }
    private var reconciliation: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Migration status: \(model.report?.status ?? model.plan?.status ?? "unknown")").font(.headline)
            Text("Counts reflect current verified checkpoint state and the latest attempt. Unknown counts are reported explicitly.").font(.caption)
            ForEach(model.report?.exports ?? []) { result in
                GroupBox(result.sourceName) { VStack(alignment:.leading,spacing:8) {
                    if let counts = result.counts { Text("Imported \(counts.imported) · Already imported \(counts.alreadyImported) · Failed \(counts.failed) · Skipped \(counts.skipped) · Unresolved \(counts.unresolved)") }
                    else { Text("Note count unknown; preparation failed or was interrupted.") }
                    Text("Attachments verified: \(result.notes.reduce(0) { $0+$1.verifiedAttachments }) / \(result.notes.reduce(0) { $0+$1.attachments })")
                    if let error = result.error { Text(error).font(.caption) }
                    ForEach(result.notes.filter { $0.status != "imported" }) { note in
                        HStack { Text("Note \(note.id) · \(note.status)"); Picker("Retry decision",selection:decision(result.id,note.id)) { Text("Retry / rebuild unpublished").tag("retry"); Text("Skip explicitly").tag("skip"); Text("Retain overlap as distinct").tag("retain") }.labelsHidden() }
                        ForEach(Array(note.diagnostics.enumerated()),id:\.offset) { _,message in Text(message).font(.caption) }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading) }
            }
            Text("Retry rebuilds only unpublished failed/unresolved packages from verified archives. Published integrity conflicts require repair; unsupported source data can remain unresolved.").font(.caption)
        }
    }
    private var footer: some View {
        HStack {
            if step > 0 && model.plan?.confirmed == false { Button("Back") { model.save(step:step-1) } }
            if model.plan != nil { Button("Save Plan") { model.save() } }
            Spacer()
            switch step {
            case 0: Button("Continue to Mapping") { model.save(step:1) }.disabled(!(model.plan?.exports.contains { $0.preview != nil } ?? false))
            case 1: Button("Review Plan") { model.save(review:true) }
            case 2: Button("Confirm Migration…") { confirmation = true }.disabled(!acknowledged)
            case 3: Button("Resume Migration") { model.execute() }
            default: Button("Export Reconciliation Report…") { model.exportReport() }; Button("Retry / Apply Decisions") { model.execute(retry:true) }
            }
        }.disabled(model.busy)
    }
    private func notebookName(_ index:Int) -> Binding<String> { .init(get:{ model.plan?.notebooks[index].name ?? "" },set:{ model.plan?.notebooks[index].name = $0 }) }
    private func notebookParent(_ index:Int) -> Binding<String> { .init(get:{ model.plan?.notebooks[index].parentID?.uuidString ?? "" },set:{ model.plan?.notebooks[index].parentID = UUID(uuidString:$0) }) }
    private func targetNotebook(_ index:Int) -> Binding<String> { .init(get:{ model.plan?.exports[index].targetNotebookID?.uuidString ?? "" },set:{ model.plan?.exports[index].targetNotebookID = UUID(uuidString:$0) }) }
    private func tagPolicy(_ index:Int) -> Binding<Bool> { .init(get:{ model.plan?.exports[index].tagPolicy == .preserveDistinctSpellings },set:{ model.plan?.exports[index].tagPolicy = $0 ? .preserveDistinctSpellings : .requireExplicitMapping }) }
    private func tagTarget(_ index:Int,_ tag:String) -> Binding<String> { .init(get:{ model.plan?.exports[index].tagMappings.first { Data($0.source.utf8) == Data(tag.utf8) }?.targetID.uuidString ?? "" },set:{ value in model.plan?.exports[index].tagMappings.removeAll { Data($0.source.utf8) == Data(tag.utf8) }; if let id = UUID(uuidString:value) { model.plan?.exports[index].tagMappings.append(.init(source:tag,targetID:id)) } }) }
    private func decision(_ export:UUID,_ ordinal:Int) -> Binding<String> {
        .init(get:{ guard let entry = model.plan?.exports.first(where:{ $0.id == export }) else { return "retry" }; return entry.decisions.skipOrdinals.contains(ordinal) ? "skip" : entry.decisions.retainOverlapOrdinals.contains(ordinal) ? "retain" : "retry" },set:{ value in
            guard let index = model.plan?.exports.firstIndex(where:{ $0.id == export }) else { return }
            model.plan?.exports[index].decisions.skipOrdinals.remove(ordinal); model.plan?.exports[index].decisions.retainOverlapOrdinals.remove(ordinal); model.plan?.exports[index].decisions.retrySkippedOrdinals.insert(ordinal)
            if value == "skip" { model.plan?.exports[index].decisions.skipOrdinals.insert(ordinal) }; if value == "retain" { model.plan?.exports[index].decisions.retainOverlapOrdinals.insert(ordinal) }
        })
    }
    private func notebookLabel(_ id:UUID?) -> String {
        guard let proposed = model.plan?.notebooks.first(where:{ $0.id == id }) else { return model.catalog?.notebooks.first { $0.id == id }?.classificationName ?? "Unmapped" }
        var names = [proposed.name], parent = proposed.parentID, seen: Set<UUID> = []
        while let current = parent, seen.insert(current).inserted {
            if let group = model.plan?.groups.first(where:{ $0.id == current }) { names.append(group.name); parent = group.parentID }
            else if let group = model.catalog?.notebookCatalog.groups.first(where:{ $0.id == current }) { names.append(group.name); parent = group.parentGroupID }
            else { break }
        }
        return names.reversed().joined(separator:" / ")
    }
    private func overlapCount(_ entry:WizardExportPlan) -> Int { (entry.preview?.notes ?? []).filter { note in !note.potentialDuplicates.isEmpty || (model.plan?.exports ?? []).contains { other in other.sha256 != entry.sha256 && (other.preview?.notes.contains { $0.fingerprint == note.fingerprint } ?? false) } }.count }
}
