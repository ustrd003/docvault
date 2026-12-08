import SwiftUI
import DocVaultCore

struct TagSidebar: View {
    @ObservedObject var model: LibraryViewModel
    @Binding var selected: Set<UUID>
    @Binding var match: TagMatchMode
    let manage: () -> Void
    @State private var query = ""
    @AppStorage("workspace.tagsExpanded", store: WorkspacePreferences.store) private var expanded = true
    var body: some View {
        Section {
            DisclosureGroup("Tags", isExpanded: $expanded) {
                TextField("Search tags", text: $query).textFieldStyle(.roundedBorder)
                Picker("Match", selection: $match) { Text("Any").tag(TagMatchMode.any); Text("All").tag(TagMatchMode.all) }.pickerStyle(.segmented)
                ForEach(model.tagCatalog.active.filter { query.isEmpty || $0.name.localizedStandardContains(query) }) { tag in
                    Button {
                        if selected.contains(tag.id) { selected.remove(tag.id) } else { selected.insert(tag.id) }
                    } label: {
                        HStack {
                            Image(systemName: selected.contains(tag.id) ? "checkmark.circle.fill" : "tag")
                            Text(tag.name).lineLimit(2)
                            Spacer(); Text(model.tagCounts[tag.id, default: 0], format: .number)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityValue(selected.contains(tag.id) ? "Selected" : "Not selected")
                }
                if !selected.isEmpty { Button("Clear Tag Filters") { selected = [] } }
                Button("Manage Tags…", action: manage).disabled(model.busy)
            }
        }
    }
}

struct ManageTagsWorkspace: View {
    @ObservedObject var model: LibraryViewModel
    let selectedDocuments: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?
    @State private var query = ""
    @State private var name = ""
    @State private var newName = ""
    @State private var mergeTarget: UUID?
    @State private var pending: PendingTagAction?
    private var tag: TagRecord? { model.tagCatalog.active.first { $0.id == selection } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Manage Tags").font(.title2.bold()); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
            Text("Changes affect tags only. Documents are never deleted. Multi-document operations retain recoverable before/after revisions.").font(.callout)
            if model.tagRecoveryRequired {
                HStack { Text("An interrupted tag operation needs recovery."); Button("Resume") { Task { await model.changeTags(nil, resume: true) } } }
            }
            HStack { TextField("New tag", text: $newName).textFieldStyle(.roundedBorder); Button("Create Tag") { Task { await model.changeTags(.create(newName)); if model.errorMessage == nil { newName = "" } } }.disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.tagRecoveryRequired) }
            if let message = model.tagStatus { Text(message).textSelection(.enabled) }
            if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.triangle").textSelection(.enabled) }
            HStack(alignment: .top, spacing: 20) {
                VStack {
                    TextField("Search tags", text: $query).textFieldStyle(.roundedBorder)
                    List(selection: $selection) {
                        ForEach(model.tagCatalog.active.filter { query.isEmpty || $0.name.localizedStandardContains(query) }) { tag in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack { Text(tag.name); Spacer(); Text(model.tagCounts[tag.id, default: 0], format: .number) }
                                if model.tagCatalog.ambiguous(tag.id) { Text("Ambiguous legacy spelling · \(tag.id.uuidString.prefix(8))").font(.caption) }
                            }.tag(tag.id)
                        }
                    }
                }.frame(width: 290)
                VStack(alignment: .leading, spacing: 14) {
                    if let tag {
                        Text(tag.name).font(.headline)
                        Text("\(model.tagCounts[tag.id, default: 0]) active documents · UUID \(tag.id.uuidString.prefix(8))").font(.caption)
                        TextField("Tag name", text: $name).textFieldStyle(.roundedBorder)
                        Button("Rename Tag…") { pending = .init(operation: .rename(tag.id, name), title: "Rename tag?", detail: impact(tag.id)) }.disabled(name.isEmpty)
                        Divider()
                        Picker("Merge into", selection: $mergeTarget) {
                            Text("Choose another tag").tag(nil as UUID?)
                            ForEach(model.tagCatalog.active.filter { $0.id != tag.id }) { target in Text(target.name).tag(Optional(target.id)) }
                        }
                        Button("Merge Tag…") {
                            if let mergeTarget { pending = .init(operation: .merge(tag.id, into: mergeTarget), title: "Merge tags?", detail: impact(tag.id) + " The source tag will be retired and its associations transferred.") }
                        }.disabled(mergeTarget == nil)
                        Button("Delete Tag…", role: .destructive) { pending = .init(operation: .delete(tag.id), title: "Delete tag?", detail: impact(tag.id) + " Only tag associations are removed; no documents are deleted.") }
                        Divider()
                        Text("Bulk edit · \(selectedDocuments.count) selected documents").font(.headline)
                        Button("Assign Tag to Selected…") { pending = .init(operation: .assign(tag.id, documents: selectedDocuments), title: "Assign tag to selected documents?", detail: "\(selectedDocuments.count) selected documents will be checked. Only this tag will be added; unavailable documents are reported separately.") }.disabled(selectedDocuments.isEmpty)
                        Button("Remove Tag from Selected…") { pending = .init(operation: .remove(tag.id, documents: selectedDocuments), title: "Remove tag from selected documents?", detail: "\(selectedDocuments.count) selected documents will be checked. Other metadata and tags are preserved.") }.disabled(selectedDocuments.isEmpty)
                        Text("Select multiple documents in the workspace with Command-click or Shift-click, then open Manage Tags. Counts exclude cancelled imports.").font(.caption)
                    } else { Text("Select a tag to rename, merge, delete or apply it to selected documents.") }
                    Spacer()
                }.disabled(model.tagRecoveryRequired)
            }.frame(maxHeight: .infinity)
        }.padding(20).frame(minWidth: 800, idealWidth: 940, minHeight: 540, idealHeight: 660)
            .modifier(WorkspaceAppearance()).disabled(model.busy)
            .onChange(of: selection) { name = tag?.name ?? ""; mergeTarget = nil }
            .confirmationDialog(pending?.title ?? "Change tags?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
                if let pending { Button("Confirm") { Task { await model.changeTags(pending.operation); self.pending = nil } } }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: { Text(pending?.detail ?? "") }
    }
    private func impact(_ id: UUID) -> String { "\(model.tagCatalog.affectedCount(id, documents: model.documents)) documents have this tag in approved, draft or suggested metadata." }
}
private struct PendingTagAction { let operation: TagOperation; let title: String; let detail: String }
