import Foundation
import PDFKit
import DocVaultCore

public enum FolderCaptureCheckpoint: Sendable { case intent(UUID), copied(UUID), moved(UUID) }
public actor FolderCaptureService {
    private let store: LocalLibraryStore
    private var state: FolderCaptureState, statuses: [UUID:CaptureFolderStatus] = [:]
    private var observations: [UUID:Date] = [:]
    private var downloadAttempts: [URL:Date] = [:]
    private let availability: any CaptureAvailabilityChecking
    private var stopped = false
    private var scanning = false, saved: Data?
    private var processingTask: Task<Void,Never>?
    private let stableInterval: TimeInterval
    private let processor: @Sendable (UUID, Bool, Bool, Int) async throws -> Void
    private let changed: @Sendable () -> Void
    private let fault: (@Sendable (FolderCaptureCheckpoint) throws -> Void)?
    private init(store: LocalLibraryStore, state: FolderCaptureState, stableInterval: TimeInterval, processor: @escaping @Sendable (UUID,Bool,Bool,Int) async throws -> Void, changed: @escaping @Sendable () -> Void, fault: (@Sendable (FolderCaptureCheckpoint) throws -> Void)?, availability: any CaptureAvailabilityChecking) {
        self.store = store; self.state = state; self.stableInterval = stableInterval; self.processor = processor; self.changed = changed; self.fault = fault; self.availability = availability
    }
    public static func open(store: LocalLibraryStore, stableInterval: TimeInterval = 3, processor: (@Sendable (UUID,Bool,Bool) async throws -> Void)? = nil, changed: @escaping @Sendable () -> Void = { }) async throws -> FolderCaptureService {
        try await open(store:store,stableInterval:stableInterval,processor:processor,changed:changed,fault:nil)
    }
    static func open(store: LocalLibraryStore, stableInterval: TimeInterval = 3, processor: (@Sendable (UUID,Bool,Bool) async throws -> Void)? = nil, changed: @escaping @Sendable () -> Void = { }, fault: (@Sendable (FolderCaptureCheckpoint) throws -> Void)?, availability: any CaptureAvailabilityChecking = ICloudCaptureAvailability()) async throws -> FolderCaptureService {
        var state = try await store.loadFolderCaptureState()
        for index in state.history.indices where state.history[index].processing == "running" { state.history[index].processing = "interrupted"; state.history[index].message = "Automatic processing was interrupted. Review or analyze manually in Inbox." }
        let service = FolderCaptureService(store:store,state:state,stableInterval:stableInterval,processor: { id,ocr,ai,dpi in
            if let processor { try await processor(id,ocr,ai); return }
            let notified = ExtractionCancellation()
            try await InboxProcessor(store:store,configurationStore:.shared).process(id,configuration:.init(mode:ocr ? .automatic : .existingTextOnly, renderDPI:dpi, maximumPixelDimension:dpi == 300 ? 3200 : 2400),extractOnly:!ai,allowPartialAnalysis:true,progress:{ _ in if !notified.isCancelled { notified.cancel(); changed() } })
        },changed:changed,fault:fault,availability:availability)
        try await service.save(); return service
    }
    public func snapshot() -> FolderCaptureSnapshot { .init(state:state,statuses:statuses) }
    private func save() async throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(state); guard data != saved else { return }
        guard state.revision < Int.max else { throw LibraryError.invalidState }
        state.revision += 1
        let committed = try encoder.encode(state), snapshot = state
        saved = committed
        do { try await store.saveFolderCaptureState(snapshot) }
        catch { saved = nil; throw error }
    }
    private func overlaps(_ a: URL,_ b:URL) -> Bool { a.path == b.path || a.path.hasPrefix(b.path+"/") || b.path.hasPrefix(a.path+"/") }
    private func validateFolder(_ folder:URL, excluding:UUID? = nil) throws {
        guard folder.isFileURL, try folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]).isDirectory == true,
              try folder.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw LibraryError.unsafePath }
        let canonical = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard canonical.path != "/", !overlaps(canonical,store.root) else { throw ENEXInspectionError.invalid("Choose a scanner output folder outside the DocVault library, not a parent of it.") }
        for record in state.folders where record.id != excluding {
            let other = URL(fileURLWithPath:record.displayPath).standardizedFileURL.resolvingSymlinksInPath()
            guard !overlaps(canonical,other) else { throw ENEXInspectionError.invalid("Monitored folders cannot overlap or contain one another, including Processed folders.") }
        }
        var ancestor = canonical
        while ancestor.path != "/" {
            if FileManager.default.fileExists(atPath:ancestor.appendingPathComponent("library.json").path) || FileManager.default.fileExists(atPath:ancestor.appendingPathComponent(".git").path) { throw ENEXInspectionError.invalid("Do not monitor DocVault libraries or Git checkouts.") }
            ancestor.deleteLastPathComponent()
        }
    }
    public func addFolder(name:String,url:URL) async throws {
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        try validateFolder(url)
        let name = try NotebookCatalog.validatedName(name)
        let bookmark = try url.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil)
        state.folders.append(.init(name:name,bookmark:bookmark,displayPath:url.standardizedFileURL.resolvingSymlinksInPath().path)); try await save()
    }
    public func updateFolder(_ folder:MonitoredCaptureFolder) async throws {
        guard let index = state.folders.firstIndex(where: { $0.id == folder.id }), state.folders[index].bookmark == folder.bookmark,
              state.folders[index].displayPath == folder.displayPath else { throw LibraryError.staleRevision }
        var updated = folder; updated.name = try NotebookCatalog.validatedName(folder.name); updated.error = state.folders[index].error
        state.folders[index] = updated; try await save()
    }
    public func removeFolder(_ id:UUID) async throws { state.folders.removeAll { $0.id == id }; statuses[id] = nil; try await save() }
    public func retryCapture(_ id:UUID) async throws {
        guard let index = state.history.firstIndex(where: { $0.id == id }), state.history[index].state == "failed" else { throw LibraryError.invalidState }
        state.history[index].state = "waiting"; state.history[index].message = "Retry requested; waiting for two fresh stable observations."; observations[id] = nil; try await save()
    }
    private func resolved(_ id:UUID) throws -> URL {
        guard let index = state.folders.firstIndex(where: { $0.id == id }) else { throw LibraryError.invalidState }
        var stale = false
        let url = try URL(resolvingBookmarkData:state.folders[index].bookmark,options:[.withSecurityScope,.withoutUI],relativeTo:nil,bookmarkDataIsStale:&stale)
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        try validateFolder(url,excluding:id)
        if stale { state.folders[index].bookmark = try url.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil) }
        state.folders[index].displayPath = url.standardizedFileURL.resolvingSymlinksInPath().path
        return url
    }
    private func signature(_ url:URL) throws -> CaptureFileSignature {
        try availability.inspect(url).requireReady()
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw LibraryError.unsafePath }
        let attributes = try FileManager.default.attributesOfItem(atPath:url.path)
        let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0, created = (attributes[.creationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return .init(bytes:(attributes[.size] as? NSNumber)?.int64Value ?? -1,modifiedMicros:Int64(modified*1_000_000),createdMicros:Int64(created*1_000_000),inode:(attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,device:(attributes[.systemNumber] as? NSNumber)?.uint64Value ?? 0)
    }
    /// Persistent waiting entries share the existing intent/history authority and canonical PDF name.
    private func waitForAvailability(_ file:URL,folderID:UUID,now:Date) async throws -> Bool {
        let result: CaptureAvailability
        do { result = try availability.inspect(file) }
        catch { result = .waiting("File availability metadata is temporarily unavailable. Check folder access/synchronization; capture will retry.",requestDownload:false) }
        guard case .waiting(var message,let request) = result else { return false }
        if request, downloadAttempts[file].map({ now.timeIntervalSince($0) >= 30 }) ?? true {
            downloadAttempts[file] = now
            do { try availability.requestDownload(file); message += " Local download requested." }
            catch { message += " Download request is pending or unavailable; check iCloud and shared-folder access. Retrying while DocVault is open." }
        }
        let name = ICloudCaptureAvailability.logicalPDFName(file) ?? file.lastPathComponent
        let prior = state.history.lastIndex { $0.folderID == folderID && $0.filename == name }
        let index: Int
        if let prior { index = prior }
        else {
            state.history.append(.init(folderID:folderID,filename:name,signature:.init(bytes:-1,modifiedMicros:0,createdMicros:0,inode:0,device:0),now:now)); index = state.history.count-1
        }
        observations[state.history[index].id] = nil
        if state.history[index].synchronization != message { state.history[index].updatedAt = now }
        state.history[index].synchronization = message
        if !["captured","duplicate"].contains(state.history[index].state) {
            state.history[index].state = "waiting"; state.history[index].message = message
        }
        statuses[folderID] = .init(lastScan:now,message:"Waiting for iCloud/file availability; other complete PDFs continue to be checked. See capture history.")
        try await save(); return true
    }
    private func completePDF(_ url:URL) throws -> Bool {
        let file = try FileHandle(forReadingFrom:url); defer { try? file.close() }
        let head = try file.read(upToCount:1024) ?? Data(); let size = try file.seekToEnd()
        guard size >= 10, head.range(of:Data("%PDF-".utf8)) != nil else { return false }
        try file.seek(toOffset:size > 2048 ? size-2048 : 0)
        let tail = String(decoding:try file.readToEnd() ?? Data(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        guard tail.hasSuffix("%%EOF"), let pdf = PDFDocument(url:url) else { return false }
        return pdf.pageCount > 0 || pdf.isEncrypted
    }
    private func folderActive(_ id:UUID) -> Bool { state.folders.contains { $0.id == id && $0.enabled && !$0.paused } }
    @discardableResult public func scan(now:Date = Date(),forceVerification:Bool = false) async throws -> Bool {
        guard !stopped, !scanning else { return false }; scanning = true; defer { scanning = false }
        var imported = false
        for folder in state.folders where folder.enabled && !folder.paused {
            do {
                let root = try resolved(folder.id), access = root.startAccessingSecurityScopedResource()
                defer { if access { root.stopAccessingSecurityScopedResource() } }
                if let index = state.folders.firstIndex(where:{ $0.id == folder.id }) { state.folders[index].error = nil }
                statuses[folder.id] = .init(lastScan:now,message:"Monitoring top-level PDF files")
                // Resolve a copied-before-history crash without needing the original source again.
                for index in state.history.indices where state.history[index].folderID == folder.id && state.history[index].state == "importing" {
                    if let hash = state.history[index].sha256, let record = try? await store.verifyCapturedDocument(state.history[index].id,expectedSHA256:hash) {
                        state.history[index].state = "captured"; state.history[index].documentID = record.id; state.history[index].message = "Verified interrupted capture recovered in Inbox."; state.history[index].updatedAt = now
                        try await save(); imported = true; changed()
                    }
                }
                let files = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[])
                let visibleNames = Set(files.map(\.lastPathComponent))
                if !files.contains(where:{ ICloudCaptureAvailability.logicalPDFName($0) != nil }) { statuses[folder.id] = .init(lastScan:now,message:"No PDFs available yet; waiting for new files or iCloud synchronization.") }
                for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    guard folderActive(folder.id) else { break }
                    guard let name = ICloudCaptureAvailability.logicalPDFName(file) else { continue }
                    if file.lastPathComponent != name, visibleNames.contains(name) { continue }
                    let lower = name.lowercased()
                    guard !name.hasPrefix("~"), ![".tmp.pdf",".partial.pdf",".download.pdf"].contains(where:lower.hasSuffix) else { continue }
                    if try await waitForAvailability(file,folderID:folder.id,now:now) { continue }
                    do {
                    let sig: CaptureFileSignature
                    do { sig = try signature(file) }
                    catch {
                        if try await waitForAvailability(file,folderID:folder.id,now:now) { continue }
                        let warning = "Some PDFs are inaccessible, links or not downloaded. Sources were left untouched; readable files continue to be checked."
                        statuses[folder.id] = .init(lastScan:now,message:warning)
                        if let index = state.folders.firstIndex(where:{ $0.id == folder.id }) { state.folders[index].error = warning }
                        continue
                    }
                    let prior = state.history.lastIndex { $0.folderID == folder.id && Data($0.filename.utf8) == Data(name.utf8) }
                    if let prior {
                        state.history[prior].synchronization = nil
                        if ["waiting","importing"].contains(state.history[prior].state), state.history[prior].signature != sig,
                           let expected = state.history[prior].sha256, try LocalLibraryStore.checksum(of:file) == expected { state.history[prior].signature = sig }
                    }
                    if let prior, state.history[prior].signature == sig, ["captured","duplicate"].contains(state.history[prior].state) {
                        if !forceVerification { continue }
                        if try LocalLibraryStore.checksum(of:file) == state.history[prior].sha256 { continue }
                    }
                    let index: Int
                    if let prior, ["waiting","importing"].contains(state.history[prior].state), state.history[prior].signature != sig, state.history[prior].sha256 != nil {
                        state.history[prior].state = "failed"; state.history[prior].message = "Source changed before the previous capture completed; old intent retained. New version has a separate capture identity."
                        state.history.append(.init(folderID:folder.id,filename:name,signature:sig,now:now)); index = state.history.count-1
                    } else if let prior, ["waiting","importing"].contains(state.history[prior].state) {
                        index = prior
                        if state.history[index].signature != sig { state.history[index].signature = sig; state.history[index].sha256 = nil; state.history[index].state = "waiting"; state.history[index].message = "Locally available; waiting for stable complete PDF observations."; observations[state.history[index].id] = nil }
                    } else if let prior, state.history[prior].signature == sig, state.history[prior].state == "failed" { continue }
                    else { state.history.append(.init(folderID:folder.id,filename:name,signature:sig,now:now)); index = state.history.count-1 }
                    let id = state.history[index].id
                    guard let first = observations[id] else { observations[id] = now; try await save(); continue }
                    guard now.timeIntervalSince(first) >= stableInterval else { continue }
                    if sig.bytes > 50*1024*1024 { state.history[index].state = "failed"; state.history[index].message = "PDF exceeds the existing 50 MB Inbox limit; source preserved."; try await save(); continue }
                    guard try completePDF(file), try signature(file) == sig else { state.history[index].message = "Waiting for a complete PDF (header, final EOF and readable structure)."; try await save(); continue }
                    let hash = try LocalLibraryStore.checksum(of:file)
                    guard try signature(file) == sig else { observations[id] = nil; continue }
                    state.history[index].sha256 = hash; state.history[index].state = "importing"; state.history[index].ocrDPI = folder.effectiveOCRDPI; state.history[index].autoOCR = folder.autoOCR; state.history[index].autoAI = folder.autoAI; state.history[index].moveProcessed = folder.moveProcessed
                    state.history[index].processing = folder.autoOCR || folder.autoAI ? "pending" : "notRequested"; state.history[index].move = folder.moveProcessed ? "pending" : "notRequested"
                    try await save(); try fault?(.intent(id))
                    do {
                        let record = try await store.capturePDF(from:file,captureID:id,expectedSHA256:hash)
                        try fault?(.copied(id))
                        state.history[index].state = "captured"; state.history[index].documentID = record.id; state.history[index].message = "Verified copy captured in Inbox; manual approval required."; state.history[index].updatedAt = now
                        imported = true; try await save(); changed()
                    } catch let error as LibraryError {
                        if try await waitForAvailability(file,folderID:folder.id,now:now) { continue }
                        if case .duplicate(let matches) = error, let match = matches.first, (try? await store.verifyCapturedDocument(match.id,expectedSHA256:hash)) != nil {
                            state.history[index].state = "duplicate"; state.history[index].documentID = match.id; state.history[index].message = "Exact duplicate already exists in the library; source left untouched."; state.history[index].processing = "notRequested"; state.history[index].move = "notRequested"
                        } else { state.history[index].state = "failed"; state.history[index].message = "Capture failed: \(error.localizedDescription) Source preserved; Retry is available." }
                        try await save()
                    } catch {
                        if fault != nil { throw error }
                        if try await waitForAvailability(file,folderID:folder.id,now:now) { continue }
                        state.history[index].state = "failed"; state.history[index].message = "Inbox copy could not be completed. Source retained; Retry is available."
                        try await save()
                    }
                    } catch {
                        if try await waitForAvailability(file,folderID:folder.id,now:now) { continue }
                        throw error
                    }
                }
                for index in state.history.indices where state.history[index].folderID == folder.id && state.history[index].state == "captured" {
                    guard folderActive(folder.id) else { break }
                    try await finishCaptured(index:index,root:root,now:now)
                }
                try await save()
            } catch {
                let message = "Folder check could not finish: \(error.localizedDescription). Resume or reselect the folder if access changed."
                statuses[folder.id] = .init(lastScan:now,message:message)
                if let index = state.folders.firstIndex(where:{ $0.id == folder.id }) { state.folders[index].error = message }
                try await save()
                if fault != nil { throw error }
            }
        }
        if processingTask == nil && state.history.contains(where:{ $0.state == "captured" && $0.processing == "pending" && folderActive($0.folderID) }) {
            processingTask = Task { await self.runAutomaticProcessing() }
        }
        return imported
    }
    private func finishCaptured(index:Int,root:URL,now:Date) async throws {
        guard let id = state.history[index].documentID, let hash = state.history[index].sha256 else { return }
        if state.history[index].move == "pending", state.folders.first(where:{ $0.id == state.history[index].folderID })?.moveProcessed != true {
            state.history[index].move = "cancelled"; state.history[index].message = "Pending source move cancelled by folder options; source retained."; try await save()
        }
        if state.history[index].move == "pending" {
            do {
                _ = try await store.verifyCapturedDocument(id,expectedSHA256:hash)
                let source = root.appendingPathComponent(state.history[index].filename), processed = root.appendingPathComponent("Processed",isDirectory:true), target = processed.appendingPathComponent("\(state.history[index].id).pdf")
                if FileManager.default.fileExists(atPath:processed.path), try processed.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]).isSymbolicLink == true { throw LibraryError.unsafePath }
                if FileManager.default.fileExists(atPath:target.path) {
                    guard try target.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true, try LocalLibraryStore.checksum(of:target) == hash else { throw LibraryError.integrityFailure }
                    state.history[index].move = "completed"; state.history[index].message = "Verified Inbox and Processed copies retained; an existing source was not removed."
                } else {
                    guard try signature(source) == state.history[index].signature, try LocalLibraryStore.checksum(of:source) == hash else { throw LibraryError.integrityFailure }
                    try FileManager.default.createDirectory(at:processed,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                    try FileManager.default.moveItem(at:source,to:target)
                    if try LocalLibraryStore.checksum(of:target) != hash {
                        if !FileManager.default.fileExists(atPath:source.path) { try? FileManager.default.moveItem(at:target,to:source) }
                        throw LibraryError.integrityFailure
                    }
                    try fault?(.moved(state.history[index].id)); state.history[index].move = "completed"; state.history[index].message = "Verified Inbox capture moved to Processed; manual filing still required."
                }
            } catch { if fault != nil { throw error }; state.history[index].move = "failed"; state.history[index].message = "Inbox copy is retained; Processed move did not complete: \(error.localizedDescription)" }
            state.history[index].updatedAt = now; try await save()
        }
    }
    private func processCaptured(index:Int,now:Date) async throws {
        guard let id = state.history[index].documentID else { return }
        if state.history[index].processing == "pending" {
            let record = try await store.document(id)
            guard record.status == .readyForAnalysis, record.reviewDraft == nil else { state.history[index].processing = "notRun"; state.history[index].message = "Capture retained; review already started. Use manual Inbox processing."; try await save(); return }
            let options = state.folders.first { $0.id == state.history[index].folderID }
            let ocr = state.history[index].autoOCR && options?.autoOCR == true, ai = state.history[index].autoAI && options?.autoAI == true
            guard ocr || ai else { state.history[index].processing = "cancelled"; try await save(); return }
            state.history[index].processing = "running"; try await save(); changed()
            do {
                try await processor(id,ocr,ai,state.history[index].ocrDPI ?? options?.effectiveOCRDPI ?? 200)
                let finished = try await store.document(id)
                if ai && finished.suggested == nil { state.history[index].processing = "manualReview"; state.history[index].message = "Captured safely; AI suggestions unavailable or incomplete. Review manually in Inbox." }
                else { state.history[index].processing = "completed" }
                if let diagnostic = finished.processingDiagnostic { state.history[index].message = diagnostic.reason }
            }
            catch { state.history[index].processing = "failed"; state.history[index].message = (try? await store.document(id).processingDiagnostic?.reason) ?? "Captured safely; optional OCR/AI did not complete. Review or analyze manually in Inbox." }
            state.history[index].updatedAt = now; try await save(); changed()
        }
    }
    private func runAutomaticProcessing() async {
        defer { processingTask = nil }
        for index in state.history.indices where state.history[index].state == "captured" && state.history[index].processing == "pending" && folderActive(state.history[index].folderID) {
            guard !stopped else { break }
            do { try await processCaptured(index:index,now:Date()) }
            catch { state.history[index].processing = "failed"; state.history[index].message = "Capture retained; optional processing could not finish. Use Inbox manually."; try? await save(); changed() }
        }
    }
    public func shutdown() async { stopped = true; await processingTask?.value }
    func waitForAutomaticProcessing() async { await processingTask?.value }

}

extension FolderCaptureService {
    public func setOption(folderID:UUID, option:CaptureFolderOption) async throws {
        guard let index = state.folders.firstIndex(where:{ $0.id == folderID }) else { throw LibraryError.invalidState }
        switch option {
        case .name(let value): state.folders[index].name = try NotebookCatalog.validatedName(value)
        case .enabled(let value): state.folders[index].enabled = value
        case .paused(let value): state.folders[index].paused = value
        case .ocr(let value): state.folders[index].autoOCR = value
        case .ai(let value): state.folders[index].autoAI = value
        case .dpi(let value):
            guard [200,300].contains(value) else { throw LibraryError.invalidState }; state.folders[index].ocrDPI = value
        case .processed(let value): state.folders[index].moveProcessed = value
        }
        try await save()
    }
}
