import SwiftUI
import AppKit
import DocVaultCore
import DocVaultServices

struct WorkspaceAppearance: ViewModifier {
    @AppStorage("workspace.appearance", store: WorkspacePreferences.store) private var appearance = "system"
    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
    }
}

struct WorkspaceSettings: View {
    @ObservedObject var model: LibraryViewModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage("workspace.appearance", store: WorkspacePreferences.store) private var appearance = "system"
    @AppStorage("workspace.inspector", store: WorkspacePreferences.store) private var inspector = true
    @AppStorage("workspace.listDisplay", store: WorkspacePreferences.store) private var display = "detailed"
    @AppStorage("workspace.hidePDFExtension", store: WorkspacePreferences.store) private var hideExtension = false
    @State private var selection = "General"
    private let sections = ["General", "Appearance", "Library", "AI Configuration", "Scanner & Capture", "Import and Export", "Backup and Recovery", "Advanced"]
    var body: some View {
        NavigationSplitView {
            List(sections, id: \.self, selection: $selection) { title in
                Text(title).tag(title)
            }.navigationSplitViewColumnWidth(180)
        } detail: {
            if selection == "AI Configuration" {
                AIConfigurationSettings(library: model, notebooks: model.notebooks)
            } else if selection == "Scanner & Capture" {
                ScannerCaptureSettings(model:model)
            } else { Form {
                switch selection {
                case "General":
                    PrintCaptureSettings(model:model)
                    Section("Workspace") {
                        Toggle("Show metadata inspector", isOn: $inspector)
                        Picker("Document list", selection: $display) { Text("Detailed").tag("detailed"); Text("Compact").tag("compact") }
                        Toggle("Hide PDF extensions in the document list", isOn: $hideExtension)
                            .help("Display only. Stored filenames and the review filename stay unchanged.")
                        Text("Review and approval remain manual. Document analysis uses on-device Apple Intelligence when available.").foregroundStyle(.primary)
                    }
                case "Appearance":
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                    }.pickerStyle(.segmented).accessibilityIdentifier("appearanceSetting")
                    Text("Applies to DocVault windows. PDF page colors remain as authored.").foregroundStyle(.primary)
                case "Library":
                    LibraryStorageSettings(model:model)
                    Button("Open Fictional Demonstration Library") { openWindow(id:"demonstration") }
                case "Backup and Recovery":
                    LibraryBackupSettings(model:model)
                case "Advanced":
                    Button("Open PDF Diagnostic") { openWindow(id: "diagnostics") }
                    Text("Extraction diagnostics, AI provenance and filename assessment are available in each document inspector. Cleanup Preview is in Library Tools; it never deletes files.").foregroundStyle(.primary)
                default:
                    Label("Planned · Not available in Increment 1", systemImage: "clock").font(.headline)
                    Text(selection == "AI Configuration" ? "Eight independent instruction editors, defaults and protected safeguards are planned for Increment 3. Current instructions remain unchanged." : "This settings area is reserved for a future approved increment.").foregroundStyle(.primary)
                    if selection == "Scanner & Capture" { Text("Existing OCR mode, language and resolution controls remain available under Extraction & Analysis in the document inspector. Scanner integration is deferred.").foregroundStyle(.primary) }
                }
            }.formStyle(.grouped).navigationTitle(selection) }
        }.frame(minWidth: 620, minHeight: 390).modifier(WorkspaceAppearance())
    }
}

