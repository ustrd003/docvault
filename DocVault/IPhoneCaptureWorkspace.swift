import SwiftUI
import AppKit
import DocVaultServices

struct IPhoneCaptureSetup: View {
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("iPhone / iPad capture").font(.headline)
            Text("In the Files app, open an iCloud Drive capture folder, choose Scan Documents from its menu, scan all pages and save the PDF. On this Mac, choose that same folder in Scanner & Capture Settings, including a shared folder you can access in Finder. Enable automatic OCR and AI suggestions as desired.")
            Text("Keep DocVault open. Cloud-only or synchronizing files wait for download, then stable verified copies enter Inbox. Sources remain in iCloud unless you explicitly enable Move to Processed. Capture folders are inputs; the DocVault library stays local.")
            Text("For direct capture, open iPhone / iPad Capture and choose Scan Documents in macOS’s device menu. If no device appears, use Files and the monitored-folder route. Actual Continuity availability is managed by macOS.")
        }.font(.caption)
    }
}
private final class ContinuityCaptureButton: NSButton, @preconcurrency NSServicesMenuRequestor {
    var receive: ((NSPasteboard) -> Bool)?
    var fallback: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if sendType == nil, let returnType, ContinuityCaptureSession.acceptedTypes.contains(returnType) { return self }
        return super.validRequestor(forSendType:sendType,returnType:returnType)
    }
    func readSelection(from pasteboard:NSPasteboard) -> Bool { receive?(pasteboard) ?? false }
    @objc func showCaptureMenu(_ sender:Any?) {
        window?.makeFirstResponder(self)
        let menu = NSMenu(title:"iPhone / iPad Capture")
        let item = NSMenuItem(title:"Use Files / iCloud Folder Instead",action:#selector(showFallback),keyEquivalent:""); item.target = self; menu.addItem(item)
        guard let window,
              let event = NSEvent.mouseEvent(with:.rightMouseDown,location:convert(NSPoint(x:bounds.minX,y:bounds.midY),to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1) else { return }
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }
    @objc private func showFallback() { fallback?() }
}
private struct ContinuityMenuButton: NSViewRepresentable {
    let receive: (NSPasteboard) -> Bool
    let fallback: () -> Void
    func makeNSView(context:Context) -> ContinuityCaptureButton {
        let view = ContinuityCaptureButton(title:"Scan with iPhone / iPad…",target:nil,action:nil)
        view.target = view; view.action = #selector(ContinuityCaptureButton.showCaptureMenu(_:)); view.bezelStyle = .rounded
        view.receive = receive; view.fallback = fallback; return view
    }
    func updateNSView(_ view:ContinuityCaptureButton,context:Context) { view.receive = receive; view.fallback = fallback }
}
struct IPhoneCaptureWorkspace: View {
    @ObservedObject var library: LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var session: ContinuityCaptureSession?
    @State private var count = 0
    @State private var status = "Choose Scan Documents from the macOS menu for your device. macOS provides scan progress and cancellation."
    @State private var preparing = false
    @State private var discard = false
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack { Text("iPhone / iPad Capture").font(.title2.bold()); Spacer(); Button("Done") { if count > 0 { discard = true } else { dismiss() } } }
            Text("Inbox destination: \(library.rootPath)").font(.caption).textSelection(.enabled)
            ContinuityMenuButton(receive:receive,fallback:{ status = "No device is required for the fallback. Follow the Files/iCloud folder setup below, then add that folder in Scanner & Capture Settings." }).frame(width:250,height:34).disabled(session == nil)
            Text(status).textSelection(.enabled)
            Text("No document is imported until you review and confirm. A cancelled native scan creates no Inbox record.").font(.caption)
            Button("Review & Send to Inbox…") { preparing = true }.disabled(count == 0 || !library.isOpen)
            Divider(); IPhoneCaptureSetup()
            Spacer()
        }.padding(22).frame(minWidth:640,minHeight:440)
        .task { do { if session == nil { session = try ContinuityCaptureSession() } } catch { status = error.localizedDescription } }
        .onDisappear { session?.close() }
        .interactiveDismissDisabled(count > 0)
        .sheet(isPresented:$preparing) { PDFPreparationWorkspace(library:library,initialURLs:session?.files ?? [],kind:"continuity-camera") }
        .confirmationDialog("Discard temporary capture-session files?",isPresented:$discard) {
            Button("Close Capture",role:.destructive) { dismiss() }; Button("Keep Reviewing",role:.cancel) {}
        } message: { Text("Anything already copied to Inbox is retained. Unfiled temporary captures will be removed.") }
    }
    private func receive(_ pasteboard:NSPasteboard) -> Bool {
        do { guard let session else { return false }; try session.receive(pasteboard); count = session.files.count; status = "\(count) capture file(s) received locally. Review all pages before creating an Inbox copy."; return true }
        catch { status = "Capture could not be read: \(error.localizedDescription). Nothing was imported; retry or use the Files/iCloud folder fallback."; return false }
    }
}
