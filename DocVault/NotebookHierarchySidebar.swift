import SwiftUI
import DocVaultCore

private enum OrganizationEditorAction: Identifiable {
    case group(UUID?), notebook(UUID?), rename(NotebookCatalogEntry), move(NotebookCatalogEntry)
    var id: String { title }
    var title: String {
        switch self {
        case .group: "New Notebook Group"
        case .notebook: "New Notebook"
        case .rename(let entry): entry.isGroup ? "Rename Notebook Group" : "Rename Notebook"
        case .move(let entry): entry.isGroup ? "Move Notebook Group" : "Move Notebook"
        }
    }
}

struct NotebookHierarchySidebar: View {
    @ObservedObject var model: LibraryViewModel
    @Binding var destination: String
    @State private var collapsed: Set<UUID> = []
    @State private var topLevelTargeted=false
    @State private var action: OrganizationEditorAction?
    @State private var deleting: NotebookCatalogEntry?
    private var preferenceKey: String { "workspace.collapsedNotebookGroups." + (model.libraryID?.uuidString ?? "pending") }
    var body: some View {
        Section {
            ForEach(model.notebookCatalog.children(of: nil)) { entry in node(entry) }
        } header: {
            HStack {
                Text("Notebooks").foregroundStyle(Color(nsColor: .labelColor))
                Spacer()
                Menu {
                    Button("New Notebook…") { action = .notebook(nil) }
                    Button("New Notebook Group…") { action = .group(nil) }
                } label: { Image(systemName:"plus") }.menuStyle(.borderlessButton).fixedSize()
                    .help("Create a notebook or Notebook Group").accessibilityLabel("New notebook or group").disabled(model.busy || !model.isOpen)
                Menu {
                    Button(model.notebookCatalog.ordering == .alphabetical ? "✓ Alphabetical" : "Alphabetical") { Task { _ = await model.organizeNotebooks(.ordering(.alphabetical)) } }
                    Button(model.notebookCatalog.ordering == .manual ? "✓ Manual" : "Manual") { Task { _ = await model.organizeNotebooks(.ordering(.manual)) } }
                } label: { Image(systemName: "arrow.up.arrow.down") }.menuStyle(.borderlessButton).fixedSize().help("Notebook Group and notebook ordering")
                    .disabled(model.busy)
            }.padding(.vertical,5).contentShape(Rectangle())
                .background(topLevelTargeted ? Color.accentColor.opacity(0.2) : Color.clear)
                .help("Drop a notebook or Notebook Group on this heading to move it to the top level.")
                .dropDestination(for:String.self) { items,_ in drop(items,parent:nil) } isTargeted: { topLevelTargeted=$0 }
        }
        .onAppear { restoreExpansion() }
        .onChange(of: model.libraryID) { restoreExpansion() }
        .onChange(of: collapsed) { WorkspacePreferences.store.set(collapsed.map(\.uuidString), forKey: preferenceKey) }
        .sheet(item: $action) { action in OrganizationEditor(action: action, model: model) { self.action = nil } }
        .confirmationDialog("Delete empty notebook or Notebook Group?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            if let deleting {
                Button("Delete \(deleting.name)", role: .destructive) { Task { if deleting.isGroup { _ = await model.organizeNotebooks(.deleteGroup(deleting.id)) } else { await model.deleteEmptyNotebook(deleting.id) }; self.deleting = nil } }
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Only an empty group can be deleted. No notebooks or documents will be deleted.") }
    }
    private func restoreExpansion() {
        collapsed = Set((WorkspacePreferences.store.stringArray(forKey: preferenceKey) ?? []).compactMap(UUID.init(uuidString:)))
    }
    private func node(_ entry: NotebookCatalogEntry) -> AnyView {
        if entry.isGroup {
            return AnyView(DisclosureGroup(isExpanded: Binding(get: { !collapsed.contains(entry.id) }, set: { if $0 { collapsed.remove(entry.id) } else { collapsed.insert(entry.id) } })) {
                ForEach(model.notebookCatalog.children(of: entry.id)) { child in node(child) }
            } label: {
                // Keep the group's interactions on its label, not its subtree:
                // otherwise descendant notebooks inherit the parent context menu.
                row(entry).onTapGesture { destination = "group:" + entry.id.uuidString }
                    .contextMenu { menu(entry) }.draggable(payload(entry))
                    .dropDestination(for:String.self) { items,_ in drop(items,parent:entry.id) }
            }.tag("group:" + entry.id.uuidString))
        }
        return AnyView(row(entry).tag(entry.id.uuidString).accessibilityIdentifier("notebook-" + entry.id.uuidString)
            .contextMenu { menu(entry) }.draggable(payload(entry))
            .dropDestination(for: String.self) { items, _ in drop(items, parent: entry.parentGroupID, before: entry.id) })
    }
    private func row(_ entry: NotebookCatalogEntry) -> some View {
        Label {
            HStack {
                Text(rowName(entry)).lineLimit(2).help(entry.isGroup ? entry.name : (model.notebooks.first { $0.id == entry.id }?.classificationName ?? entry.name))
                Spacer()
                Text(entry.isGroup ? model.groupCounts[entry.id, default: 0] : model.notebookCount(entry.id), format: .number).monospacedDigit()
            }
        } icon: { Image(systemName: entry.isGroup ? "folder" : "book.closed") }
            .padding(.vertical,2)
            .help("Saved and pending assignments included; cancelled imports excluded. Drop onto a group to nest; drop onto a notebook to place before it in manual order.")
    }
    private func rowName(_ entry: NotebookCatalogEntry) -> String {
        let duplicate = !entry.isGroup && model.notebookCatalog.notebooks.filter { $0.parentGroupID == entry.parentGroupID && NotebookCatalog.nameKey($0.name) == NotebookCatalog.nameKey(entry.name) }.count > 1
        return duplicate ? entry.name + " · " + entry.id.uuidString : entry.name
    }
    @ViewBuilder private func menu(_ entry: NotebookCatalogEntry) -> some View {
        if entry.isGroup {
            Button("New Notebook Group…") { action = .group(entry.id) }.disabled(model.busy)
            Button("New Notebook…") { action = .notebook(entry.id) }.disabled(model.busy)
        }
        Button("Rename…") { action = .rename(entry) }.disabled(model.busy)
        Button("Move…") { action = .move(entry) }.disabled(model.busy)
        Button("Move to Top Level") { Task { _ = await model.organizeNotebooks(.move(entry.id, isGroup: entry.isGroup, parent: nil, before: nil)) } }.disabled(model.busy || entry.parentGroupID == nil)
        Divider()
        Button("Move Up · Manual Order") { Task { _ = await model.organizeNotebooks(.reorder(entry.id, offset: -1)) } }.disabled(model.busy)
        Button("Move Down · Manual Order") { Task { _ = await model.organizeNotebooks(.reorder(entry.id, offset: 1)) } }.disabled(model.busy)
        if !entry.isGroup {
            Divider()
            if model.documents.contains(where:{ ($0.approved ?? $0.reviewDraft ?? $0.suggested)?.notebookID == entry.id }) {
                Text("Contains assigned documents, including Trash; move them before deleting.").font(.caption)
            }
            Button("Delete Empty Notebook…",role:.destructive) { deleting=entry }.disabled(model.busy || model.documents.contains(where:{ ($0.approved ?? $0.reviewDraft ?? $0.suggested)?.notebookID == entry.id }))
        }
        if entry.isGroup {
            Divider()
            if !model.notebookCatalog.children(of:entry.id).isEmpty { Text("Contains notebooks or groups; move them before deleting.").font(.caption) }
            Button("Delete Empty Group…", role: .destructive) { deleting = entry }
                .disabled(model.busy || !model.notebookCatalog.children(of: entry.id).isEmpty)
        }
    }
    private func payload(_ entry: NotebookCatalogEntry) -> String {
        "docvault-organization:\(model.libraryID?.uuidString ?? ""):" + (entry.isGroup ? "group:" : "notebook:") + entry.id.uuidString
    }
    private func drop(_ items: [String], parent: UUID?, before: UUID? = nil) -> Bool {
        guard !model.busy, items.count == 1 else { return false }
        let values = items[0].split(separator: ":").map(String.init)
        guard values.count == 4, values[0] == "docvault-organization", values[1] == model.libraryID?.uuidString,
              ["group", "notebook"].contains(values[2]), let id = UUID(uuidString: values[3]) else { return false }
        Task { _ = await model.organizeNotebooks(.move(id, isGroup: values[2] == "group", parent: parent, before: before)) }
        return true
    }
}

private struct OrganizationEditor: View {
    let action: OrganizationEditorAction
    @ObservedObject var model: LibraryViewModel
    let close: () -> Void
    @State private var name = ""
    @State private var parent: UUID?
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool
    private var moving: NotebookCatalogEntry? { if case .move(let entry) = action { entry } else { nil } }
    private var renaming: Bool { if case .rename = action { true } else { false } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(moving.map { $0.isGroup ? "Move Notebook Group" : "Move Notebook" } ?? action.title).font(.title2.bold())
            if let moving { Text(moving.name).font(.headline).textSelection(.enabled) }
            if moving == nil { TextField("Name", text: $name).textFieldStyle(.roundedBorder).focused($focused).accessibilityIdentifier("organizationName") }
            if !renaming {
                Picker("Parent Notebook Group", selection: $parent) {
                    Text("Top Level").tag(nil as UUID?)
                    ForEach(model.notebookCatalog.groups.filter { group in
                        guard let moving, moving.isGroup else { return true }
                        return !model.notebookCatalog.path(to: group.id).contains { $0.id == moving.id }
                    }.sorted { groupPath($0.id).localizedStandardCompare(groupPath($1.id)) == .orderedAscending }) { group in
                        Text(groupPath(group.id)).tag(Optional(group.id))
                    }
                }.accessibilityIdentifier("organizationParent")
            }
            Text("Organization changes catalog references only. PDFs, document assignments and review drafts stay unchanged.").font(.callout)
            if let error { Text(error).textSelection(.enabled) }
            HStack {
                Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(moving == nil ? "Save" : "Move") { Task { await save() } }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 430).disabled(busy)
            .task {
                switch action {
                case .group(let id), .notebook(let id): parent = id
                case .rename(let entry), .move(let entry): name = entry.name; parent = entry.parentGroupID
                }
                focused = true
            }
    }
    private func groupPath(_ id: UUID) -> String { model.notebookCatalog.path(to: id).map(\.name).joined(separator: " / ") }
    private func save() async {
        busy = true; defer { busy = false }
        let success: Bool
        switch action {
        case .group: success = await model.organizeNotebooks(.createGroup(name: name, parent: parent))
        case .notebook: success = await model.createNotebook(name, parentGroupID: parent) != nil
        case .rename(let entry):
            success = entry.isGroup ? await model.organizeNotebooks(.renameGroup(entry.id, name: name)) : await model.renameNotebook(entry.id, name: name)
        case .move(let entry): success = await model.organizeNotebooks(.move(entry.id, isGroup: entry.isGroup, parent: parent, before: nil))
        }
        if success { close() } else { error = model.errorMessage }
    }
}