@MainActor
final class AISettingsModel: ObservableObject {
    @Published var saved: AIInstructionSnapshot?
    @Published var draft: AIInstructionConfiguration?
    @Published var message: String?
    @Published var busy = false
    @Published var recovering = false
    var dirty: Bool { recovering || draft?.customInstructions != saved?.configuration.customInstructions }
    func load() async {
        busy = true; defer { busy = false }
        do {
            let value = try await AIConfigurationStore.shared.snapshot()
            saved = value; draft = value.configuration; message = nil; recovering = false
        } catch {
            saved = nil; draft = try? AIInstructionIdentity.factorySnapshot().configuration
            message = error.localizedDescription; recovering = false
        }
    }
    func acceptInstalled(_ snapshot: AIInstructionSnapshot) {
        let preserveDraft = dirty
        saved = snapshot
        if !preserveDraft { draft = snapshot.configuration }
        recovering = false
        message = preserveDraft ? "New configuration is active. Your unsaved edits are preserved in this editor." : "New configuration is active. Existing documents were not changed."
    }
    func text(_ capability: AIInstructionCapability) -> String {
        guard let draft, let factory = try? AIFactoryInstructions.load() else { return "" }
        return draft.customInstructions[capability.rawValue] ?? factory.text(capability)
    }
    func edit(_ value: String, capability: AIInstructionCapability) { draft?.customInstructions[capability.rawValue] = value }
    func restore(_ capability: AIInstructionCapability) { draft?.customInstructions.removeValue(forKey: capability.rawValue) }
    func restoreAll() { draft?.customInstructions = [:]; recovering = saved == nil }
    func save(notebooks: [NotebookChoice]) async {
        guard let draft else { return }
        message = nil
        busy = true; defer { busy = false }
        do {
            let factory = try AIFactoryInstructions.load()
            let snapshot = try AIInstructionIdentity.snapshot(draft, factory: factory)
            try await AIInstructionCapacity.validate(snapshot, notebooks: notebooks)
            let value = try await AIConfigurationStore.shared.save(draft, expectedRevision: saved?.configuration.revisionID ?? draft.revisionID, recoverInvalid: recovering)
            saved = value; self.draft = value.configuration; recovering = false; message = "Saved. Applies to newly started analysis only."
        } catch { message = error.localizedDescription }
    }
}

private struct AIConfigurationSettings: View {
    @ObservedObject var library: LibraryViewModel
    @State private var testing = false
    @State private var history = false
    let notebooks: [NotebookChoice]
    @StateObject private var state = AISettingsModel()
    @State private var selected: AIInstructionCapability = .filenameGeneration
    @State private var confirmRestore = false
    private let factory = try? AIFactoryInstructions.load()
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView { VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AI Configuration").font(.title2.bold())
                Spacer()
                Button("Test Instructions…") { testing = true }.accessibilityIdentifier("testInstructions")
            }
            Button("History & Portability…") { history = true }.accessibilityIdentifier("instructionHistory")
            Text("Instructions stay on this device. Changes apply to new analysis; existing documents and review drafts remain untouched.")
            Picker("Capability", selection: $selected) {
                ForEach(AIInstructionCapability.allCases) { capability in
                    Text(factory?.capabilities[capability.rawValue]?.title ?? capability.rawValue).tag(capability)
                }
            }.accessibilityIdentifier("aiCapability")
            Text(factory?.capabilities[selected.rawValue]?.description ?? "").fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(state.draft?.customInstructions[selected.rawValue] == nil ? "Factory instructions" : "Custom instructions").font(.headline).accessibilityIdentifier("aiInstructionStatus")
                Spacer()
                if state.dirty { Text("Unsaved changes").font(.headline).accessibilityIdentifier("aiUnsaved") }
            }
            TextEditor(text: Binding(get: { state.text(selected) }, set: { state.edit($0, capability: selected) }))
                .font(.body.monospaced()).scrollContentBackground(.visible)
                .border(Color.primary.opacity(0.35)).frame(minHeight: 150)
                .accessibilityLabel("Instructions").accessibilityIdentifier("aiInstructionEditor")
            Text("Restore changes the draft; Save applies all capabilities. Empty custom text removes optional guidance. Protected shared schemas and evidence rules still apply.").font(.callout)
            }.frame(maxWidth: .infinity, alignment: .leading) }
            if state.busy { ProgressView("Validating instructions…").controlSize(.small) }
            if let message = state.message { Text(message).textSelection(.enabled).accessibilityIdentifier("aiConfigurationMessage") }
            HStack {
                Button("Restore Capability Default") { state.restore(selected) }.accessibilityIdentifier("aiRestoreCapability")
                Button("Restore All Defaults…") { confirmRestore = true }.accessibilityIdentifier("aiRestoreAll")
                Spacer()
                Button("Revert") { Task { await state.load() } }.disabled(!state.dirty).help("Reload all saved capabilities and discard unsaved changes.").accessibilityIdentifier("aiRevert")
                Button("Save") { Task { await state.save(notebooks: notebooks) } }
                    .keyboardShortcut("s", modifiers: .command).disabled(!state.dirty || (state.saved == nil && !state.recovering)).accessibilityIdentifier("aiSave")
            }
            if let saved = state.saved {
                Text(saved.configuration.modifiedAt.timeIntervalSince1970 == 0 ? "Factory configuration · No custom revision saved" : "Saved revision \(saved.configuration.revisionID.uuidString.prefix(8)) · \(saved.configuration.modifiedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).textSelection(.enabled).accessibilityIdentifier("aiRevision")
            }
            Text("On-device processing, source evidence, context limits, safe filenames and manual approval are always enforced.").font(.caption)
        }.padding(20).frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity).disabled(state.busy)
            .sheet(isPresented: $history) { AIInstructionHistoryWorkspace(settings: state, notebooks: notebooks) }
            .sheet(isPresented: $testing) { PromptTestingWorkspace(library: library, settings: state) }
            .task { await state.load() }
            .confirmationDialog("Restore all eight capabilities to factory instructions?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Restore All Defaults") { state.restoreAll() }
                Button("Cancel", role: .cancel) { }
            } message: { Text("This changes the draft only. Choose Save to apply it. Existing documents are not reanalyzed.") }
    }
}

