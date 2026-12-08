import SwiftUI
import AppKit
import DocVaultCore

struct ScannerCaptureSettings: View {
    @ObservedObject var model: LibraryViewModel
    @State private var folderName = ""
    @State private var nativeScanning = false
    @State private var phoneCapture = false
    @State private var removal: UUID?
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Scanner & Capture").font(.title2.bold())
                Button("Open Native Scanner…") { nativeScanning = true }.disabled(!model.isOpen)
                Button("iPhone / iPad Capture…") { phoneCapture = true }.disabled(!model.isOpen)
                IPhoneCaptureSetup()
                Text("Use ScanSnap or other scanning software to save PDFs into a monitored folder. Monitoring runs only while DocVault is open. Every capture still requires manual filing approval.").font(.callout)
                Text("Inbox destination: \(model.rootPath)").font(.caption).textSelection(.enabled)
                HStack { TextField("Folder name",text:$folderName); Button("Choose Folder…") { choose() }.disabled(model.captureSnapshot == nil) }
                HStack { Button("Scan Now") { Task { await model.scanCaptureNow() } }.disabled(model.captureChecking || model.captureSnapshot?.state.folders.isEmpty != false); if model.captureChecking { ProgressView().controlSize(.small) } }
                if let message = model.captureMessage { Text(message).font(.caption).textSelection(.enabled) }
                if model.demonstration { Text("Monitoring is unavailable in the fictional demonstration library.") }
                ForEach(model.captureSnapshot?.state.folders ?? []) { folder in
                    CaptureFolderSettingsRow(folder:folder,status:model.captureSnapshot?.statuses[folder.id]?.message,model:model,remove:{ removal = folder.id })
                }
                GroupBox("Capture history") {
                    VStack(alignment:.leading,spacing:10) {
                        if model.captureSnapshot?.state.history.isEmpty != false { Text("No capture history yet.").font(.caption) }
                        ForEach(Array((model.captureSnapshot?.state.history ?? []).suffix(100).reversed())) { entry in
                            VStack(alignment:.leading,spacing:4) {
                                Text(entry.filename).font(.headline)
                                Text("\(entry.state) · \(entry.updatedAt.formatted(date:.abbreviated,time:.shortened)) · Processing: \(entry.processing)").font(.caption)
                                Text(entry.synchronization ?? entry.message).font(.caption).textSelection(.enabled)
                                HStack {
                                    if let id = entry.documentID { Button("Review in Inbox") { Task { await model.select(id) } } }
                                    if entry.state == "failed" { Button("Retry Capture") { Task { await model.retryFolderCapture(entry.id) } } }
                                }.controlSize(.small)
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
                Text("Only top-level regular PDFs are monitored. Files must remain stable and contain a complete PDF; temporary names, subfolders and links are excluded. Sources stay untouched unless Move to Processed is enabled. Folder history remains after monitoring is removed.").font(.caption)
            }.padding(20)
        }.sheet(isPresented:$phoneCapture) { IPhoneCaptureWorkspace(library:model) }
        .sheet(isPresented:$nativeScanning) { NativeScannerWorkspace(library:model) }
        .confirmationDialog("Remove folder monitoring?",isPresented:Binding(get:{ removal != nil },set:{ if !$0 { removal = nil } }),titleVisibility:.visible) {
            Button("Remove Monitoring",role:.destructive) { if let id = removal { Task { await model.removeCaptureFolder(id) } }; removal = nil }
            Button("Cancel",role:.cancel) { removal = nil }
        } message: { Text("Source files, Inbox copies and capture history are retained. Only monitoring and its saved folder access are removed.") }
    }
    private func choose() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        panel.message = "Select a scanner output or iCloud Drive capture folder (including shared folders you can access). Sources remain unchanged by default."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = folderName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? url.lastPathComponent : folderName
        Task { await model.addCaptureFolder(name:name,url:url); folderName = "" }
    }
}
private struct CaptureFolderSettingsRow: View {
    let folder: MonitoredCaptureFolder
    let status: String?
    @ObservedObject var model: LibraryViewModel
    let remove: () -> Void
    @State private var name: String
    init(folder:MonitoredCaptureFolder,status:String?,model:LibraryViewModel,remove:@escaping ()->Void) { self.folder = folder; self.status = status; self.model = model; self.remove = remove; _name = State(initialValue:folder.name) }
    var body: some View {
        GroupBox(folder.name) {
            VStack(alignment:.leading,spacing:10) {
                HStack { TextField("Name",text:$name).onSubmit { update(.name(name)) }; Button("Save Name") { update(.name(name)) } }
                Text(folder.displayPath).font(.caption).textSelection(.enabled)
                HStack { Toggle("Enabled",isOn:binding(folder.enabled,{ .enabled($0) })); Button(folder.paused ? "Resume" : "Pause") { update(.paused(!folder.paused)) }; Spacer(); Button("Remove…",role:.destructive,action:remove) }
                Toggle("Automatically extract text / OCR",isOn:binding(folder.autoOCR,{ .ocr($0) }))
                Picker("OCR resolution",selection:Binding(get:{ folder.effectiveOCRDPI },set:{ update(.dpi($0)) })) { Text("200 DPI").tag(200); Text("300 DPI").tag(300) }.disabled(!folder.autoOCR)
                Text("Resolution is bounded by the existing image-size safety limit. Usable partial text may receive AI suggestions with coverage warnings.").font(.caption)
                Toggle("Automatically suggest metadata with on-device AI",isOn:binding(folder.autoAI,{ .ai($0) }))
                Text("AI uses existing text unless OCR is also enabled. AI unavailability never prevents capture; instructions, context limits and manual approval are unchanged.").font(.caption)
                Toggle("Move verified captures into Processed",isOn:binding(folder.moveProcessed,{ .processed($0) }))
                    .help("Opt-in source move after verified durable Inbox import. Duplicate files stay in place. Existing files are never overwritten.")
                Text(folder.error ?? (folder.enabled ? (folder.paused ? "Paused" : (status ?? "Ready to monitor")) : "Disabled")).font(.caption).textSelection(.enabled)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.onChange(of:folder.name) { _,new in name = new }
    }
    private func update(_ option:CaptureFolderOption) { Task { await model.changeCaptureFolder(folder.id,option:option) } }
    private func binding(_ value:Bool,_ option:@escaping(Bool)->CaptureFolderOption) -> Binding<Bool> { .init(get:{ value },set:{ update(option($0)) }) }
}
