import SwiftUI
import Quartz
import ImageCaptureCore
import DocVaultCore
import DocVaultServices

@MainActor final class NativeScannerModel: NSObject, ObservableObject, @preconcurrency ICDeviceBrowserDelegate, @preconcurrency IKScannerDeviceViewDelegate {
    @Published var devices: [ICScannerDevice] = []
    @Published var selected = -1
    @Published var status = "Discovering ImageCaptureCore scanners… Monitored folders remain available."
    @Published var profiles: [NativeScanProfile] = []
    @Published var profileID: UUID?
    @Published var profileName = ""
    @Published var files: [URL] = []
    @Published var scanning = false
    @Published var progress: Double = 0
    @Published var capabilities = "Select a scanner to query supported controls."
    let browser = ICDeviceBrowser()
    private(set) var directory: URL?
    private var timer: Timer?
    private var pending: NativeScanProfile?
    private var callbackPaths: Set<URL> = []
    private var profileURL: URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("DocVault/scanner-profiles.json")
    }
    var device: ICScannerDevice? { devices.indices.contains(selected) ? devices[selected] : nil }
    override init() {
        super.init()
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-NativeScan-\(UUID())")
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]); directory = dir
            profiles = try NativeScanProfileStore.load(from:profileURL)
        } catch { status = "Scanner setup/profile loading failed: \(error.localizedDescription)" }
    }
    func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue:ICDeviceTypeMask.scanner.rawValue | ICDeviceLocationTypeMask.local.rawValue | ICDeviceLocationTypeMask.remote.rawValue)!
        browser.start()
        timer = Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { [weak self] _ in Task { @MainActor in self?.poll() } }
    }
    func stop() {
        device?.cancelScan(); device?.requestCloseSession(); timer?.invalidate(); timer = nil; browser.stop()
        // Scanner callback files are private temporary state, removed only after closing the session.
    }
    func cleanUp() { if let directory { try? FileManager.default.removeItem(at:directory) } }
    func deviceBrowser(_ browser:ICDeviceBrowser,didAdd device:ICDevice,moreComing:Bool) {
        if let scanner = device as? ICScannerDevice { devices.append(scanner); status = "ImageCaptureCore reported a device. Select only your scanner to open its native controls; discovery does not establish ownership." }
    }
    func deviceBrowser(_ browser:ICDeviceBrowser,didRemove device:ICDevice,moreGoing:Bool) {
        devices.removeAll { $0 === device }; selected = -1; pending = nil
        status = "Scanner disconnected. Received pages remain available; monitored folders remain available."
    }
    func poll() {
        guard let unit = device?.selectedFunctionalUnit else { scanning = false; return }
        scanning = unit.scanInProgress || unit.overviewScanInProgress
        progress = min(1,max(0,Double(unit.scanProgressPercentDone)/100))
        let supported = Array(unit.supportedResolutions)
        let resolutions = supported.count > 12 ? "\(supported.first ?? 0)–\(supported.last ?? 0)" : supported.map(String.init).joined(separator:", ")
        let duplex = (unit as? ICScannerFunctionalUnitDocumentFeeder)?.supportsDuplexScanning == true
        capabilities = "Supported resolutions: \(resolutions) DPI. Duplex: \(duplex ? "supported" : "unavailable"). Color modes and paper sizes are controlled by the native scanner panel."
        if let pending, !scanning, unit.type.rawValue == pending.unit {
            self.pending = nil
            guard unit.supportedResolutions.contains(pending.resolution), !pending.duplex || duplex,
                  let pixelType = ICScannerPixelDataType(rawValue:pending.pixelDataType) else { status = "Profile is incompatible with this scanner; no scan started."; return }
            unit.resolution = pending.resolution; unit.pixelDataType = pixelType
            if let feeder = unit as? ICScannerFunctionalUnitDocumentFeeder { feeder.duplexScanningEnabled = pending.duplex }
            status = "Profile applied. Verify the native controls before scanning; unsupported options may be rejected by the device."
        }
    }
    func saveProfile() {
        guard let unit = device?.selectedFunctionalUnit, !scanning else { return }
        let name = profileName.trimmingCharacters(in:.whitespacesAndNewlines)
        let value = NativeScanProfile(name:name,unit:unit.type.rawValue,resolution:unit.resolution,pixelDataType:unit.pixelDataType.rawValue,duplex:(unit as? ICScannerFunctionalUnitDocumentFeeder)?.duplexScanningEnabled ?? false)
        do { var next = profiles; next.append(value); try NativeScanProfileStore.save(next,to:profileURL); profiles = next; profileID = value.id; status = "Profile saved." }
        catch { status = "Profile was not saved: \(error.localizedDescription)" }
    }
    func applyProfile() {
        guard let value = profiles.first(where:{ $0.id == profileID }), let device, !scanning,
              device.availableFunctionalUnitTypes.contains(NSNumber(value:value.unit)), let type = ICScannerFunctionalUnitType(rawValue:value.unit) else { status = "Profile source is unavailable on this scanner."; return }
        pending = value
        if device.selectedFunctionalUnit.type != type { device.requestSelect(type) }
        poll()
    }
    func deleteProfile() {
        do { let next = profiles.filter { $0.id != profileID }; try NativeScanProfileStore.save(next,to:profileURL); profiles = next; profileID = nil }
        catch { status = "Could not delete profile: \(error.localizedDescription)" }
    }
    func scannerDeviceView(_ scannerDeviceView:IKScannerDeviceView,didScanTo url:URL!,fileData data:Data!,error:Error!) {
        if let error { status = "Scan did not complete: \(error.localizedDescription). Received pages are retained for review."; return }
        guard let directory else { return }
        do {
            let target = directory.appendingPathComponent("Page-\(UUID())")
            if let data { guard data.count <= 50*1024*1024 else { throw PDFExtractionError.oversized }; try data.write(to:target,options:.withoutOverwriting) }
            else if let url {
                guard url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL,
                      try url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw LibraryError.unsafePath }
                try FileManager.default.copyItem(at:url,to:target)
            } else { throw PDFExtractionError.unreadable }
            files.append(target)
            let reused = url.map { !callbackPaths.insert($0).inserted } ?? false
            status = reused ? "Scanner reused an output path. Every received snapshot was retained; review possible cumulative/overlapping pages in the organizer." : "\(files.count) scan file(s) received. Finish scanning, then prepare the multipage PDF before sending it to Inbox."
        } catch { status = "Could not retain scanned page: \(error.localizedDescription). Do not discard the scanner session." }
    }
    func scannerDeviceView(_ scannerDeviceView:IKScannerDeviceView,didEncounterError error:Error!) {
        status = "Scanner error: \(error?.localizedDescription ?? "Unknown device error"). Use monitored folders if the scanner is unsupported."
    }
}
private struct NativeScannerPanel: NSViewRepresentable {
    @ObservedObject var state: NativeScannerModel
    func makeNSView(context:Context) -> IKScannerDeviceView {
        let view = IKScannerDeviceView(); view.delegate = state
        view.hasDisplayModeAdvanced = true; view.hasDisplayModeSimple = true; view.mode = .advanced
        view.transferMode = .fileBased; view.displaysDownloadsDirectoryControl = false; view.displaysPostProcessApplicationControl = false
        view.downloadsDirectory = state.directory; view.documentName = "Scan"; return view
    }
    func updateNSView(_ view:IKScannerDeviceView,context:Context) {
        if view.scannerDevice !== state.device { view.scannerDevice = state.device }
    }
    static func dismantleNSView(_ view:IKScannerDeviceView,coordinator:()) { view.scannerDevice = nil; view.delegate = nil }
}
struct NativeScannerWorkspace: View {
    @ObservedObject var library: LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = NativeScannerModel()
    @State private var preparation = false
    @State private var discard = false
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack { Text("Native Scanner").font(.title2.bold()); Spacer(); Button("Done") { if state.scanning || !state.files.isEmpty { discard = true } else { dismiss() } } }
            Text("Destination: \(library.rootPath)").font(.caption).textSelection(.enabled)
            if state.devices.isEmpty {
                ContentUnavailableView("No ImageCaptureCore Scanner",systemImage:"scanner",description:Text("Connect a supported scanner. ScanSnap and other manufacturer software can continue using monitored folders."))
            } else {
                Picker("Scanner",selection:$state.selected) { Text("Select your scanner…").tag(-1); ForEach(state.devices.indices,id:\.self) { i in Text(state.devices[i].name ?? "Scanner").tag(i) } }.disabled(state.scanning)
                Text("Discovery may include network devices you do not own. Selecting a device opens Apple’s scanner controls, which may start an overview. Choose only a device you recognize.").font(.caption)
                if state.device != nil { NativeScannerPanel(state:state).frame(minHeight:340) }
                else { ContentUnavailableView("Select Your Scanner",systemImage:"scanner",description:Text("No scanner session is opened until you explicitly select a device. Monitored folders remain the universal fallback.")) }
                Text(state.capabilities).font(.caption)
            }
            HStack {
                Picker("Reusable profile",selection:$state.profileID) { Text("Select profile").tag(nil as UUID?); ForEach(state.profiles) { Text($0.name).tag(Optional($0.id)) } }
                Button("Apply") { state.applyProfile() }.disabled(state.profileID == nil || state.device == nil || state.scanning)
                Button("Delete") { state.deleteProfile() }.disabled(state.profileID == nil || state.scanning)
            }
            HStack { TextField("New profile name",text:$state.profileName); Button("Save Current Controls") { state.saveProfile() }.disabled(state.profileName.isEmpty || state.device == nil || state.scanning) }
            if state.scanning { ProgressView(value:state.progress); Button("Cancel Scan") { state.device?.cancelScan(); state.status = "Cancellation requested; received pages remain available." } }
            Text(state.status).font(.callout).textSelection(.enabled)
            HStack { Text("\(state.files.count) received file(s)"); Spacer(); Button("Prepare Multipage PDF…") { preparation = true }.disabled(state.files.isEmpty || state.scanning || !library.isOpen) }
        }.padding(20).frame(minWidth:850,minHeight:650)
        .task { state.start() }.onDisappear { state.stop(); state.cleanUp() }
        .interactiveDismissDisabled(state.scanning || !state.files.isEmpty)
        .sheet(isPresented:$preparation) { PDFPreparationWorkspace(library:library,initialURLs:state.files,kind:"native-scanner") }
        .confirmationDialog("Close scanner and discard temporary received pages?",isPresented:$discard) { Button("Close Scanner",role:.destructive) { state.stop(); dismiss() }; Button("Keep Scanning",role:.cancel) {} } message: { Text("Documents already sent to Inbox are retained. Unfiled scan-session pages will be removed.") }
    }
}
