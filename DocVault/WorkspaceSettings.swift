import SwiftUI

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
    private let sections = ["General", "Appearance", "Library", "AI Configuration", "OCR and Scanning", "Import and Export", "Backup and Recovery", "Advanced"]
    var body: some View {
        NavigationSplitView {
            List(sections, id: \.self, selection: $selection) { title in
                Text(title).tag(title)
            }.navigationSplitViewColumnWidth(180)
        } detail: {
            Form {
                switch selection {
                case "General":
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
                    LabeledContent("Storage", value: "Local Test Library")
                    Text(model.rootPath).font(.caption).textSelection(.enabled).accessibilityIdentifier("testLibraryPath")
                    Text("Isolated local storage outside Git and iCloud. Originals are copied and never rewritten.").foregroundStyle(.primary)
                    Button("Show in Finder") { model.revealLibrary() }.disabled(!model.isOpen)
                    Button("Open Fictional Demonstration Library") { openWindow(id: "demonstration") }
                case "Advanced":
                    Button("Open PDF Diagnostic") { openWindow(id: "diagnostics") }
                    Text("Extraction diagnostics, AI provenance and filename assessment are available in each document inspector. Cleanup Preview is in Library Tools; it never deletes files.").foregroundStyle(.primary)
                default:
                    Label("Planned · Not available in Increment 1", systemImage: "clock").font(.headline)
                    Text(selection == "AI Configuration" ? "Eight independent instruction editors, defaults and protected safeguards are planned for Increment 3. Current instructions remain unchanged." : "This settings area is reserved for a future approved increment.").foregroundStyle(.primary)
                    if selection == "OCR and Scanning" { Text("Existing OCR mode, language and resolution controls remain available under Extraction & Analysis in the document inspector. Scanner integration is deferred.").foregroundStyle(.primary) }
                }
            }.formStyle(.grouped).navigationTitle(selection)
        }.frame(minWidth: 620, minHeight: 390).modifier(WorkspaceAppearance())
    }
}