@MainActor enum PrintCapture {
    static var preferences:UserDefaults { WorkspacePreferences.store }
    static var root:URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("DocVault/PrintJobs"+WorkspacePreferences.layoutSuffix) }
    static func folder(_ id:UUID) -> URL { root.appendingPathComponent(id.uuidString) }
    static func receive(_ urls:[URL]) {
        let destination=preferences.string(forKey:"print.destination").flatMap(UUID.init(uuidString:))
        let directory=destination.map(folder) ?? root.appendingPathComponent("Unassigned")
        for url in urls {
            do { _ = try PrintCaptureQueue.retain(url,in:directory) }
            catch { NSAlert(error:error).runModal() }
        }
    }
    static func registrationURL() throws -> URL? {
        guard let data=preferences.data(forKey:"print.services.bookmark") else { return nil }
        var stale=false
        let url=try URL(resolvingBookmarkData:data,options:[.withSecurityScope,.withoutUI],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale else { throw LibraryError.invalidState };return url
    }
    static func configure(enabled:Bool,library:UUID?) throws {
        var directory=try registrationURL()
        if directory == nil {
            guard enabled else { return }
            let panel=NSOpenPanel();panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.canCreateDirectories=true
            panel.message="Select or create Library/PDF Services in your home folder to enable Save to DocVault."
            panel.directoryURL=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PDF Services")
            guard panel.runModal() == .OK,let selected=panel.url else { return }
            guard selected.lastPathComponent == "PDF Services" else { throw LibraryError.invalidState }
            preferences.set(try selected.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil),forKey:"print.services.bookmark");directory=selected
        }
        guard let directory else { return }
        let access=directory.startAccessingSecurityScopedResource();defer { if access { directory.stopAccessingSecurityScopedResource() } }
        let entry=directory.appendingPathComponent("Save to DocVault")
        if (try? entry.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == true {
            guard try FileManager.default.destinationOfSymbolicLink(atPath:entry.path) == Bundle.main.bundlePath else { throw LibraryError.invalidState }
            try FileManager.default.removeItem(at:entry)
        } else if FileManager.default.fileExists(atPath:entry.path) { throw LibraryError.invalidState }
        if enabled {
            guard let library else { throw LibraryError.closed }
            try FileManager.default.createDirectory(at:folder(library),withIntermediateDirectories:true)
            try FileManager.default.createSymbolicLink(at:entry,withDestinationURL:Bundle.main.bundleURL)
            preferences.set(library.uuidString,forKey:"print.destination")
        }
        preferences.set(enabled,forKey:"print.enabled")
    }
}

struct PrintCaptureSettings:View {
    @ObservedObject var model:LibraryViewModel
    @AppStorage("print.enabled",store:WorkspacePreferences.store) private var enabled=false
    @State private var message=""
    var body:some View {
        Section("Print to DocVault") {
            Toggle("Show Save to DocVault in the macOS Print PDF menu",isOn:Binding(get:{enabled},set:{ value in
                Task { do {
                    if value { try await model.preparePrintCapture() }
                    try PrintCapture.configure(enabled:value,library:model.libraryID)
                } catch { message=error.localizedDescription } }
            })).disabled(model.libraryID == nil)
            Text("Prints go to the library selected when enabled. OCR and on-device suggestions run through Scanner & Capture; filing still requires approval. Failed jobs remain on this Mac. Disable and enable again to change the destination.").font(.caption)
            Button("Show retained print jobs on this Mac") { NSWorkspace.shared.open(PrintCapture.root) }
            if let destination=PrintCapture.preferences.string(forKey:"print.destination") { Text("Destination library: "+destination).font(.caption).textSelection(.enabled) }
            Text("If no destination was configured, prints remain in Unassigned. Add that folder in Scanner & Capture only after choosing the intended library.").font(.caption)
            if !message.isEmpty { Text(message).foregroundStyle(.red) }
        }
    }
}
