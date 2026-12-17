import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import CryptoKit
import Darwin
import UniformTypeIdentifiers
import PDFKit
import DocVaultCore

public struct DuplicateMatch: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let status: ProcessingStatus
}

public struct LibrarySnapshot: Sendable {
    public let contentVersion:Int
    public let kind: LibraryStorageKind
    public let documents: [DocumentMetadata]
    public let warnings: [String]
    public let notebooks: [NotebookChoice]
    public let libraryID: UUID
    public let notebookCatalog: NotebookCatalog
    public let tagCatalog: TagCatalog
    public let tagRecoveryRequired: Bool
    public let trashRevisions:[UUID:UUID]
    public let pendingPermanentDeletions:Int
    public let notebookCatalogRevision: UUID
    public let notebookCounts:[UUID:Int], tagCounts:[UUID:Int], groupCounts:[UUID:Int]
    public let synchronization:LibrarySynchronizationStatus
}

public enum LibraryError: Error, LocalizedError, Equatable, Sendable {
    case unsafePath, unsuitableRoot, unsupportedLibrary, alreadyOpen, closed, missingDocument, invalidState
    case integrityFailure, staleRevision, destinationExists, invalidMetadata([String]), duplicate([DuplicateMatch])
    public var errorDescription: String? {
        switch self {
        case .unsafePath: "Unsafe path or symbolic link rejected."
        case .unsuitableRoot: "This folder is not an isolated DocVault test library."
        case .unsupportedLibrary: "This library version is not supported; its files were preserved."
        case .alreadyOpen: "This test library is already open in another application instance."
        case .closed: "The test library is closed."
        case .missingDocument: "The document is not available."
        case .invalidState: "This action is not available in the document's current state."
        case .integrityFailure: "Checksum or file-size verification failed. No document was overwritten."
        case .staleRevision: "The document changed during processing. Reload it before retrying."
        case .destinationExists: "A destination already exists. No files were overwritten."
        case .invalidMetadata(let issues): issues.joined(separator: " ")
        case .duplicate: "An identical file already exists. Cancel or intentionally retain a separate copy."
        }
    }
}

private typealias LibraryManifest = LibraryDescriptor

enum SaveCheckpoint: Sendable { case beforePublication, afterPublication, publicationFile(Int), trashTombstone(UUID) }

/// Single-writer repository. Portable files are authoritative; device-local indexes are rebuildable.
public actor LocalLibraryStore {
    public nonisolated let root: URL
    private var lockDescriptor: Int32 = -1
    private var storageKind: LibraryStorageKind = .test
    private var productionFiles: ProductionLibraryFiles?
    private var productionMigrationAuthorized = false
    private var pendingProcessingFailures: [UUID:DocumentMetadata] = [:]
    private var localStateRoot: URL?
    private var localWorkRoot: URL?
    private var syncFingerprint = ""
    private var sharedTrash:DocumentTrashCatalog?
    private var privateTrash:DocumentTrashCatalog?
    private var trashCatalogChanged=false
    private var closed = false
    private var searchIndex: LocalSearchIndex?
    private var backgroundCatalogVersion = -1
    private var backgroundSources:[String:[BackgroundSource]]=[:]
    private var backgroundDocumentSources:[UUID:[String]]=[:]
    private var backgroundMissing:Set<UUID>=[]
    private var backgroundCatalogChecked=Date.distantPast
    private var backgroundArtifacts:[String:BackgroundTextArtifact]=[:]
    private var backgroundOrder:[String]=[]
    private var backgroundPaused:Bool?
    private var backgroundRunning=false
    private var backgroundCancellation=ExtractionCancellation()
    private var backgroundGeneration=0
    private var backgroundBytes:(String,Data)?
    private let backgroundExtractor=LocalBackgroundTextExtractor()
    private var contentVersion=0
    private var records: [UUID: DocumentMetadata] = [:] { didSet { projection=nil; contentVersion &+= 1 } }
    private var projection:([DocumentMetadata],[UUID:Int],[UUID:Int],[UUID:Int])?
    private var indexedMode=false, indexedReady=false, reconciliationRunning=false, initialRecovery=false
    private var recordStamps:[UUID:String]=[:]
    private var synchronization=LibrarySynchronizationStatus()
    private var pendingDownloads:Set<URL>=[]
    private var searchRetryAfter:[UUID:Date]=[:]
    private var savedExtractionIDs: Set<UUID> = []
    private var incompletePublishedRecords: Set<UUID> = []
    private var warnings: [String] = []
    private var notebooks: [NotebookChoice] = []
    private var notebookCatalog = NotebookCatalog() { didSet { if oldValue != notebookCatalog { projection=nil; contentVersion &+= 1 } } }
    private var tagCatalog = TagCatalog() { didSet { if oldValue != tagCatalog { projection=nil; contentVersion &+= 1 } } }
    private var tagRecoveryRequired = false
    private var verifiedMigrationArchives: Set<String> = []
    private var persistedCaptureRevision = 0
    private let tagFault: (@Sendable (Int) throws -> Void)?
    private var libraryID = UUID()
    private let notebookFault: (@Sendable () throws -> Void)?
    private let fault: (@Sendable (SaveCheckpoint) throws -> Void)?

    public static func open(at url: URL) async throws -> LocalLibraryStore {
        try await open(at: url, fault: nil)
    }
    static func open(at url: URL, fault: (@Sendable (SaveCheckpoint) throws -> Void)?, notebookFault: (@Sendable () throws -> Void)? = nil, tagFault: (@Sendable (Int) throws -> Void)? = nil, localState: URL? = nil) async throws -> LocalLibraryStore {
        let store = try LocalLibraryStore(root: url, fault: fault, notebookFault: notebookFault, tagFault: tagFault, localState:localState)
        do { try await store.loadForOpen(); return store }
        catch { await store.close(); throw error }
    }

    private init(root url: URL, fault: (@Sendable (SaveCheckpoint) throws -> Void)?, notebookFault: (@Sendable () throws -> Void)?, tagFault: (@Sendable (Int) throws -> Void)?, localState:URL? = nil) throws {
        let fm = FileManager.default
        if let attributes = try? fm.attributesOfItem(atPath: url.path), attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            throw LibraryError.unsafePath
        }
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        root = canonical; self.fault = fault; self.notebookFault = notebookFault; self.tagFault = tagFault
        if fm.fileExists(atPath: canonical.path) {
            let names = try fm.contentsOfDirectory(atPath: canonical.path)
            guard names.isEmpty || names.contains("library.json") else { throw LibraryError.unsuitableRoot }
        }
        try fm.createDirectory(at: canonical, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if fm.fileExists(atPath:canonical.appendingPathComponent("library.json").path) {
            let descriptorSnapshot = try LibraryStorageService.descriptorSnapshot(at:canonical)
            let descriptor = descriptorSnapshot.descriptor
            storageKind = descriptor.kind ?? .test
            if storageKind.isProduction {
                libraryID = descriptor.id
                let fallback = fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("DocVault/LibraryDevices/\(descriptor.id)/\(ProductionLibraryFiles.hash(Data(ProductionLibraryFiles.canonicalPath(canonical).utf8)))")
                let state = localState ?? fallback
                productionFiles = try ProductionLibraryFiles(root:canonical,localState:state); localStateRoot = state
                // Pin the exact validated startup bytes, never re-read/adopt at approval.
                productionFiles?.prime("library.json",hash:ProductionLibraryFiles.hash(descriptorSnapshot.data),stamp:"")
                let work = state.appendingPathComponent("work/\(descriptor.id)")
                try fm.createDirectory(at:work,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                localWorkRoot = work
            }
        }
        let workLock = localWorkRoot, stateLock = localStateRoot
        let lockURL = (workLock ?? stateLock ?? canonical).appendingPathComponent(".writer.lock")
        let descriptor = Darwin.open(lockURL.path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw LibraryError.unsafePath }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { Darwin.close(descriptor); throw LibraryError.alreadyOpen }
        lockDescriptor = descriptor
        do {
            let marker = canonical.appendingPathComponent("library.json")
            if fm.fileExists(atPath: marker.path) {
                let values = try marker.resourceValues(forKeys: [.isSymbolicLinkKey])
                guard values.isSymbolicLink != true else { throw LibraryError.unsafePath }
                let manifest = try JSONDecoder().decode(LibraryManifest.self, from: Data(contentsOf: marker))
                guard ([1, 2, 3].contains(manifest.schemaVersion) && manifest.purpose == "local-test-library") || ([4,5,6].contains(manifest.schemaVersion) && manifest.purpose == "production-library" && manifest.kind?.isProduction == true) else { throw LibraryError.unsupportedLibrary }
                libraryID = manifest.id
                notebooks = manifest.notebooks ?? []
            } else {
                let manifest = LibraryManifest(schemaVersion: 2, id: UUID(), purpose: "local-test-library", notebooks: [])
                libraryID = manifest.id
                notebooks = manifest.notebooks ?? []
                let data = try JSONEncoder().encode(manifest)
                try data.write(to: marker, options: [.withoutOverwriting])
            }
            for name in ["staging", "documents", "transactions"] {
                let child = (name == "documents" ? canonical : localWorkRoot ?? canonical).appendingPathComponent(name)
                if let attr = try? fm.attributesOfItem(atPath: child.path) {
                    guard attr[.type] as? FileAttributeType == .typeDirectory else { throw LibraryError.unsafePath }
                } else {
                    try fm.createDirectory(at: child, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                }
            }
        } catch {
            flock(descriptor, LOCK_UN); Darwin.close(descriptor); lockDescriptor = -1
            throw error
        }
    }
    deinit { if lockDescriptor >= 0 { flock(lockDescriptor, LOCK_UN); Darwin.close(lockDescriptor) } }
    public func close() {
        if !closed { searchIndex = nil; flock(lockDescriptor, LOCK_UN); Darwin.close(lockDescriptor); lockDescriptor = -1; closed = true }
    }
    private func checkOpen() throws {
        if closed { throw LibraryError.closed }
        if productionFiles != nil {
            let descriptor = try LibraryStorageService.descriptor(at:root)
            guard descriptor.id == libraryID, descriptor.kind == storageKind else { throw LibraryStorageError.conflict("Library identity/type changed externally. Reopen the selected library before continuing.") }
        }
    }

    /// Checks every existing component; metadata cannot escape the root or redirect through symlinks.
    func safeURL(_ relative: String) throws -> URL {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains(":") && !$0.contains("\0") }) else { throw LibraryError.unsafePath }
        let selectedRoot = (["staging","transactions"].contains(String(parts[0])) ? localWorkRoot : nil) ?? root
        var url = selectedRoot
        let fm = FileManager.default
        if let attr = try? fm.attributesOfItem(atPath: selectedRoot.path), attr[.type] as? FileAttributeType == .typeSymbolicLink { throw LibraryError.unsafePath }
        for part in parts {
            url.appendPathComponent(String(part))
            if let attr = try? fm.attributesOfItem(atPath: url.path), attr[.type] as? FileAttributeType == .typeSymbolicLink { throw LibraryError.unsafePath }
        }
        return url
    }
    private func directory(_ id: UUID, saved: Bool) throws -> URL { try safeURL("\(saved ? "documents" : "staging")/\(id.uuidString)") }
    private func base(_ record: DocumentMetadata) throws -> String { "\((record.status == .approved || (record.status == .trashed && trashEntry(record.id)?.published == true)) ? "documents" : "staging")/\(record.id.uuidString)" }
    private func readRecord(_ path: String) throws -> DocumentMetadata { try MetadataCodec.decode(readLibraryData(safeURL(path))) }
    private func writeRecord(_ record: DocumentMetadata, at path: String) throws {
        try requireIndexedWrites()
        guard record.status != .trashed, trashEntry(record.id)?.state != .trashed, trashEntry(record.id)?.state != .purged else { throw LibraryError.invalidState }
        let url = try safeURL(path)
        let logical = path.hasPrefix("transactions/") ? "documents/\(record.id.uuidString)/metadata.json" : nil
        try writeLibraryData(MetadataCodec.encode(record),to:url,logical:logical)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    private func persistStaged(_ record: DocumentMetadata) throws {
        try writeRecord(record, at: "staging/\(record.id.uuidString)/metadata.json")
        records[record.id] = record
    }

    public static func checksum(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let data = try file.read(upToCount: 1_048_576), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    private func verify(_ record: DocumentMetadata, prefix: String, includingCompanions:Bool = true) throws -> URL {
        let file = try safeURL("\(prefix)/\(record.storedFilePath)")
        if productionFiles != nil { try ProductionLibraryFiles.available(file,current:false) }
        let size = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard size.isRegularFile == true, Int64(size.fileSize ?? -1) == record.fileSize,
              try Self.checksum(of: file) == record.sha256 else { throw LibraryError.integrityFailure }
        if includingCompanions, let preparation = record.preparation {
            guard preparation.schemaVersion == 1, !preparation.pages.isEmpty, !preparation.sources.isEmpty else { throw LibraryError.integrityFailure }
            for source in preparation.sources {
                if productionFiles != nil { try ProductionLibraryFiles.available(safeURL("\(prefix)/\(source.archivePath)"),current:false) }
                guard source.archivePath == "preparation-sources/\(source.id.uuidString).bin",
                      try Self.checksum(of:safeURL("\(prefix)/\(source.archivePath)")) == source.sha256 else { throw LibraryError.integrityFailure }
            }
        }
        if let text = record.extractedTextPath { _ = try safeURL("\(prefix)/\(text)") }
        if record.note != nil { _ = try readNoteBody(record,prefix:prefix) }
        return file
    }

    public func snapshot() throws -> LibrarySnapshot {
        try checkOpen(); applyTrashStates()
        if projection == nil {
            let documents=records.values.sorted { $0.importedAt > $1.importedAt }
            let counts=NotebookCatalog.documentCounts(documents)
            projection=(documents,counts,tagCatalog.counts(documents),notebookCatalog.groupCounts(notebookCounts:counts))
        }
        let value=projection!
        return .init(contentVersion:contentVersion,kind:storageKind,documents:value.0, warnings:warnings, notebooks:notebookCatalog.choices, libraryID:libraryID, notebookCatalog:notebookCatalog, tagCatalog:tagCatalog, tagRecoveryRequired:tagRecoveryRequired, trashRevisions:trashEntries.mapValues(\.revision.id), pendingPermanentDeletions:trashEntries.values.filter { $0.state == .purged && purgeNeedsRetry($0) }.count, notebookCatalogRevision:notebookCatalog.revision.id,notebookCounts:value.1,tagCounts:value.2,groupCounts:value.3,synchronization:synchronization)
    }
    private func loadNotebookCatalog() throws {
        let url = try safeURL("notebooks.json")
        if FileManager.default.fileExists(atPath: url.path) {
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let catalog = try decoder.decode(NotebookCatalog.self, from: readLibraryData(url))
            try catalog.validate()
            if catalog.schemaVersion == 1 { if indexedMode && !indexedReady { notebookCatalog=try catalog.upgraded() } else { try publishNotebookCatalog(catalog.upgraded()) } }
            else { notebookCatalog = catalog }
        } else {
            if productionFiles != nil { try? FileManager.default.startDownloadingUbiquitousItem(at:url); throw LibraryStorageError.pending("Notebook catalog is not downloaded.") }
            // One atomic publication, retaining the original manifest as the migration source.
            // Missing/unresolved document references are left untouched, never guessed from names.
            try publishNotebookCatalog(NotebookCatalog(legacy: notebooks))
        }
    }
    private func publishNotebookCatalog(_ catalog: NotebookCatalog) throws {
        try catalog.validate()
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(catalog)
        try notebookFault?()
        try writeLibraryData(data,to:safeURL("notebooks.json"))
        notebookCatalog = catalog
    }
    @discardableResult public func createNotebook(name: String, id: UUID = UUID(), parentGroupID: UUID? = nil) throws -> NotebookChoice {
        try requireTagReady(); var updated = notebookCatalog
        let notebook = try updated.create(name: name, id: id, parentGroupID: parentGroupID)
        try publishNotebookCatalog(updated); return notebook.choice
    }
    public func renameNotebook(_ id: UUID, name: String) throws {
        try requireTagReady()
        try checkOpen(); var updated = notebookCatalog
        try updated.rename(id: id, name: name); try publishNotebookCatalog(updated)
    }
    public func organizeNotebooks(_ action: NotebookOrganizationAction) throws {
        try requireTagReady()
        try checkOpen(); var updated = notebookCatalog
        try updated.apply(action); try publishNotebookCatalog(updated)
    }
    public func moveApprovedDocument(_ id: UUID, to notebookID: UUID?, expectedRevision: UUID) throws {
        try requireTagReady()
        var record = try document(id)
        guard record.status == .approved, var approved = record.approved, !savedExtractionIDs.contains(id) else { throw LibraryError.invalidState }
        guard record.revision.id == expectedRevision else { throw LibraryError.staleRevision }
        if let notebookID, !notebookCatalog.notebooks.contains(where: { $0.id == notebookID }) { throw NotebookError.missingNotebook }
        guard approved.notebookID != notebookID else { return }
        _ = try verify(record, prefix: base(record))
        let previous = approved.notebookID
        approved.notebookID = notebookID; record.approved = approved; record.recordRevision(preservingModifiedAt:true)
        record.notebookAssignmentHistory = (record.notebookAssignmentHistory ?? []) + [.init(from: previous, to: notebookID, date: Date(), revisionID: record.revision.id)]
        // Only canonical approved metadata changes; all source/artifact paths and review drafts remain intact.
        try fault?(.beforePublication)
        try writeRecord(record, at: "documents/\(id.uuidString)/metadata.json")
        records[id] = record
    }

    public func document(_ id: UUID) throws -> DocumentMetadata {
        try checkOpen(); guard let record = records[id] else { throw LibraryError.missingDocument }; return record
    }
    public func documentURL(_ id: UUID) throws -> URL {
        let record = try document(id)
        if productionFiles == nil { try verifyMigrationFiles(record, prefix: base(record)) }
        return try verify(record, prefix: base(record),includingCompanions:productionFiles == nil)
    }
    public func extractedText(_ id: UUID) throws -> ExtractedPDF? {
        let record = try document(id)
        return try readExtraction(record, prefix: base(record))
    }

    private func readExtraction(_ record: DocumentMetadata, prefix: String) throws -> ExtractedPDF? {
        guard let path = record.extractedTextPath else { return nil }
        let url = try safeURL("\(prefix)/\(path)")
        if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
        guard let hash = record.extractedTextSHA256, try Self.checksum(of: url) == hash else { throw LibraryError.integrityFailure }
        let extraction = try ExtractionCodec.decode(Data(contentsOf: url))
        if extraction.schemaVersion == 2 {
            guard extraction.documentID == record.id, extraction.sourceSHA256 == record.sha256,
                  extraction.configuration?.isValid == true else { throw LibraryError.integrityFailure }
        }
        guard !extraction.pages.isEmpty, extraction.pages.count <= 256,
              extraction.pages.enumerated().allSatisfy({ $0.element.number == $0.offset + 1 }) else { throw LibraryError.invalidMetadata(["Extracted page references are invalid."]) }
        return extraction
    }
    private func revalidateEvidence(_ record: inout DocumentMetadata, prefix: String) {
        var pages: [SourceTextPage] = []
        do { pages = try readExtraction(record, prefix: prefix)?.pages ?? [] }
        catch {
            let warning = "Extracted text could not be validated. Source excerpts remain unverified; reanalyze or review manually."
            if !record.reviewWarnings.contains(warning) { record.reviewWarnings.append(warning) }
        }
        for index in record.evidence.indices {
            // Reopening must never upgrade evidence rejected against the submitted chunk.
            if record.analysisPath != nil && !record.evidence[index].validation.isSourceMatched { continue }
            record.evidence[index].validation = EvidenceValidator.validate(excerpt: record.evidence[index].excerpt,
                claimedPage: record.evidence[index].claimedPage, pages: pages)
        }
    }

    @discardableResult
    public func importPDF(from url: URL, importSource: String = "filePicker", retainDuplicate: Bool = false) throws -> DocumentMetadata {
        try importPDF(from: url, importSource: importSource, retainDuplicate: retainDuplicate, documentID: UUID())
    }
    private func importPDF(from url: URL, importSource: String, retainDuplicate: Bool, documentID: UUID, ignoreIncompleteCaptures: Bool = false, prepared: PreparedPDF? = nil) throws -> DocumentMetadata {
        try requireTagReady()
        try checkOpen()
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "pdf" else { throw LibraryError.invalidMetadata(["Select a PDF."]) }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw LibraryError.unsafePath }
        guard let size = values.fileSize, size <= 50 * 1024 * 1024 else { throw PDFExtractionError.oversized }
        let hash = try Self.checksum(of: url)
        if productionFiles != nil { _ = try reloadSynchronizedChanges() }
        let matches = records.values.filter { record in
            guard record.sha256 == hash else { return false }
            if ignoreIncompleteCaptures, record.status == .failed, record.importSource.hasPrefix("folder-capture:"), (try? verify(record, prefix: base(record))) == nil { return false }
            return true
        }.map { DuplicateMatch(id: $0.id, title: $0.displayTitle, status: $0.status) }
        if !retainDuplicate, !matches.isEmpty { throw LibraryError.duplicate(matches) }
        var record = DocumentMetadata(id: documentID, originalFilename: url.lastPathComponent, sourceFormat: "pdf", fileSize: Int64(size), sha256: hash, importSource: importSource)
        record.preparation = prepared?.provenance
        let folder = try directory(record.id, saved: false)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        // Persist intent before copying; an interrupted import remains visible and recoverable.
        try persistStaged(record)
        do {
            let incoming = try safeURL("staging/\(record.id.uuidString)/incoming.pdf")
            try FileManager.default.copyItem(at: url, to: incoming)
            guard try Self.checksum(of: incoming) == hash, try Self.checksum(of: url) == hash else { throw LibraryError.integrityFailure }
            let original = try safeURL("staging/\(record.id.uuidString)/original.pdf")
            try FileManager.default.moveItem(at: incoming, to: original)
            if let prepared {
                let archive = folder.appendingPathComponent("preparation-sources")
                try FileManager.default.createDirectory(at:archive,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                for source in prepared.provenance.sources {
                    guard source.archivePath == "preparation-sources/\(source.id.uuidString).bin", let sourceURL = prepared.sourceURLs[source.id], try Self.checksum(of:sourceURL) == source.sha256 else { throw LibraryError.integrityFailure }
                    let copy = folder.appendingPathComponent(source.archivePath)
                    try FileManager.default.copyItem(at:sourceURL,to:copy)
                    guard try Self.checksum(of:copy) == source.sha256 else { throw LibraryError.integrityFailure }
                    let handle = try FileHandle(forWritingTo:copy); try handle.synchronize(); try handle.close()
                }
            }
            _ = try verify(record, prefix: "staging/\(record.id.uuidString)")
            record.status = .readyForAnalysis; record.recordRevision()
            try persistStaged(record)
            return record
        } catch {
            record.status = .failed; record.failureCode = "import-copy-failed"; record.recordRevision()
            try? persistStaged(record)
            throw error
        }
    }

    public func beginProcessing(_ id: UUID, configuration: ExtractionConfiguration? = nil, extractingSavedDocument: Bool = false) throws -> UUID {
        try requireTagReady()
        guard pendingProcessingFailures[id] == nil else { throw LibraryStorageError.pending("Failure recovery is waiting for writable synchronized storage. Reload before retrying.") }
        var record = try document(id)
        if localWorkRoot != nil, record.status == .approved { throw LibraryStorageError.invalid("Create a local Inbox working copy before extracting a saved production document.") }
        let saved = record.status == .approved && extractingSavedDocument
        guard [.readyForAnalysis, .awaitingReview, .failed].contains(record.status) || saved else { throw LibraryError.invalidState }
        guard records[id]?.migration == nil, record.sourceFormat == "pdf" else { throw LibraryError.invalidState }
        _ = try documentURL(id)
        record.processingDeviceID = productionFiles?.deviceIdentifier
        if saved { savedExtractionIDs.insert(id) } else { record.status = .processing }
        if let configuration { record.extractionConfiguration = configuration }
        if let summary = record.extractionSummary { record.extractionSummary = summary.replacingStatus(.processing) }
        else if let configuration { record.extractionSummary = .processing(configuration: configuration) }
        record.failureCode = nil; record.recordRevision()
        try persistProcessingRecord(record); return record.revision.id
    }
    private func persistProcessingRecord(_ record: DocumentMetadata) throws {
        if record.status == .approved {
            try writeRecord(record, at: "documents/\(record.id.uuidString)/metadata.json")
            records[record.id] = record
        } else { try persistStaged(record) }
    }
    public func saveExtraction(_ id: UUID, extraction: ExtractedPDF, token: UUID) throws -> UUID {
        try requireTagReady()
        var record = try processingRecord(id, token: token)
        var artifact = extraction
        if artifact.schemaVersion == 2 {
            guard artifact.sourceSHA256 == record.sha256, artifact.documentID == nil || artifact.documentID == id else { throw LibraryError.integrityFailure }
            artifact.documentID = id
        }
        // Immutable artifact + atomic metadata pointer keeps the previous checkpoint valid if interrupted.
        let name = "extraction-\(UUID().uuidString).json"
        let prefix = try base(record)
        let url = try safeURL("\(prefix)/\(name)")
        try ExtractionCodec.encode(artifact).write(to: url, options: [.withoutOverwriting])
        try synchronizeLocalArtifact(url)
        record.extractedTextPath = name
        record.extractedTextSHA256 = try Self.checksum(of: url)
        record.extractionSummary = artifact.summary
        if let configuration = artifact.configuration { record.extractionConfiguration = configuration }
        if record.suggested != nil, record.aiExtractionSHA256 != record.extractedTextSHA256 {
            let warning = "Extraction changed. Existing AI suggestions may be stale; review or reanalyze. Your review draft was preserved."
            if !record.reviewWarnings.contains(warning) { record.reviewWarnings.append(warning) }
        }
        revalidateEvidence(&record, prefix: prefix)
        record.recordRevision(); try persistProcessingRecord(record)
        return record.revision.id
    }
    public func finishExtractionOnly(_ id: UUID, token: UUID) throws {
        try requireTagReady()
        var record = try processingRecord(id, token: token)
        let extraction = try extractedText(id)
        if record.status != .approved { record.status = extraction?.status == .cancelled ? .readyForAnalysis : .awaitingReview }
        record.failureCode = nil
        let warnings = (extraction?.warnings ?? []) + (extraction?.pages.flatMap { page in page.warnings.map { "Page \(page.number): \($0)" } } ?? [])
        record.reviewWarnings = warnings
        if record.suggested != nil { record.reviewWarnings.append("Extraction was rerun. Existing suggestions may be stale; reanalyze or review manually. Your draft was preserved.") }
        if extraction?.hasIncompletePages == true { record.reviewWarnings.append("Extraction is incomplete. Retry extraction or file manually; no pages were removed.") }
        savedExtractionIDs.remove(id)
        record.recordRevision(); try persistProcessingRecord(record)
    }
    private func processingRecord(_ id: UUID, token: UUID) throws -> DocumentMetadata {
        let record = try document(id)
        guard (record.status == .processing || (record.status == .approved && savedExtractionIDs.contains(id))), record.revision.id == token else { throw LibraryError.staleRevision }
        return record
    }
    /// No deletion API. Unknown, active, cancelled, transaction and recovery artifacts are retained.
    public func cleanupPreview() throws -> CleanupPreview {
        try checkOpen()
        var candidates: [CleanupCandidate] = []; var retained: [String] = []; var notes: [String] = []
        for area in ["staging", "documents"] {
            for directory in try FileManager.default.contentsOfDirectory(atPath: safeURL(area).path).sorted() {
                let prefix = "\(area)/\(directory)"
                do {
                    let record = try readRecord("\(prefix)/metadata.json")
                    guard record.id.uuidString == directory, record.status != .processing, record.status != .cancelled,
                          record.status != .pendingImport, !savedExtractionIDs.contains(record.id) else { retained.append(prefix); continue }
                    _ = try verify(record, prefix: prefix)
                    let names = try FileManager.default.contentsOfDirectory(atPath: safeURL(prefix).path)
                    var protected = Set([record.extractedTextPath].compactMap { $0 })
                    // Every historical analysis snapshot is retained and protects its extraction basis.
                    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
                    for name in names where name.hasPrefix("analysis-") {
                        let run = try decoder.decode(AnalysisRun.self, from: Data(contentsOf: safeURL("\(prefix)/\(name)")))
                        guard run.schemaVersion == 1, run.documentID == record.id, run.sourceSHA256 == record.sha256 else { throw LibraryError.integrityFailure }
                        protected.insert(run.extractionArtifact)
                    }
                    var eligible: [(String, URL, Date)] = []
                    for name in names where name.hasPrefix("extraction-") && name.hasSuffix(".json") && !protected.contains(name) {
                        guard UUID(uuidString: String(name.dropFirst(11).dropLast(5))) != nil else { continue }
                        let url = try safeURL("\(prefix)/\(name)")
                        let artifact = try ExtractionCodec.decode(Data(contentsOf: url))
                        guard artifact.schemaVersion == 2, artifact.documentID == record.id, artifact.sourceSHA256 == record.sha256,
                              artifact.status != .cancelled else { continue }
                        eligible.append((name, url, try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantFuture))
                    }
                    // Retain two additional recent checkpoints for recovery, including intermediate extraction states.
                    for entry in eligible.sorted(by: { $0.2 > $1.2 }).dropFirst(2) {
                        candidates.append(.init(path: "\(prefix)/\(entry.0)", sha256: try Self.checksum(of: entry.1),
                            bytes: try entry.1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0,
                            reason: "Superseded owned extraction; current and analysis-referenced artifacts plus two recent checkpoints retained. Preview only."))
                    }
                } catch { candidates.removeAll { $0.path.hasPrefix(prefix + "/") }; retained.append(prefix); notes.append("Retained \(prefix): incomplete, unknown, corrupt or unsafe artifacts need review.") }
            }
        }
        let preview = CleanupPreview(candidates: candidates.sorted { $0.path < $1.path }, retainedDirectories: retained + ["transactions (all)"], warnings: notes)
        let folder = try safeURL("maintenance")
        if FileManager.default.fileExists(atPath: folder.path) {
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw LibraryError.unsafePath }
        } else { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(preview).write(to: safeURL("maintenance/cleanup-preview-\(preview.id.uuidString).json"), options: [.withoutOverwriting])
        return preview
    }
    public func analysisRun(_ id: UUID) throws -> AnalysisRun? {
        let record = try document(id)
        guard let path = record.analysisPath, let hash = record.analysisSHA256 else { return nil }
        let url = try safeURL("\(base(record))/\(path)")
        if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
        guard try Self.checksum(of: url) == hash else { throw LibraryError.integrityFailure }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let run = try decoder.decode(AnalysisRun.self, from: Data(contentsOf: url))
        guard run.schemaVersion == 1, run.documentID == id, run.sourceSHA256 == record.sha256,
              try Self.checksum(of: safeURL("\(base(record))/\(run.extractionArtifact)")) == run.extractionSHA256 else { throw LibraryError.integrityFailure }
        return run
    }
    public func saveAnalysisRun(_ id: UUID, run: AnalysisRun, token: UUID) throws -> UUID {
        try requireTagReady()
        var record = try processingRecord(id, token: token)
        guard run.schemaVersion == 1, run.documentID == id, run.sourceSHA256 == record.sha256,
              run.extractionArtifact == record.extractedTextPath, run.extractionSHA256 == record.extractedTextSHA256 else { throw LibraryError.integrityFailure }
        let name = "analysis-\(run.id.uuidString)-\(UUID().uuidString).json"
        let url = try safeURL("\(base(record))/\(name)")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(run).write(to: url, options: [.withoutOverwriting])
        try synchronizeLocalArtifact(url)
        record.analysisPath = name; record.analysisSHA256 = try Self.checksum(of: url); record.analysisCoverage = run.coverage
        record.recordRevision(); try persistProcessingRecord(record); return record.revision.id
    }
    public func finishProcessing(_ id: UUID, report: DiagnosticReport, token: UUID) throws {
        try requireTagReady()
        var record = try processingRecord(id, token: token)
        let extraction = try extractedText(id)
        record.reviewWarnings = report.issues + (extraction?.warnings ?? []) + (extraction?.pages.flatMap { page in page.warnings.map { "Page \(page.number): \($0)" } } ?? [])
        if extraction?.hasIncompletePages == true { record.reviewWarnings.append("AI analysis used incomplete extraction. Review missing/failed pages in the original PDF.") }
        record.aiProvider = .init(name: report.provider, onDevice: true, generatedAt: report.suggestion == nil && report.filing == nil ? nil : Date(), durationSeconds: report.durationSeconds)
        if let filing = report.filing {
            record.suggested = filing; record.aiExtractionSHA256 = record.extractedTextSHA256
            if let run = try analysisRun(id) {
                record.aiInstructions = run.aiInstructions
                record.evidence = (run.chunks.flatMap { $0.result?.findings ?? [] } + (run.filenameReview?.evidence ?? [])).map {
                    var item = SupportingEvidence(field: $0.field, excerpt: $0.excerpt, claimedPage: $0.page, disposition: $0.disposition, pages: extraction?.pages ?? [])
                    if let validation = $0.validation { item.validation = validation }
                    return item
                }
            }
            record.status = .awaitingReview
        } else if let value = report.suggestion {
            record.aiExtractionSHA256 = record.extractedTextSHA256
            record.suggested = .init(filename: value.filename, title: (value.filename as NSString).deletingPathExtension,
                documentType: value.documentType, billingPeriod: value.billingPeriod,
                notebookID: notebookCatalog.resolve(value.notebook), tags: value.tags, summary: value.summary)
            if record.suggested?.notebookID == nil { record.reviewWarnings.append("AI notebook suggestion is unavailable or ambiguous. Choose an existing notebook manually.") }
            let pages = try extractedText(id)?.pages ?? []
            record.evidence = [.init(field: "billingPeriod", excerpt: value.billingPeriodEvidence,
                disposition: value.billingPeriod == nil ? .missing : .inferred, pages: pages)]
            // Reanalysis never silently replaces a user's existing review draft.
            record.status = .awaitingReview
        } else if !report.readiness.isAvailable {
            record.status = .awaitingReview
            record.reviewWarnings.append("Local AI unavailable. Review and file manually, or retry later.")
        } else {
            record.status = .failed; record.failureCode = "ai-processing-failed"
            record.reviewWarnings.append("AI processing did not return suggestions. Retry or file manually.")
        }
        if let suggested = record.suggested { record.suggested = try bindTagFields(suggested, create: false, context: try analysisRun(id)?.tagContext) }
        record.aiTagCatalogRevision = try analysisRun(id)?.tagContext?.revision
        record.recordRevision(); try persistStaged(record)
    }
    public func failProcessing(_ id: UUID, code: String, token: UUID) throws {
        try requireTagReady()
        var record = try processingRecord(id, token: token)
        if record.status != .approved { record.status = .failed }
        savedExtractionIDs.remove(id); record.failureCode = code
        record.reviewWarnings = [code == "ocr-required" ? "Some pages have no usable extracted text. Retry in Automatic or Force OCR, or file manually." : "Processing failed. Retry or file manually; the staged original is preserved."]
        record.processingDeviceID = nil
        record.recordRevision()
        do { try persistProcessingRecord(record) }
        catch {
            guard let localStateRoot else { throw error }
            // Cloud access may remain unavailable. Keep a recoverable display state and
            // private durable intent rather than silently leaving a finished task Processing.
            let folder = localStateRoot.appendingPathComponent("processing-recovery")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try MetadataCodec.encode(record).write(to:folder.appendingPathComponent("\(id).json"),options:.atomic)
            pendingProcessingFailures[id] = record; records[id] = record
            warnings.append("Processing stopped. Failure state is retained on this Mac; library synchronization must recover before retrying.")
            throw error
        }
    }
    public func saveDraft(_ id: UUID, draft: FilingMetadata, expectedRevision:UUID? = nil, editingBase:ReviewDraftBaseline? = nil) throws {
        try requireTagReady()
        var record = try document(id)
        guard ![.approved, .cancelled, .processing, .trashed].contains(record.status) else { throw LibraryError.invalidState }
        if let expectedRevision, expectedRevision != record.revision.id {
            guard let editingBase, editingBase.record.revision.id == expectedRevision, editingBase.permitsRebase(to:record) else { throw LibraryError.staleRevision }
        }
        record.reviewDraft = try bindTagFields(draft, create: false); record.recordRevision(); try persistStaged(record)
    }
    public func cancel(_ id: UUID) throws {
        try requireTagReady()
        var record = try document(id)
        guard ![.approved, .processing, .trashed].contains(record.status) else { throw LibraryError.invalidState }
        record.status = .cancelled; record.recordRevision(); try persistStaged(record)
    }
    public func restore(_ id: UUID) throws {
        try requireTagReady()
        var record = try document(id)
        guard record.status == .cancelled else { throw LibraryError.invalidState }
        record.status = .readyForAnalysis; record.recordRevision(); try persistStaged(record)
    }

    @discardableResult
    public func approve(_ id: UUID, fields: FilingMetadata, expectedRevision: UUID) throws -> DocumentMetadata {
        try requireIndexedWrites()
        var record = try document(id)
        guard record.revision.id == expectedRevision else { throw LibraryError.staleRevision }
        guard [.readyForAnalysis, .awaitingReview, .failed].contains(record.status) else { throw LibraryError.invalidState }
        guard fields.validationIssues.isEmpty else { throw LibraryError.invalidMetadata(fields.validationIssues) }
        let source = try documentURL(id)
        let destination = try directory(id, saved: true)
        if productionFiles != nil, let resumed = try resumeApprovedPublication(id,expectedRevision:expectedRevision,fields:fields) { return resumed }
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw LibraryError.destinationExists }
        let transactionID = UUID()
        let transactionPrefix = "transactions/\(transactionID.uuidString)"
        let transaction = try safeURL(transactionPrefix)
        try FileManager.default.createDirectory(at: transaction, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var approved = fields
        approved.filename = FilenamePolicy.sanitize(fields.filename, fileExtension: record.sourceFormat)
        approved = try bindTagFields(approved, create: true)
        revalidateEvidence(&record, prefix: "staging/\(id.uuidString)")
        // UUID directories separate identical basenames; copyItem and directory publication never replace existing files.
        let target = try safeURL("\(transactionPrefix)/\(approved.filename)")
        try FileManager.default.copyItem(at: source, to: target)
        record.approved = approved; record.status = .approved; record.storedFilePath = approved.filename
        record.failureCode = nil; record.recordRevision()
        if let path = record.analysisPath {
            let analysisSource = try safeURL("staging/\(id.uuidString)/\(path)")
            guard try Self.checksum(of: analysisSource) == record.analysisSHA256 else { throw LibraryError.integrityFailure }
            try FileManager.default.copyItem(at: analysisSource, to: safeURL("\(transactionPrefix)/\(path)"))
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let run = try decoder.decode(AnalysisRun.self, from: Data(contentsOf: analysisSource))
            guard run.schemaVersion == 1, run.documentID == id, run.sourceSHA256 == record.sha256 else { throw LibraryError.integrityFailure }
            if run.extractionArtifact != record.extractedTextPath {
                let basis = try safeURL("staging/\(id.uuidString)/\(run.extractionArtifact)")
                guard try Self.checksum(of: basis) == run.extractionSHA256 else { throw LibraryError.integrityFailure }
                try FileManager.default.copyItem(at: basis, to: safeURL("\(transactionPrefix)/\(run.extractionArtifact)"))
            }
        }
        if let path = record.extractedTextPath {
            try FileManager.default.copyItem(at: safeURL("staging/\(id.uuidString)/\(path)"), to: safeURL("\(transactionPrefix)/\(path)"))
        }
        if let preparation = record.preparation {
            try FileManager.default.createDirectory(at:safeURL("\(transactionPrefix)/preparation-sources"),withIntermediateDirectories:false)
            for source in preparation.sources {
                try FileManager.default.copyItem(at:safeURL("staging/\(id.uuidString)/\(source.archivePath)"),to:safeURL("\(transactionPrefix)/\(source.archivePath)"))
            }
        }
        if record.note != nil {
            try FileManager.default.copyItem(at:safeURL("staging/\(id.uuidString)/notes"),to:safeURL("\(transactionPrefix)/notes"))
        }
        _ = try verify(record, prefix: transactionPrefix)
        try writeRecord(record, at: "\(transactionPrefix)/metadata.json")
        if productionFiles != nil {
            return try publishApprovedTransaction(transactionPrefix,record:record)
        }
        try fault?(.beforePublication)
        do { try FileManager.default.moveItem(at:transaction,to:destination) }
        catch {
            let published = try? readRecord("documents/\(id.uuidString)/metadata.json")
            guard published?.revision.id == record.revision.id, published?.sha256 == record.sha256 else { throw error }
        }
        try fault?(.afterPublication)
        records[id] = record
        if let productionFiles { _ = try productionFiles.read(destination.appendingPathComponent("metadata.json")) }
        // Keep the staged original as a recoverable copy. Canonical approved metadata lives under documents/.
        var staged = record; staged.storedFilePath = record.sourceFormat == "txt" ? "original.txt" : "original.pdf"
        do { try writeRecord(staged, at: "staging/\(id.uuidString)/metadata.json") }
        catch { warnings.append("Filed document \(id.uuidString) is intact; its staging record needs reconciliation on restart.") }
        return record
    }

    private func entries(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: safeURL(folder).path).sorted()
    }
    private func recover() throws {
        try requireTagReady()
        try checkOpen()
        // Only transactions with approval metadata and verified bytes can be published.
        for entry in try entries("transactions") {
            guard UUID(uuidString: entry) != nil else { warnings.append("Unrecognized transaction retained."); continue }
            let prefix = "transactions/\(entry)"
            do {
                let record = try readRecord("\(prefix)/metadata.json")
                guard record.status == .approved, let approved = record.approved,
                      approved.filename == record.storedFilePath, approved.filename == FilenamePolicy.sanitize(approved.filename, fileExtension: record.sourceFormat) else { throw LibraryError.invalidState }
                _ = try verify(record, prefix: prefix)
                let target = try directory(record.id, saved: true)
                if FileManager.default.fileExists(atPath: target.path) {
                    let saved = try readRecord("documents/\(record.id.uuidString)/metadata.json")
                    guard saved.revision.id == record.revision.id, saved.sha256 == record.sha256 else { throw LibraryError.destinationExists }
                } else {
                    let staged = try readRecord("staging/\(record.id.uuidString)/metadata.json")
                    guard staged.sha256 == record.sha256, staged.revision.id == record.revision.parentID,
                          [.readyForAnalysis, .awaitingReview, .failed].contains(staged.status) else { throw LibraryError.staleRevision }
                    try FileManager.default.moveItem(at: safeURL(prefix), to: target)
                    warnings.append("Completed an interrupted approved save for \(record.id.uuidString).")
                }
            } catch { warnings.append("An incomplete or conflicting save transaction was retained for review: \(entry).") }
        }
        for entry in try entries("documents") {
            guard let id = UUID(uuidString: entry) else { warnings.append("Unrecognized saved directory retained."); continue }
            if trashEntry(id)?.state == .purged { continue }
            do {
                var record = try readRecord("documents/\(entry)/metadata.json")
                guard record.id == id, record.status == .approved, let approved = record.approved,
                      approved.filename == record.storedFilePath,
                      approved.filename == FilenamePolicy.sanitize(approved.filename, fileExtension: record.sourceFormat) else { throw LibraryError.invalidState }
                _ = try verify(record, prefix: "documents/\(entry)"); try verifyMigrationFiles(record, prefix: "documents/\(entry)")
                if record.extractionSummary?.status == .processing {
                    record.extractionSummary = record.extractionSummary?.replacingStatus(.partial)
                    record.reviewWarnings.append("Extraction was interrupted. The approved PDF is intact; rerun extraction to finish.")
                }
                revalidateEvidence(&record, prefix: "documents/\(entry)")
                records[id] = record
            } catch { warnings.append("Saved record \(entry) could not be validated; files were preserved and not shown as filed.") }
        }
        for entry in try entries("staging") {
            guard let id = UUID(uuidString: entry) else { warnings.append("Unrecognized staging directory retained."); continue }
            if records[id] != nil || trashEntry(id)?.state == .purged { continue }
            do {
                var record = try readRecord("staging/\(entry)/metadata.json")
                guard record.id == id, record.storedFilePath == (record.sourceFormat == "txt" ? "original.txt" : "original.pdf") else { throw LibraryError.invalidState }
                do {
                    _ = try verify(record, prefix: "staging/\(entry)")
                    if record.status == .processing || record.status == .pendingImport {
                        record.status = .readyForAnalysis; record.failureCode = nil
                        record.extractionSummary = record.extractionSummary?.replacingStatus(.partial)
                        record.reviewWarnings.append("Interrupted processing recovered. Analyze again or file manually.")
                        record.recordRevision(); try persistStaged(record)
                    } else if record.status == .approved {
                        record.status = .failed; record.failureCode = "approved-publication-missing"; record.recordRevision(); try persistStaged(record)
                    }
                } catch {
                    record.status = .failed; record.failureCode = "staged-integrity-or-copy-failure"
                    record.reviewWarnings = ["The staged copy is incomplete or fails integrity checks. Reimport the original; existing staging files were retained."]
                    record.recordRevision(); try persistStaged(record)
                }
                revalidateEvidence(&record, prefix: "staging/\(entry)")
                records[id] = record
            } catch { warnings.append("Staged record \(entry) could not be decoded safely; files were preserved.") }
        }
    }
}

private struct TagDocumentChange: Codable { let before: DocumentMetadata; let after: DocumentMetadata }
private struct TagJournal: Codable {
    var schemaVersion = 1
    let id: UUID
    let libraryID: UUID
    let before: TagCatalog
    let after: TagCatalog
    let changes: [TagDocumentChange]
    let requested: Int
    let failed: Int
}

extension LocalLibraryStore {
    private func requireTagReady() throws {
        try checkOpen(); try requireIndexedWrites()
        if tagRecoveryRequired { throw TagManagementError.recoveryRequired }
    }
    private func tagEncoder() -> JSONEncoder { let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; return encoder }
    private func tagDecoder() -> JSONDecoder { let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return decoder }
    private func publishTagCatalog(_ catalog: TagCatalog) throws {
        try catalog.validate()
        try writeLibraryData(tagEncoder().encode(catalog),to:safeURL("tags.json"))
        tagCatalog = catalog
    }
    private func markTagAwareLibrary() throws {
        let path = try safeURL("library.json")
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [String: Any]
        if object["schemaVersion"] as? Int == 1 {
            object["schemaVersion"] = 2
            try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted]).write(to: path, options: .atomic)
        }
    }
    private func mappedFields(_ fields: FilingMetadata, catalog: TagCatalog, preserveIDs: Bool = true) -> FilingMetadata {
        var value = fields
        if !preserveIDs || value.tagIDs == nil || value.tagIDs?.count != value.tags.count { value.tagIDs = value.tags.map(catalog.resolve) }
        return value
    }
    private func loadTagCatalog() throws {
        tagRecoveryRequired = false
        let path = try safeURL("tags.json"), journal = try safeURL("tag-operation.json")
        let exists = FileManager.default.fileExists(atPath: path.path)
        if !exists, productionFiles != nil { try? FileManager.default.startDownloadingUbiquitousItem(at:path); throw LibraryStorageError.pending("Tag catalog is not downloaded.") }
        if exists { tagCatalog = try tagDecoder().decode(TagCatalog.self, from: readLibraryData(path)); try tagCatalog.validate() }
        if FileManager.default.fileExists(atPath: journal.path) {
            tagRecoveryRequired = true
            if productionFiles != nil { warnings.append("An unfinished tag operation is retained. Resume explicitly only after synchronization/conflict review."); return }
            let result = try resumeTagChanges()
            if result.pendingRecovery { warnings.append(result.message); return }
        }
        guard !exists, !FileManager.default.fileExists(atPath: path.path) else { return }
        var migrated = TagCatalog()
        // Existing approved/draft spellings are migration input; AI-only suggestions remain proposals.
        for record in records.values {
            for fields in [record.approved, record.reviewDraft].compactMap({ $0 }) {
                for name in fields.tags { try migrated.create(name, legacy: true) }
            }
        }
        var changes: [TagDocumentChange] = []
        for before in records.values {
            var after = before
            if let fields = before.approved, !fields.tags.isEmpty { after.approved = mappedFields(fields, catalog: migrated) }
            if let fields = before.reviewDraft, !fields.tags.isEmpty { after.reviewDraft = mappedFields(fields, catalog: migrated) }
            if let fields = before.suggested, !fields.tags.isEmpty { after.suggested = mappedFields(fields, catalog: migrated) }
            if after != before { after.recordRevision(); changes.append(.init(before: before, after: after)) }
        }
        try markTagAwareLibrary()
        if changes.isEmpty { try publishTagCatalog(migrated) }
        else {
            let plan = TagJournal(id: UUID(), libraryID: libraryID, before: tagCatalog, after: migrated, changes: changes, requested: changes.count, failed: 0)
            let result = try startTagChanges(plan)
            if result.pendingRecovery { warnings.append(result.message) }
        }
    }
    private func bindTagFields(_ fields: FilingMetadata, create: Bool, context: AITagContext? = nil) throws -> FilingMetadata {
        var result = fields, updated = tagCatalog
        result.tagIDs = try fields.tags.enumerated().map { index, name in
            if let pinned = context?.entries.first(where: { TagCatalog.exact($0.name) == TagCatalog.exact(name) }),
               let current = updated.active.first(where: { $0.id == pinned.id }) {
                result.tags[index] = current.name; return current.id
            }
            if let id = updated.resolve(name) { return id }
            guard create else { return nil }
            if updated.active.contains(where: { TagCatalog.key($0.name) == TagCatalog.key(name) }) { throw TagManagementError.ambiguousName }
            return try updated.create(name)
        }
        if updated != tagCatalog { try publishTagCatalog(updated) } // Explicit approval/creation only; unused tags remain valid if filing later fails.
        return result
    }
    public func performTagOperation(_ operation: TagOperation) throws -> TagMutationReport {
        try requireTagReady()
        var updated = tagCatalog
        let source: UUID?, target: UUID?, selected: Set<UUID>?, removing: Bool
        switch operation {
        case .create(let name):
            try updated.create(name); try publishTagCatalog(updated)
            return .init(operationID: nil, completed: 0, requested: 0, failed: 0, pendingRecovery: false)
        case .rename(let id, let name): try updated.rename(id, to: name); source = id; target = id; selected = nil; removing = false
        case .merge(let id, let into): try updated.retire(id, into: into); source = id; target = into; selected = nil; removing = false
        case .delete(let id): try updated.retire(id); source = id; target = nil; selected = nil; removing = true
        case .assign(let id, let documents): source = nil; target = id; selected = documents; removing = false
        case .remove(let id, let documents): source = id; target = nil; selected = documents; removing = true
        }
        if let target, !updated.active.contains(where: { $0.id == target }) { throw TagManagementError.missingTag }
        if let source, !tagCatalog.active.contains(where: { $0.id == source }) { throw TagManagementError.missingTag }
        var changes: [TagDocumentChange] = [], failed = 0
        let candidates = selected ?? Set(records.values.filter { record in
            [record.approved, record.reviewDraft, record.suggested].compactMap { $0 }.contains { tagCatalog.identifiers(in: $0).contains(source!) }
        }.map(\.id))
        for id in candidates.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let before = records[id], before.status != .processing, before.status != .trashed, !savedExtractionIDs.contains(id),
                  (try? verify(before, prefix: base(before))) != nil else { failed += 1; continue }
            func transform(_ fields: FilingMetadata) -> FilingMetadata {
                var value = mappedFields(fields, catalog: tagCatalog)
                let ids = value.tagIDs ?? []; var names: [String] = []; var result: [UUID?] = []
                for index in value.tags.indices {
                    let old = ids[index]
                    if old == source, source != nil {
                        if removing { continue }
                        if let target, let name = updated.active.first(where: { $0.id == target })?.name {
                            if source != nil, source != target, result.contains(where: { $0 == target }) { continue }
                            names.append(name); result.append(target)
                        }
                    } else {
                        if source != nil, source != target, let target, old == target, result.contains(where: { $0 == target }) { continue }
                        names.append(value.tags[index]); result.append(old)
                    }
                }
                if source == nil, let target, !result.contains(where: { $0 == target }), let tag = updated.active.first(where: { $0.id == target }) { names.append(tag.name); result.append(target) }
                value.tags = names; value.tagIDs = result; return value
            }
            var after = before
            if selected != nil {
                if before.status == .approved, let fields = before.approved { after.approved = transform(fields) }
                else { after.reviewDraft = transform(before.reviewDraft ?? before.suggested ?? FilingMetadata(filename: before.originalFilename)) }
            } else {
                after.approved = before.approved.map(transform); after.reviewDraft = before.reviewDraft.map(transform); after.suggested = before.suggested.map(transform)
            }
            if after != before { after.recordRevision(); changes.append(.init(before: before, after: after)) }
        }
        if selected == nil, failed > 0 { throw TagManagementError.affectedDocumentUnavailable }
        let plan = TagJournal(id: UUID(), libraryID: libraryID, before: tagCatalog, after: updated, changes: changes, requested: changes.count, failed: failed)
        return try startTagChanges(plan)
    }
    private func startTagChanges(_ plan: TagJournal) throws -> TagMutationReport {
        try plan.before.validate(); try plan.after.validate()
        try writeLibraryData(tagEncoder().encode(plan),to:safeURL("tag-operation.json"))
        tagRecoveryRequired = true
        do { try tagFault?(0); return try applyTagJournal(plan) }
        catch { return tagProgress(plan) }
    }
    public func resumeTagChanges() throws -> TagMutationReport {
        try checkOpen()
        let plan = try tagDecoder().decode(TagJournal.self, from: Data(contentsOf: safeURL("tag-operation.json")))
        guard plan.schemaVersion == 1, plan.libraryID == libraryID else { throw TagManagementError.invalidCatalog }
        tagRecoveryRequired = true
        do { return try applyTagJournal(plan) } catch { return tagProgress(plan) }
    }
    private func tagProgress(_ plan: TagJournal) -> TagMutationReport {
        let completed = plan.changes.count { records[$0.after.id]?.revision.id == $0.after.revision.id }
        return .init(operationID: plan.id, completed: completed, requested: plan.requested, failed: plan.failed, pendingRecovery: true)
    }
    private func applyTagJournal(_ plan: TagJournal) throws -> TagMutationReport {
        try plan.before.validate(); try plan.after.validate()
        let catalogExists = FileManager.default.fileExists(atPath: try safeURL("tags.json").path)
        guard tagCatalog == plan.before || tagCatalog.revision.id == plan.before.revision.id || tagCatalog.revision.id == plan.after.revision.id || !catalogExists else { throw LibraryError.staleRevision }
        for (index, change) in plan.changes.enumerated() {
            guard change.before.id == change.after.id, change.before.sha256 == change.after.sha256, change.before.storedFilePath == change.after.storedFilePath,
                  change.before.status == change.after.status, let current = records[change.before.id] else { throw TagManagementError.invalidCatalog }
            guard change.after.revision.parentID == change.before.revision.id else { throw TagManagementError.invalidCatalog }
            func withoutTags(_ fields: FilingMetadata?) -> FilingMetadata? {
                guard var fields else { return nil }; fields.tags = []; fields.tagIDs = nil; return fields
            }
            var expected = change.before, actual = change.after
            if expected.reviewDraft == nil, actual.reviewDraft != nil { expected.reviewDraft = expected.suggested ?? FilingMetadata(filename: expected.originalFilename) }
            expected.approved = withoutTags(expected.approved); expected.reviewDraft = withoutTags(expected.reviewDraft); expected.suggested = withoutTags(expected.suggested)
            actual.approved = withoutTags(actual.approved); actual.reviewDraft = withoutTags(actual.reviewDraft); actual.suggested = withoutTags(actual.suggested)
            actual.modifiedAt = expected.modifiedAt; actual.revision = expected.revision
            guard expected == actual else { throw TagManagementError.invalidCatalog }
            _ = try verify(current, prefix: base(current))
            if current.revision.id != change.after.revision.id {
                guard current.revision.id == change.before.revision.id else { throw LibraryError.staleRevision }
                try writeRecord(change.after, at: "\(try base(change.after))/metadata.json")
                records[change.after.id] = change.after
            }
            try tagFault?(index + 1)
        }
        try publishTagCatalog(plan.after)
        let history = try safeURL("tag-history")
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let archive = try safeURL("tag-history/" + plan.id.uuidString + ".json")
        if !FileManager.default.fileExists(atPath: archive.path) { try tagEncoder().encode(plan).write(to: archive, options: [.withoutOverwriting]) }
        if let productionFiles { try productionFiles.remove(safeURL("tag-operation.json")) } else { try FileManager.default.removeItem(at:safeURL("tag-operation.json")) }
        tagRecoveryRequired = false
        warnings.removeAll { $0.hasPrefix("Tag operation interrupted:") }
        return .init(operationID: plan.id, completed: plan.changes.count, requested: plan.requested, failed: plan.failed, pendingRecovery: false)
    }
}

// MARK: - Isolated, restartable ENEX migration

enum MigrationSavePoint: Sendable { case archived, prepared, beforePublication(Int), afterPublication(Int) }
private struct MigrationEntry: Codable {
    var id = UUID(), note: MigrationParsedNote, state = "prepared"
    var record: DocumentMetadata?
    var diagnostics: [String] = []
}
private struct MigrationCheckpoint: Codable {
    var schemaVersion = 1, revision = 1
    var libraryID: UUID, exportSHA256: String, originalFilename: String, mapping: ENEXMigrationMapping
    var exportAttributes: [String:String] = [:], entries: [MigrationEntry] = []
    var parsed = false
    var sessionID:UUID?
}

extension LocalLibraryStore {
    /// Intentionally unavailable for an ordinary/personal library. No migration wizard yet.
    public static func openMigrationTestLibrary(at root: URL) async throws -> LocalLibraryStore {
        guard root.deletingLastPathComponent().lastPathComponent == "MigrationTestLibraries", UUID(uuidString: root.lastPathComponent) != nil else { throw LibraryError.unsuitableRoot }
        let store = try await open(at: root)
        do { try await store.authorizeMigrationTestRoot(); return store }
        catch { await store.close(); throw error }
    }
    public func authorizeProductionMigration(destinationLibraryID: UUID) throws {
        try requireIndexedWrites()
        try checkOpen(); guard storageKind.isProduction, destinationLibraryID == libraryID else { throw LibraryError.unsuitableRoot }
        try productionFiles?.checkConflicts(); productionMigrationAuthorized = true
    }
    public func authorizeActiveLibraryImport(destinationLibraryID:UUID) async throws {
        while reconciliationRunning { try await Task.sleep(for:.milliseconds(50)) }
        try checkOpen(); try requireIndexedWrites()
        guard storageKind != .demonstration, destinationLibraryID == libraryID else { throw LibraryError.unsuitableRoot }
        try productionFiles?.checkConflicts(); productionMigrationAuthorized=true
    }
    private func migrationPrefix(_ hash:String,sessionID:UUID? = nil) throws -> String {
        guard hash.range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil else { throw LibraryError.unsafePath }
        return "migrations/\(hash)" + (sessionID.map { "/sessions/\($0)" } ?? "")
    }
    public func endProductionMigration() { productionMigrationAuthorized = false }
    public func savedProductionMigrationPlans() throws -> [ENEXWizardPlan] {
        try checkOpen(); let folder = try safeURL("wizard-plans")
        guard FileManager.default.fileExists(atPath:folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).filter { $0.pathExtension == "json" }.map {
            let plan = try tagDecoder().decode(ENEXWizardPlan.self,from:readLibraryData($0))
            guard plan.libraryID == libraryID else { throw LibraryError.staleRevision }; return plan
        }
    }
    private func authorizeMigrationTestRoot() throws {
        let marker = try safeURL("migration-test.json")
        if FileManager.default.fileExists(atPath: marker.path) {
            let identity = try JSONDecoder().decode(UUID.self, from: readLibraryData(marker))
            guard identity == libraryID else { throw LibraryError.unsuitableRoot }
        } else {
            guard records.isEmpty else { throw LibraryError.unsuitableRoot }
            try migrationWrite(JSONEncoder().encode(libraryID), to: marker)
        }
    }
    private func requireMigrationTestRoot() throws {
        try checkOpen(); try requireTagReady()
        if productionMigrationAuthorized { try productionFiles?.checkConflicts(); return }
        if storageKind.isProduction { throw LibraryError.unsuitableRoot }
        guard storageKind == .test else { throw LibraryError.unsuitableRoot }
        guard root.deletingLastPathComponent().lastPathComponent == "MigrationTestLibraries", UUID(uuidString: root.lastPathComponent) != nil,
              try JSONDecoder().decode(UUID.self, from: readLibraryData(safeURL("migration-test.json"))) == libraryID else { throw LibraryError.unsuitableRoot }
    }
    private func migrationWrite(_ data: Data, to url: URL) throws {
        try requireIndexedWrites()
        if let productionFiles, url.path.hasPrefix(root.path+"/") {
            var payload = data
            // Operational plans can revisit identical states within one timestamp second.
            // A unique publication token keeps legitimate retries distinct in the revision graph.
            if url.lastPathComponent == "checkpoint.json" || url.deletingLastPathComponent().lastPathComponent == "wizard-plans" {
                guard var object = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw LibraryError.invalidState }
                object["_storageRevision"] = UUID().uuidString
                payload = try JSONSerialization.data(withJSONObject:object,options:.sortedKeys)
            }
            try productionFiles.write(payload,to:url)
        } else {
            try data.write(to:url,options:.atomic)
            let file=try FileHandle(forWritingTo:url); defer { try? file.close() }; try file.synchronize()
        }
        // The coordinated production writer already synchronizes the file itself.
        try syncMigrationDirectory(url.deletingLastPathComponent())
    }
    private func syncMigrationDirectory(_ url: URL) throws {
        let fd = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW); guard fd >= 0 else { throw LibraryError.unsafePath }; defer { Darwin.close(fd) }
        guard fsync(fd) == 0 else { throw LibraryError.invalidState }
    }
    private func writeMigrationCheckpoint(_ checkpoint: inout MigrationCheckpoint) throws {
        checkpoint.revision += 1
        try migrationWrite(tagEncoder().encode(checkpoint), to: safeURL("\(try migrationPrefix(checkpoint.exportSHA256,sessionID:checkpoint.sessionID))/checkpoint.json"))
    }
    private func validateMigrationMapping(_ mapping: ENEXMigrationMapping) throws {
        guard let notebook = notebookCatalog.notebooks.first(where: { $0.id == mapping.notebookID }), notebook.parentGroupID == mapping.parentGroupID else { throw LibraryError.invalidMetadata(["Choose an existing notebook and its actual parent group explicitly."]) }
        var names: Set<Data> = []
        for choice in mapping.tags {
            guard names.insert(Data(choice.source.utf8)).inserted, tagCatalog.active.contains(where: { $0.id == choice.targetID }) else { throw LibraryError.invalidMetadata(["Tag reconciliation contains duplicate source spellings or unavailable target tags."]) }
        }
    }
    public func migrateENEX(from source: URL, mapping: ENEXMigrationMapping, decisions: ENEXMigrationDecisions = .init(), cancelled: @escaping @Sendable () -> Bool = { false }) throws -> ENEXMigrationReconciliation {
        try migrateENEX(from: source, mapping: mapping, decisions: decisions, cancelled: cancelled, fault: nil)
    }
    func migrateENEX(from source: URL, mapping: ENEXMigrationMapping, decisions: ENEXMigrationDecisions = .init(), cancelled: @escaping @Sendable () -> Bool = { false }, fault: (@Sendable (MigrationSavePoint) throws -> Void)?) throws -> ENEXMigrationReconciliation {
        try requireMigrationTestRoot(); try validateMigrationMapping(mapping)
        guard source.isFileURL, try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw LibraryError.unsafePath }
        let hash = try Self.checksum(of: source), prefix = "migrations/\(hash)"
        let folder = try safeURL(prefix)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let journal = try safeURL("\(prefix)/checkpoint.json")
        var checkpoint: MigrationCheckpoint
        if FileManager.default.fileExists(atPath: journal.path) {
            checkpoint = try tagDecoder().decode(MigrationCheckpoint.self, from: readLibraryData(journal))
            guard checkpoint.schemaVersion == 1, checkpoint.libraryID == libraryID, checkpoint.exportSHA256 == hash, checkpoint.mapping == mapping else { throw LibraryError.staleRevision }
        } else {
            checkpoint = .init(libraryID: libraryID, exportSHA256: hash, originalFilename: source.lastPathComponent, mapping: mapping)
        }
        _ = try archiveWizardSource(source, hash: hash)
        try writeMigrationCheckpoint(&checkpoint); try fault?(.archived)
        return try runMigration(&checkpoint, decisions: decisions, cancelled: cancelled, fault: fault)
    }
    public func resumeENEXMigration(exportSHA256 hash: String, sessionID:UUID? = nil, decisions: ENEXMigrationDecisions = .init(), cancelled: @escaping @Sendable () -> Bool = { false }, progress: @escaping @Sendable (MigrationExecutionProgress) -> Void = { _ in }) throws -> ENEXMigrationReconciliation {
        try requireMigrationTestRoot()
        guard hash.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else { throw LibraryError.unsafePath }
        var checkpoint = try tagDecoder().decode(MigrationCheckpoint.self, from: readLibraryData(safeURL("\(try migrationPrefix(hash,sessionID:sessionID))/checkpoint.json")))
        guard checkpoint.schemaVersion == 1, checkpoint.libraryID == libraryID, checkpoint.exportSHA256 == hash, checkpoint.sessionID == sessionID else { throw LibraryError.staleRevision }
        try validateMigrationMapping(checkpoint.mapping)
        guard try Self.checksum(of: safeURL("migrations/\(hash)/source.enex")) == hash else { throw LibraryError.integrityFailure }
        return try runMigration(&checkpoint, decisions: decisions, cancelled: cancelled, fault: nil, progress: progress)
    }
    private func runMigration(_ checkpoint: inout MigrationCheckpoint, decisions: ENEXMigrationDecisions, cancelled: @escaping @Sendable () -> Bool, fault: (@Sendable (MigrationSavePoint) throws -> Void)?, progress: @escaping @Sendable (MigrationExecutionProgress) -> Void = { _ in }) throws -> ENEXMigrationReconciliation {
        let prefix = try migrationPrefix(checkpoint.exportSHA256,sessionID:checkpoint.sessionID), fm = FileManager.default
        try validateMigrationMapping(checkpoint.mapping)
        try loadTrashCatalogs()
        if !checkpoint.parsed {
            let work = try safeURL("\(prefix)/work")
            if fm.fileExists(atPath: work.path) { try fm.removeItem(at: work) }
            try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let parsed: ENEXMigrationParser
            do { parsed = try ENEXMigrationParser.parse(safeURL("migrations/\(checkpoint.exportSHA256)/source.enex"), into: work, cancelled: cancelled) }
            catch is CancellationError {
                var report = ENEXMigrationReconciliation(exportSHA256: checkpoint.exportSHA256, total: 0)
                report.cancelled = true; report.totalIsKnown = false; report.diagnostics = ["Parsing cancelled before complete note count; archive/checkpoint retained for resume."]
                return report
            }
            checkpoint.entries = parsed.notes.map { MigrationEntry(note: $0) }; checkpoint.exportAttributes = parsed.exportAttributes; checkpoint.parsed = true
            try writeMigrationCheckpoint(&checkpoint); try fault?(.prepared)
        }
        var imported: Set<UUID> = [], stopped = false
        // Version 3 prevents older PDF-only binaries from modifying migrated records.
        let marker = try safeURL("library.json")
        var manifest = try JSONSerialization.jsonObject(with: readLibraryData(marker)) as? [String:Any] ?? [:]
        manifest["schemaVersion"] = max(storageKind.isProduction ? 4 : 3,manifest["schemaVersion"] as? Int ?? 3); try migrationWrite(JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]), to: marker)
        var rebuildOrdinals:Set<Int>=[]
        for entry in checkpoint.entries {
            guard let choice=decisions.deletedNotes?[entry.note.ordinal], choice.state == .purged,
                  let deleted=trashEntry(choice.documentID), deleted.state == .purged, deleted.purgeComplete, deleted.revision.id == choice.trashRevision,
                  matchesMigration(deleted,id:entry.id,export:checkpoint.exportSHA256,ordinal:entry.note.ordinal,fingerprint:entry.note.files.first(where:{ $0.path == "source-note.xml" })?.sha256),
                  activeMigrationRecord(export:checkpoint.exportSHA256,ordinal:entry.note.ordinal,fingerprint:entry.note.files.first(where:{ $0.path == "source-note.xml" })?.sha256) == nil,
                  !fm.fileExists(atPath:(try? safeURL("\(prefix)/work/\(entry.note.ordinal)"))?.path ?? "") else { continue }
            rebuildOrdinals.insert(entry.note.ordinal)
        }
        if !rebuildOrdinals.isEmpty {
            let rebuild=try safeURL("\(prefix)/deleted-rebuild-\(UUID())")
            try fm.createDirectory(at:rebuild,withIntermediateDirectories:false)
            defer { try? fm.removeItem(at:rebuild) }
            let parsed=try ENEXMigrationParser.parse(safeURL("migrations/\(checkpoint.exportSHA256)/source.enex"),into:rebuild,cancelled:cancelled)
            for entry in checkpoint.entries where rebuildOrdinals.contains(entry.note.ordinal) {
                guard let fresh=parsed.notes.first(where:{ $0.ordinal == entry.note.ordinal }), fresh.files == entry.note.files else { throw LibraryError.integrityFailure }
                try fm.moveItem(at:rebuild.appendingPathComponent(String(entry.note.ordinal)),to:safeURL("\(prefix)/work/\(entry.note.ordinal)"))
            }
        }
        var importedProgress=0, skippedProgress=0, failedProgress=0
        for index in checkpoint.entries.indices {
            if cancelled() { stopped=true; break }
            defer {
                let state=checkpoint.entries[index].state
                if state == "imported" { importedProgress += 1 } else if state == "skipped" { skippedProgress += 1 } else if state == "failed" || state == "unresolved" { failedProgress += 1 }
                var update=MigrationExecutionProgress(completed:index+1,total:checkpoint.entries.count,stage:"Importing notes")
                update.noteTitle=checkpoint.entries[index].note.title; update.imported=importedProgress; update.skipped=skippedProgress; update.failed=failedProgress; progress(update)
            }
            var entry = checkpoint.entries[index]
            let ordinal = entry.note.ordinal, workPath = "\(prefix)/work/\(ordinal)"
            let fingerprint = entry.note.files.first(where:{ $0.path == "source-note.xml" })?.sha256
            if decisions.skipOrdinals.contains(ordinal) {
                entry.state="skipped"; entry.diagnostics=["Intentionally skipped by the migration plan."]
                checkpoint.entries[index]=entry; try writeMigrationCheckpoint(&checkpoint); continue
            }
            let active = checkpoint.sessionID == nil ? activeMigrationRecord(export:checkpoint.exportSHA256,ordinal:ordinal,fingerprint:fingerprint) : records[entry.id].flatMap { $0.status == .approved && trashEntry($0.id)?.state != .purged ? $0 : nil }
            if let active {
                // A recovered/reimported note may have a different UUID or source export.
                // Verify before recognizing it; never create a second active copy.
                do { try verifyMigrationFiles(active,prefix:base(active)); _ = try verify(active,prefix:base(active)); entry.id=active.id; entry.record=active; entry.state="imported"; entry.diagnostics=[] }
                catch { entry.state="failed"; entry.diagnostics=["Existing active note could not be verified; no duplicate created."] }
                checkpoint.entries[index]=entry; try writeMigrationCheckpoint(&checkpoint); continue
            }
            let deleted = checkpoint.sessionID == nil ? deletedMigrationEntry(id:entry.id,export:checkpoint.exportSHA256,ordinal:ordinal,fingerprint:fingerprint) : (decisions.deletedNotes?[ordinal]).flatMap { trashEntry($0.documentID) } ?? trashEntry(entry.id)
            if let deleted, deleted.state != .active {
                guard matchesMigration(deleted,id:entry.id,export:checkpoint.exportSHA256,ordinal:ordinal,fingerprint:fingerprint) else { throw LibraryError.staleRevision }
                guard let choice=decisions.deletedNotes?[ordinal], choice.documentID == deleted.id, choice.trashRevision == deleted.revision.id, choice.state == deleted.state else {
                    entry.state="skipped"; entry.diagnostics=[deleted.state == .trashed ? "Note is in Trash. Restore requires explicit confirmation." : "Previously permanently deleted note intentionally not reimported without explicit confirmation."]
                    checkpoint.entries[index]=entry; try writeMigrationCheckpoint(&checkpoint); continue
                }
                if cancelled() { stopped=true; continue }
                if deleted.state == .trashed {
                    do {
                        let saved=try document(deleted.id)
                        try verifyMigrationFiles(saved,prefix:base(saved)); _ = try verify(saved,prefix:base(saved))
                        let restored=try performTrashAction(.restore,selections:[.init(id:saved.id,metadataRevision:saved.revision.id,trashRevision:deleted.revision.id)])
                        guard restored.succeeded == 1 else { throw LibraryError.staleRevision }
                        entry.id=saved.id; entry.record=try document(saved.id); entry.state="imported"; entry.diagnostics=["Restored retained note and verified attachments; original assignments preserved."]
                        imported.insert(saved.id)
                    } catch { entry.state="failed"; entry.diagnostics=["Restore could not verify the retained note or deletion revision; nothing reimported."] }
                    checkpoint.entries[index]=entry; try writeMigrationCheckpoint(&checkpoint); continue
                }
                guard deleted.purgeComplete, trashEntry(choice.replacementID) == nil, records[choice.replacementID] == nil else {
                    entry.state="unresolved"; entry.diagnostics=["Deletion recovery is incomplete or this reimport decision has already been consumed. Confirm a fresh plan decision."]
                    checkpoint.entries[index]=entry; try writeMigrationCheckpoint(&checkpoint); continue
                }
                if entry.id != choice.replacementID { entry.record=nil }
                entry.id=choice.replacementID; entry.state="prepared"
                checkpoint.entries[index]=entry; try writeMigrationCheckpoint(&checkpoint)
            }
            let destination="documents/\(entry.id.uuidString)"
            // Directory publication may have completed before the last checkpoint write.
            if fm.fileExists(atPath: try safeURL(destination).path) {
                do {
                    let existing = try readRecord("\(destination)/metadata.json")
                    guard existing.id == entry.id, existing.migration?.exportSHA256 == checkpoint.exportSHA256, existing.migration?.noteOrdinal == ordinal, existing.migration?.files == entry.note.files else { throw LibraryError.staleRevision }
                    _ = try verify(existing, prefix: destination); try verifyMigrationFiles(existing, prefix: destination)
                    records[entry.id] = existing; entry.state = "imported"; entry.record = existing
                } catch { entry.state = "failed"; entry.diagnostics = ["Published record could not be verified; preserved for repair."] }
                checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue
            }
            if cancelled() { stopped = true; continue }
            if entry.state == "imported" { entry.state = "failed"; entry.diagnostics = ["Previously published record is missing; no replacement created."]; checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue }
            if decisions.skipOrdinals.contains(ordinal) || (entry.state == "skipped" && !decisions.retrySkippedOrdinals.contains(ordinal) && decisions.deletedNotes?[ordinal] == nil) { entry.state = "skipped"; checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue }
            if entry.note.invalid {
                entry.state = "unresolved"; entry.diagnostics = ["Resource decoding or declared hashes failed. Complete source retained; publication withheld."]
                checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue
            }
            do {
                let files = entry.note.files
                guard files.count >= 2 else { throw LibraryError.integrityFailure }
                for file in files {
                    let path = try safeURL("\(workPath)/\(file.path)")
                    guard try Self.checksum(of: path) == file.sha256, Int64(try path.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? -1) == file.bytes else { throw LibraryError.integrityFailure }
                }
                let fingerprint = files.first(where: { $0.path == "source-note.xml" })!.sha256
                let candidates = records.values.filter { $0.migration?.exportSHA256 != checkpoint.exportSHA256 && $0.migration?.fingerprint == fingerprint }.map(\.id).sorted { $0.uuidString < $1.uuidString }
                if checkpoint.sessionID == nil && !candidates.isEmpty && !decisions.retainOverlapOrdinals.contains(ordinal) {
                    entry.state = "unresolved"; entry.diagnostics = ["Potential overlapping note requires an explicit retain-or-skip decision; never deduplicated by title or attachment alone."]
                    checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue
                }
                var fields = FilingMetadata(filename: "content.enml", title: entry.note.title, notebookID: checkpoint.mapping.notebookID, tags: entry.note.tags)
                var ids: [UUID?] = [], mappedTags: [String] = [], catalog = tagCatalog
                for tag in entry.note.tags {
                    let id: UUID
                    if let explicit = checkpoint.mapping.tags.first(where: { Data($0.source.utf8) == Data(tag.utf8) }) { id = explicit.targetID }
                    else if checkpoint.mapping.tagPolicy == .preserveDistinctSpellings { id = try catalog.create(tag, legacy: true) }
                    else { throw LibraryError.invalidMetadata(["Tag association requires explicit reconciliation."]) }
                    if !ids.contains(id) { ids.append(id); mappedTags.append(catalog.active.first(where: { $0.id == id })!.name) }
                }
                fields.tagIDs = ids; fields.tags = mappedTags
                let enml = try String(contentsOf: safeURL("\(workPath)/content.enml"), encoding: .utf8)
                let unpadded = String(String.UnicodeScalarView(enml.unicodeScalars.drop(while: { [0x20,0x09,0x0A,0x0D,0xFEFF].contains($0.value) })))
                let observer = ENMLDelegate(), parser = XMLParser(data: Data((unpadded.hasPrefix("<?xml") ? unpadded : enml).utf8))
                parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = observer
                let valid = parser.parse() && observer.root
                var warnings = entry.note.warnings + observer.warnings
                if !valid { warnings.append("Malformed or unsupported ENML preserved verbatim; no active rendering.") }
                if observer.encrypted { warnings.append("Encrypted source retained; user-led decryption required.") }
                if observer.internalLinks { warnings.append("Internal note links retained and unresolved; no remote resolution.") }
                if valid {
                    for media in observer.media {
                        let hash = (media["hash"] ?? "").lowercased()
                        guard hash.count == 32, hash.allSatisfy({ $0.isASCII && $0.isHexDigit }), entry.note.resources.contains(where: { $0.md5 == hash }) else { throw LibraryError.invalidMetadata(["ENML media hash has no matching decoded resource."]) }
                        if let mime = media["type"], !entry.note.resources.contains(where: { $0.md5 == hash && $0.mime.lowercased() == mime.lowercased() }) { warnings.append("Media MIME differs from matching resource; both source values retained.") }
                    }
                    let referenced = Set(observer.media.compactMap { $0["hash"]?.lowercased() })
                    if entry.note.resources.contains(where: { $0.md5.map { !referenced.contains($0) } ?? true }) { warnings.append("Unreferenced attachment retained with its note.") }
                }
                if !candidates.isEmpty { warnings.append("Potential overlap explicitly retained as a distinct note.") }
                var kind: MigratedRecordKind = .richNote
                if entry.note.resources.count == 1, !observer.hasText {
                    let mime = entry.note.resources[0].mime
                    kind = mime == "application/pdf" ? .pdf : mime.hasPrefix("image/") ? .image : .nativeFile
                } else if !entry.note.resources.isEmpty { kind = .composite }
                for resource in entry.note.resources where resource.mime != "application/pdf" && !resource.mime.hasPrefix("image/") { warnings.append("Native/unsupported attachment retained; no execution or automatic preview.") }
                var record = DocumentMetadata(id: entry.id, originalFilename: checkpoint.originalFilename, sourceFormat: "enml", fileSize: files[0].bytes, sha256: files[0].sha256, importSource: "Evernote ENEX migration", originalCreatedAt:OriginalNoteDates.parse(entry.note.created), originalModifiedAt:OriginalNoteDates.parse(entry.note.updated))
                record.status = .approved; record.storedFilePath = "content.enml"; record.approved = fields; record.reviewWarnings = warnings
                record.migration = .init(exportSHA256: checkpoint.exportSHA256, archivePath: "migrations/\(checkpoint.exportSHA256)/source.enex", noteOrdinal: ordinal, fingerprint: fingerprint, kind: kind, sourceCreated: entry.note.created, sourceUpdated: entry.note.updated, sourceTags: entry.note.tags, sourceAttributes: entry.note.attributes, resources: entry.note.resources, files: files, potentialDuplicateIDs: candidates)
                if let prepared=entry.record {
                    // Reusing the exact durable proposal keeps interrupted/rebuilt publication
                    // idempotent instead of inventing a fresh revision for the same document.
                    guard prepared.id == entry.id, prepared.approved == fields, prepared.migration?.files == files,
                          prepared.migration?.exportSHA256 == checkpoint.exportSHA256, prepared.migration?.noteOrdinal == ordinal else { throw LibraryError.staleRevision }
                    record=prepared
                }
                // Persist tag identities before the proposal references them, so a crash
                // cannot leave a prepared record bound to uncommitted random tag UUIDs.
                if catalog != tagCatalog {
                    try catalog.validate()
                    try migrationWrite(tagEncoder().encode(catalog), to: safeURL("tags.json")); tagCatalog = catalog
                }
                entry.record = record; entry.state = "prepared"; entry.diagnostics = []
                checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint)
                try migrationWrite(MetadataCodec.encode(record), to: safeURL("\(workPath)/metadata.json"))
                var verification=MigrationExecutionProgress(completed:index,total:checkpoint.entries.count,stage:"Verifying attachments")
                verification.noteTitle=entry.note.title; verification.imported=importedProgress; verification.skipped=skippedProgress; verification.failed=failedProgress; progress(verification)
                try verifyMigrationFiles(record, prefix: workPath)
                try fault?(.beforePublication(ordinal))
                try fm.moveItem(at: safeURL(workPath), to: safeURL(destination)); try syncMigrationDirectory(safeURL("documents")); try syncMigrationDirectory(safeURL("\(prefix)/work"))
                try productionFiles?.didPublishMigrationWork(from:safeURL("\(workPath)/metadata.json"),to:safeURL("\(destination)/metadata.json"))
                records[entry.id] = record; imported.insert(entry.id)
            } catch let error as LibraryError {
                entry.state = error == .integrityFailure ? "failed" : "unresolved"; entry.diagnostics = [error == .integrityFailure ? "Staged file integrity failed; source and staging preserved." : "Mapping, media validation or publication requires review; source preserved."]
                checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue
            } catch {
                entry.state = "failed"; entry.diagnostics = ["Publication failed; source/staged data retained for retry."]
                checkpoint.entries[index] = entry; try writeMigrationCheckpoint(&checkpoint); continue
            }
            try fault?(.afterPublication(ordinal))
            checkpoint.entries[index].state = "imported"; try writeMigrationCheckpoint(&checkpoint)
        }
        var report = ENEXMigrationReconciliation(exportSHA256: checkpoint.exportSHA256, total: checkpoint.entries.count); report.cancelled = stopped
        for entry in checkpoint.entries {
            switch entry.state {
            case "imported": if imported.contains(entry.id) { report.imported += 1 } else { report.alreadyImported += 1 }
            case "failed": report.failed += 1
            case "skipped": report.skipped += 1
            default: report.unresolved += 1
            }
            report.diagnostics += entry.diagnostics.map { "Note \(entry.note.ordinal): \($0)" }
        }
        var indexing=MigrationExecutionProgress(completed:checkpoint.entries.count,total:checkpoint.entries.count,stage:"Indexing local search")
        indexing.imported=report.imported+report.alreadyImported; indexing.skipped=report.skipped; indexing.failed=report.failed+report.unresolved; progress(indexing)
        do { try synchronizeSearchIndex(cancelled:cancelled) } catch { report.indexPending=true; report.diagnostics.append("Search index refresh pending; retry the import to finish indexing without creating new copies.") }
        if cancelled() { report.cancelled=true; report.indexPending=true }
        if checkpoint.entries.contains(where:{ entry in
            guard entry.state == "imported", let record=records[entry.id] else { return false }
            return searchIndex?.revisions[entry.id.uuidString] != backgroundSearchRevision(record)
        }) { report.indexPending=true; report.diagnostics.append("Imported content is retained; its search indexing is not complete.") }
        return report
    }
    private func verifyMigrationFiles(_ record: DocumentMetadata, prefix: String) throws {
        guard let migration = record.migration else { return }
        guard migration.schemaVersion == 1, !migration.files.isEmpty,
              migration.exportSHA256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              migration.archivePath == "migrations/\(migration.exportSHA256)/source.enex" else { throw LibraryError.invalidState }
        if !verifiedMigrationArchives.contains(migration.exportSHA256) {
            guard try Self.checksum(of: safeURL(migration.archivePath)) == migration.exportSHA256 else { throw LibraryError.integrityFailure }
            verifiedMigrationArchives.insert(migration.exportSHA256)
        }
        for file in migration.files {
            let url = try safeURL("\(prefix)/\(file.path)")
            if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
            guard Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? -1) == file.bytes, try Self.checksum(of: url) == file.sha256 else { throw LibraryError.integrityFailure }
        }
    }
}

private struct WizardPreparedSource: Codable {
    var schemaVersion = 1, libraryID: UUID, hash: String, originalFilename: String, notes: [MigrationParsedNote], exportAttributes: [String:String]
}
extension LocalLibraryStore {
    private func archiveWizardSource(_ source: URL, hash: String) throws -> URL {
        let folder = try safeURL("migrations/\(hash)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let archive = try safeURL("migrations/\(hash)/source.enex")
        if !FileManager.default.fileExists(atPath: archive.path) {
            let pending = try safeURL("migrations/\(hash)/archive-\(UUID()).tmp")
            try FileManager.default.copyItem(at: source, to: pending)
            guard try Self.checksum(of: pending) == hash, try Self.checksum(of: source) == hash else { throw LibraryError.integrityFailure }
            let file = try FileHandle(forWritingTo: pending); try file.synchronize(); try file.close()
            try FileManager.default.moveItem(at: pending, to: archive); try syncMigrationDirectory(folder)
        }
        guard try Self.checksum(of: archive) == hash else { throw LibraryError.integrityFailure }; return archive
    }
    public func prepareWizardExport(from source: URL, originalFilename: String, sessionID:UUID? = nil, cancelled: @escaping @Sendable () -> Bool = { false }) throws -> (String, WizardExportPreview) {
        try requireMigrationTestRoot()
        guard source.isFileURL, try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
              try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw LibraryError.unsafePath }
        let hash = try Self.checksum(of: source), archive = try archiveWizardSource(source, hash: hash), prefix = try migrationPrefix(hash,sessionID:sessionID)
        try FileManager.default.createDirectory(at:safeURL(prefix),withIntermediateDirectories:true)
        let inspection = try ENEXInspector.inspect(archive, cancelled: cancelled); defer { inspection.removeTemporaryResults() }
        let prepared: WizardPreparedSource
        if FileManager.default.fileExists(atPath: try safeURL("\(prefix)/checkpoint.json").path) {
            let existing = try tagDecoder().decode(MigrationCheckpoint.self, from: readLibraryData(safeURL("\(prefix)/checkpoint.json")))
            guard existing.libraryID == libraryID, existing.parsed, existing.exportSHA256 == hash else { throw LibraryError.invalidState }
            prepared = .init(libraryID: libraryID, hash: hash, originalFilename: existing.originalFilename, notes: existing.entries.map(\.note), exportAttributes: existing.exportAttributes)
        } else if FileManager.default.fileExists(atPath: try safeURL("\(prefix)/wizard-prepared.json").path) {
            prepared = try tagDecoder().decode(WizardPreparedSource.self, from: readLibraryData(safeURL("\(prefix)/wizard-prepared.json")))
            guard prepared.libraryID == libraryID, prepared.hash == hash, prepared.schemaVersion == 1 else { throw LibraryError.invalidState }
        } else {
            let work = try safeURL("\(prefix)/work")
            if FileManager.default.fileExists(atPath: work.path) { try FileManager.default.removeItem(at: work) }
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let parsed = try ENEXMigrationParser.parse(archive, into: work, cancelled: cancelled)
            prepared = .init(libraryID: libraryID, hash: hash, originalFilename: originalFilename, notes: parsed.notes, exportAttributes: parsed.exportAttributes)
            try migrationWrite(tagEncoder().encode(prepared), to: safeURL("\(prefix)/wizard-prepared.json"))
        }
        let notes = prepared.notes.map { note -> WizardNotePreview in
            let fingerprint = note.files.first(where: { $0.path == "source-note.xml" })?.sha256 ?? ""
            let duplicates = records.values.filter { (sessionID != nil || $0.migration?.exportSHA256 != hash) && $0.migration?.fingerprint == fingerprint }.map(\.id)
            return .init(ordinal: note.ordinal, fingerprint: fingerprint, attachments: note.resources.count, potentialDuplicates: duplicates,title:note.title)
        }
        var tags: [String] = [], seen: Set<Data> = []
        for tag in prepared.notes.flatMap(\.tags) where seen.insert(Data(tag.utf8)).inserted { tags.append(tag) }
        let payload = prepared.notes.flatMap(\.files).reduce(Int64(0)) { $0 + $1.bytes }
        let estimate = inspection.exportBytes + payload + Int64(try tagEncoder().encode(prepared).count * 4) + Int64(notes.count) * 65536
        return (hash, .init(notes: notes, sourceTags: tags, warnings: inspection.warningSummary, estimatedBytes: estimate))
    }
    public func executeWizardExport(hash: String, mapping: ENEXMigrationMapping, decisions: ENEXMigrationDecisions, sessionID:UUID? = nil, cancelled: @escaping @Sendable () -> Bool = { false }, progress: @escaping @Sendable (MigrationExecutionProgress) -> Void = { _ in }) throws -> ENEXMigrationReconciliation {
        try requireMigrationTestRoot(); try validateMigrationMapping(mapping)
        guard hash.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else { throw LibraryError.unsafePath }
        let prefix = try migrationPrefix(hash,sessionID:sessionID)
        guard try Self.checksum(of: safeURL("migrations/\(hash)/source.enex")) == hash else { throw LibraryError.integrityFailure }
        if !FileManager.default.fileExists(atPath: try safeURL("\(prefix)/checkpoint.json").path) {
            let source = try tagDecoder().decode(WizardPreparedSource.self, from: readLibraryData(safeURL("\(prefix)/wizard-prepared.json")))
            guard source.schemaVersion == 1, source.libraryID == libraryID, source.hash == hash else { throw LibraryError.staleRevision }
            var checkpoint = MigrationCheckpoint(libraryID: libraryID, exportSHA256: hash, originalFilename: source.originalFilename, mapping: mapping, exportAttributes: source.exportAttributes, entries: source.notes.map { MigrationEntry(note: $0) }, parsed: true)
            checkpoint.sessionID=sessionID; try writeMigrationCheckpoint(&checkpoint)
        } else {
            let checkpoint = try tagDecoder().decode(MigrationCheckpoint.self, from: readLibraryData(safeURL("\(prefix)/checkpoint.json")))
            guard checkpoint.sessionID == sessionID, checkpoint.mapping == mapping || !(decisions.deletedNotes?.isEmpty ?? true) else { throw LibraryError.staleRevision }
            if checkpoint.mapping != mapping { var updated=checkpoint; updated.mapping=mapping; try writeMigrationCheckpoint(&updated) }
        }
        return try resumeENEXMigration(exportSHA256: hash, sessionID:sessionID, decisions: decisions, cancelled: cancelled, progress: progress)
    }
    public func deletedMigrationNotes(hash:String,notes:[WizardNotePreview],includeActiveMatches:Bool = false) throws -> [MigrationDeletedNote] {
        try requireMigrationTestRoot(); try loadTrashCatalogs()
        return notes.compactMap { note in
            if !includeActiveMatches, activeMigrationRecord(export:hash,ordinal:note.id,fingerprint:note.fingerprint) != nil { return nil }
            let matches=trashEntries.values.filter { $0.state != .active && matchesMigration($0,id:nil,export:hash,ordinal:note.id,fingerprint:note.fingerprint) }.sorted {
                if includeActiveMatches, ($0.state == .trashed) != ($1.state == .trashed) { return $0.state == .trashed }
                return $0.modifiedAt > $1.modifiedAt
            }
            guard let entry=matches.first else { return nil }
            return .init(ordinal:note.id,entry:entry)
        }
    }
    public func createWizardGroup(id: UUID, name: String, parentID: UUID?) throws {
        try requireMigrationTestRoot()
        if let group = notebookCatalog.groups.first(where: { $0.id == id }) {
            guard group.name == name, group.parentGroupID == parentID else { throw LibraryError.staleRevision }; return
        }
        var catalog = notebookCatalog; try catalog.createGroup(name: name, parent: parentID, id: id)
        try publishNotebookCatalog(catalog)
    }
    public func wizardNoteResults(hash: String,sessionID:UUID? = nil) throws -> [WizardNoteReconciliation] {
        try requireMigrationTestRoot()
        guard hash.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else { return [] }
        let url = try safeURL("\(try migrationPrefix(hash,sessionID:sessionID))/checkpoint.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let checkpoint = try tagDecoder().decode(MigrationCheckpoint.self, from: readLibraryData(url))
        guard checkpoint.libraryID == libraryID, checkpoint.exportSHA256 == hash, checkpoint.sessionID == sessionID else { throw LibraryError.staleRevision }
        return checkpoint.entries.map { entry in
            var verified = 0, state = entry.state, diagnostics = entry.diagnostics
            let destination = "documents/\(entry.id.uuidString)"
            if entry.state != "skipped", trashEntry(entry.id)?.state != .trashed, trashEntry(entry.id)?.state != .purged, FileManager.default.fileExists(atPath: (try? safeURL(destination))?.path ?? "") {
                do {
                    let record = try readRecord("\(destination)/metadata.json")
                    guard record.id == entry.id, (record.migration?.exportSHA256 == hash && record.migration?.noteOrdinal == entry.note.ordinal) || record.migration?.fingerprint == entry.note.files.first(where:{ $0.path == "source-note.xml" })?.sha256 else { throw LibraryError.staleRevision }
                    try verifyMigrationFiles(record, prefix: destination); _ = try verify(record, prefix: destination)
                    state = "imported"; verified = entry.note.resources.count; diagnostics += record.reviewWarnings
                } catch { state = "failed"; diagnostics.append("Published package verification failed; preserved for repair.") }
            }
            return .init(ordinal: entry.note.ordinal, documentID: entry.id, fingerprint: entry.note.files.first(where: { $0.path == "source-note.xml" })?.sha256 ?? "", status: state, attachments: entry.note.resources.count, verifiedAttachments: verified, sha256: entry.note.resources.compactMap { $0.file?.sha256 }, md5: entry.note.resources.compactMap(\.md5), diagnostics: diagnostics)
        }
    }
    public func rebuildWizardUnpublishedNotes(hash: String, ordinals: Set<Int>, sessionID:UUID? = nil, cancelled: @escaping @Sendable () -> Bool = { false }) throws {
        try requireMigrationTestRoot()
        guard hash.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else { throw LibraryError.unsafePath }
        let prefix = try migrationPrefix(hash,sessionID:sessionID), archive = try safeURL("migrations/\(hash)/source.enex")
        guard try Self.checksum(of: archive) == hash else { throw LibraryError.integrityFailure }
        var checkpoint = try tagDecoder().decode(MigrationCheckpoint.self, from: readLibraryData(safeURL("\(prefix)/checkpoint.json")))
        guard checkpoint.libraryID == libraryID, checkpoint.exportSHA256 == hash, checkpoint.sessionID == sessionID else { throw LibraryError.staleRevision }
        let selected = checkpoint.entries.indices.filter { ordinals.contains(checkpoint.entries[$0].note.ordinal) && checkpoint.entries[$0].state != "imported" && !FileManager.default.fileExists(atPath: (try? safeURL("documents/\(checkpoint.entries[$0].id.uuidString)"))?.path ?? "") }
        guard !selected.isEmpty else { return }
        let rebuild = try safeURL("\(prefix)/rebuild-\(UUID())")
        try FileManager.default.createDirectory(at: rebuild, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: rebuild) }
        let parsed = try ENEXMigrationParser.parse(archive, into: rebuild, cancelled: cancelled)
        for index in selected {
            let entry = checkpoint.entries[index]
            guard let fresh = parsed.notes.first(where: { $0.ordinal == entry.note.ordinal }), fresh.files == entry.note.files else { throw LibraryError.integrityFailure }
            let work = try safeURL("\(prefix)/work/\(entry.note.ordinal)")
            if FileManager.default.fileExists(atPath: work.path) { try FileManager.default.moveItem(at: work, to: safeURL("\(prefix)/retained-retry-\(UUID())")) }
            try FileManager.default.moveItem(at: rebuild.appendingPathComponent(String(entry.note.ordinal)), to: work)
            checkpoint.entries[index].state = "prepared"; checkpoint.entries[index].record = nil; checkpoint.entries[index].diagnostics = []
            try writeMigrationCheckpoint(&checkpoint)
        }
    }
}

extension LocalLibraryStore {
    public func saveWizardPlan(_ plan: ENEXWizardPlan) throws {
        try requireMigrationTestRoot(); guard plan.schemaVersion == 1, plan.libraryID == libraryID, (0...4).contains(plan.step) else { throw LibraryError.invalidState }
        try FileManager.default.createDirectory(at: safeURL("wizard-plans"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try migrationWrite(tagEncoder().encode(plan), to: safeURL("wizard-plans/\(plan.id).json"))
    }
    public func readWizardPlan(id: UUID) throws -> ENEXWizardPlan {
        try requireMigrationTestRoot()
        var plan = try tagDecoder().decode(ENEXWizardPlan.self, from: readLibraryData(safeURL("wizard-plans/\(id).json")))
        guard plan.schemaVersion == 1, plan.id == id, plan.libraryID == libraryID else { throw LibraryError.staleRevision }
        if plan.status == "running" { plan.status = "interrupted"; plan.step = 3; try saveWizardPlan(plan) }
        return plan
    }
}

// MARK: - Durable monitored-folder Inbox capture
extension LocalLibraryStore {
    public func loadFolderCaptureState() throws -> FolderCaptureState {
        try checkOpen()
        let url = try localStateRoot?.appendingPathComponent("capture/state.json") ?? safeURL("capture/state.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return .init(libraryID: libraryID) }
        let state = try tagDecoder().decode(FolderCaptureState.self, from: Data(contentsOf: url))
        guard state.schemaVersion == 1, state.revision > 0, state.libraryID == libraryID,
              Set(state.folders.map(\.id)).count == state.folders.count, Set(state.history.map(\.id)).count == state.history.count,
              state.history.allSatisfy({ !$0.filename.isEmpty && !$0.filename.contains("/") && !$0.filename.contains("\\") && !$0.filename.contains("\0") && ($0.sha256 == nil || $0.sha256!.range(of: #"^[a-f0-9]{64}$"#,options:.regularExpression) != nil) }) else { throw LibraryError.invalidState }
        persistedCaptureRevision = max(persistedCaptureRevision,state.revision)
        return state
    }
    public func saveFolderCaptureState(_ state: FolderCaptureState) throws {
        try checkOpen(); guard state.schemaVersion == 1, state.libraryID == libraryID, state.revision > 0 else { throw LibraryError.staleRevision }
        guard state.revision > persistedCaptureRevision else { return }
        let directory = try localStateRoot?.appendingPathComponent("capture") ?? safeURL("capture")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try migrationWrite(tagEncoder().encode(state), to:directory.appendingPathComponent("state.json")); persistedCaptureRevision = state.revision
    }
    /// Verify/synchronize a copy before capture history can acknowledge it or move its source.
    public func verifyCapturedDocument(_ id: UUID, expectedSHA256: String) throws -> DocumentMetadata {
        let record = try document(id); guard record.sha256 == expectedSHA256 else { throw LibraryError.integrityFailure }
        let prefix = try base(record), original = try verify(record, prefix: prefix)
        for url in [original, try safeURL("\(prefix)/metadata.json")] {
            let file = try FileHandle(forWritingTo: url); try file.synchronize(); try file.close()
        }
        try syncMigrationDirectory(safeURL(prefix)); return record
    }
    public func capturePDF(from source: URL, captureID: UUID, expectedSHA256: String) throws -> DocumentMetadata {
        try requireTagReady(); try checkOpen()
        let origin = "folder-capture:\(captureID.uuidString)"
        guard try Self.checksum(of: source) == expectedSHA256 else { throw LibraryError.integrityFailure }
        if let existing = records[captureID] {
            guard existing.importSource == origin, existing.sha256 == expectedSHA256 else { throw LibraryError.staleRevision }
            if let verified = try? verifyCapturedDocument(captureID, expectedSHA256: expectedSHA256) { return verified }
            guard existing.status == .failed else { throw LibraryError.integrityFailure }
            // Retain incomplete earlier attempts; never delete source or staging evidence.
            try FileManager.default.createDirectory(at: safeURL("capture-recovery"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let old = try safeURL("staging/\(captureID.uuidString)")
            if FileManager.default.fileExists(atPath: old.path) { try FileManager.default.moveItem(at: old, to: safeURL("capture-recovery/\(captureID.uuidString)-\(UUID())")) }
            records[captureID] = nil
        }
        _ = try importPDF(from: source, importSource: origin, retainDuplicate: true, documentID: captureID, ignoreIncompleteCaptures: true)
        return try verifyCapturedDocument(captureID, expectedSHA256: expectedSHA256)
    }
}

extension LocalLibraryStore {
    public func saveProcessingDiagnostic(_ id: UUID, diagnostic: ProcessingDiagnostic, token: UUID) throws -> UUID {
        try requireTagReady(); var record = try processingRecord(id,token:token)
        record.processingDiagnostic = diagnostic; record.recordRevision(); try persistProcessingRecord(record)
        return record.revision.id
    }
}

public extension LocalLibraryStore {
    /// Always a new Inbox identity: old extraction, AI checkpoints and approved/manual fields stay with their original.
    func importPreparedPDF(_ prepared: PreparedPDF, retainDuplicate: Bool = false) throws -> DocumentMetadata {
        guard prepared.provenance.schemaVersion == 1, !prepared.provenance.pages.isEmpty,
              Set(prepared.provenance.sources.map(\.id)).count == prepared.provenance.sources.count,
              prepared.provenance.pages.allSatisfy({ page in page.page > 0 && [0,90,180,270].contains(page.rotation) && prepared.provenance.sources.contains { $0.id == page.sourceID } }) else { throw LibraryError.invalidState }
        for source in prepared.provenance.sources {
            if let originalID = source.documentID { guard records[originalID]?.sha256 == source.sha256 else { throw LibraryError.integrityFailure } }
        }
        return try importPDF(from:prepared.url,importSource:prepared.provenance.kind,retainDuplicate:retainDuplicate,documentID:UUID(),prepared:prepared)
    }
}

private struct NoteBodyFile: Codable {
    var schemaVersion = 1
    let id: UUID, parentID: UUID?
    let modifiedAt: Date
    let text: String
    var rich:RichNoteDocument?
}
public extension LocalLibraryStore {
    func noteContent(_ id:UUID) throws -> SafeNoteContent {
        let record = try document(id), prefix = try base(record)
        if record.note != nil { return .init(runs:[.init(try readNoteBody(record,prefix:prefix).text)]) }
        guard let source = record.migration?.files.first(where:{ $0.path == "content.enml" }) else { throw LibraryError.invalidState }
        let url = try safeURL("\(prefix)/content.enml")
        if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
        guard try Self.checksum(of:url) == source.sha256 else { throw LibraryError.integrityFailure }
        return SafeNoteReader.readENML(try String(contentsOf:url,encoding:.utf8))
    }
    func createNote(title:String,text:String,rich:RichNoteDocument? = nil,notebookID:UUID? = nil) throws -> DocumentMetadata {
        try checkOpen(); try requireTagReady()
        if let notebookID,!notebookCatalog.notebooks.contains(where:{ $0.id == notebookID }) { throw NotebookError.missingNotebook }
        let title = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 200, text.utf8.count <= 5_000_000 else { throw LibraryError.invalidMetadata(["Enter a title up to 200 characters and note text up to 5 MB."]) }
        if let rich { guard rich.text == text else { throw LibraryError.invalidState }; try validateRichNote(rich,record:nil) }
        let data = Data(text.utf8), id = UUID(), prefix = "staging/\(id.uuidString)"
        try FileManager.default.createDirectory(at:safeURL(prefix),withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let original = try safeURL("\(prefix)/original.txt")
        try data.write(to:original,options:.withoutOverwriting)
        let hash = try Self.checksum(of:original)
        var record = DocumentMetadata(id:id,originalFilename:FilenamePolicy.sanitize(title,fileExtension:"txt"),sourceFormat:"txt",fileSize:Int64(data.count),sha256:hash,importSource:"native-note")
        record.storedFilePath = "original.txt"; record.reviewDraft = .init(filename:record.originalFilename,title:title)
        record.reviewDraft?.notebookID=notebookID
        record.note = try writeNoteBody(text,parent:nil,prefix:prefix,rich:rich)
        if rich != nil { record.schemaVersion=3 }
        record.status = .awaitingReview; record.recordRevision(); try persistStaged(record); return record
    }
    func saveNote(_ id:UUID,text:String,expectedRevision:UUID,rich:RichNoteDocument? = nil,title:String? = nil) throws -> DocumentMetadata {
        try requireIndexedWrites()
        try checkOpen(); var record = try document(id)
        guard record.revision.id == expectedRevision else { throw LibraryError.staleRevision }
        guard record.note != nil || record.migration != nil || record.sourceFormat == "pdf", record.status != .processing, record.status != .cancelled, record.status != .trashed, text.utf8.count <= 5_000_000 else { throw LibraryError.invalidState }
        _ = try documentURL(id)
        if let rich { guard rich.text == text else { throw LibraryError.invalidState }; try validateRichNote(rich,record:record) }
        if let title {
            let value=title.trimmingCharacters(in:.whitespacesAndNewlines)
            guard record.importSource == "native-note",record.status == .awaitingReview,!value.isEmpty,value.count <= 200 else { throw LibraryError.invalidMetadata(["Enter a note title up to 200 characters."]) }
            let placeholder=FilenamePolicy.sanitize("Untitled note",fileExtension:"txt")
            if record.originalFilename == placeholder,record.reviewDraft?.filename == placeholder {
                record.reviewDraft?.filename=FilenamePolicy.sanitize(value,fileExtension:"txt")
            }
            record.reviewDraft?.title=value
        }
        record.note = try writeNoteBody(text,parent:record.note?.id,prefix:base(record),rich:rich)
        if rich != nil { record.schemaVersion=3 }
        if record.sourceFormat != "pdf" || record.migration != nil {
            record.analysisPath = nil; record.analysisSHA256 = nil; record.analysisCoverage = nil; record.aiExtractionSHA256 = nil
        }
        record.recordRevision(); try persistProcessingRecord(record); return record
    }
    func attachmentURL(_ id:UUID,index:Int) throws -> URL {
        let record = try document(id)
        guard let resources = record.migration?.resources, resources.indices.contains(index), let file = resources[index].file else { throw LibraryError.missingDocument }
        let url = try safeURL("\(base(record))/\(file.path)")
        if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
        guard try Self.checksum(of:url) == file.sha256, Int64(try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1) == file.bytes else { throw LibraryError.integrityFailure }
        return url
    }
    func exportAttachment(_ id:UUID,index:Int) throws -> URL {
        let record = try document(id), source = try attachmentURL(id,index:index), resource = record.migration!.resources[index]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-Attachment-\(UUID())")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let ext = UTType(mimeType:resource.mime)?.preferredFilenameExtension ?? URL(fileURLWithPath:resource.originalFilename).pathExtension
        let name = FilenamePolicy.sanitize(resource.originalFilename.isEmpty ? "Attachment" : resource.originalFilename,fileExtension:ext.isEmpty ? "bin" : ext)
        let target = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at:source,to:target)
        guard try Self.checksum(of:target) == resource.file!.sha256 else { throw LibraryError.integrityFailure }
        return target
    }
    func searchIndexContainsCurrentRevisions(_ ids:[UUID]) throws -> Bool {
        try checkOpen();try openLocalIndex();try refreshBackgroundCatalog()
        return ids.allSatisfy { id in
            guard let record=records[id],record.status != .trashed else { return false }
            return searchIndex?.revisions[id.uuidString] == backgroundSearchRevision(record)
        }
    }
    func synchronizeSearchIndex(rebuild:Bool = false,limit:Int = .max,cancelled:@Sendable ()->Bool = { false }) throws {
        try checkOpen()
        try openLocalIndex(rebuild:rebuild)
        guard let index = searchIndex else { throw LibraryError.invalidState }
        try refreshBackgroundCatalog()
        let current = Set(records.values.filter { $0.status != .trashed }.map { $0.id.uuidString })
        for id in Set(index.revisions.keys).subtracting(current) { try index.remove(id) }
        searchRetryAfter=searchRetryAfter.filter { current.contains($0.key.uuidString) }
        var updated=0
        let notebookNames=Dictionary(uniqueKeysWithValues:notebookCatalog.choices.map { ($0.id,$0.classificationName) })
        for record in records.values where record.status != .trashed {
            if cancelled() { break }
            let key=backgroundSearchRevision(record)
            guard index.revisions[record.id.uuidString] != key else { continue }
            if indexedMode, let retry=searchRetryAfter[record.id], retry > Date() { continue }
            guard updated < limit else { break }; updated += 1
            do {
            var parts = [record.originalFilename,record.displayTitle,record.importSource]
            for fields in [record.approved,record.reviewDraft,record.suggested].compactMap({ $0 }) {
                parts += [fields.filename,fields.title ?? "",fields.tags.joined(separator:" "),fields.summary ?? "",fields.documentType ?? "",fields.documentDate?.value ?? "",fields.billingPeriod ?? "",fields.merchant ?? "",fields.amount?.value ?? "",fields.amount?.currency ?? ""]
                if let id = fields.notebookID { parts.append(notebookNames[id] ?? "") }
            }
            if record.note != nil || record.migration != nil { parts.append(try noteContent(record.id).text) }
            if let migration = record.migration {
                parts += migration.sourceTags; parts += migration.sourceAttributes.values; parts += [migration.sourceCreated,migration.sourceUpdated]
                for resource in migration.resources {
                    parts += [resource.originalFilename,resource.mime]
                    if let recognition=resource.attributes["recognition"],let text=EvernoteRecognitionText.read(recognition,resourceMD5:resource.md5) { parts.append(text) }
                }
            }
            if let extraction = try extractedText(record.id) { parts.append(extraction.text) }
            for sourceKey in backgroundDocumentSources[record.id] ?? [] {
                if let source=backgroundSources[sourceKey]?.first { parts += [source.name,try indexedBackgroundText(source)] }
            }
            try index.upsert(id:record.id.uuidString,revision:backgroundSearchRevision(record),body:parts.joined(separator:"\n"))
            searchRetryAfter[record.id]=nil
            } catch {
                if !indexedMode { throw error }
                searchRetryAfter[record.id]=Date().addingTimeInterval(15)
            }
        }
    }
    func search(_ query:String) throws -> Set<UUID> {
        if indexedMode { try openLocalIndex() } else { try synchronizeSearchIndex() }; return try searchIndex!.search(query).intersection(Set(records.values.filter { $0.status != .trashed }.map(\.id)))
    }
}
private extension LocalLibraryStore {
    /// Existing PDF text layers only: never invokes Vision/OCR, AI or document mutation.
    func nativeSearchText(_ url:URL) throws -> String {
        guard let pdf = PDFDocument(url:url), !pdf.isLocked else { return "" }
        var parts:[String] = []
        for index in 0..<pdf.pageCount { autoreleasepool { if let text = pdf.page(at:index)?.string { parts.append(text) } } }
        return parts.joined(separator:"\n")
    }
    func readNoteBody(_ record:DocumentMetadata,prefix:String) throws -> NoteBodyFile {
        guard let reference = record.note, [1,2].contains(reference.schemaVersion), reference.path == "notes/\(reference.id.uuidString).json" else { throw LibraryError.invalidState }
        let url = try safeURL("\(prefix)/\(reference.path)")
        if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
        guard try Self.checksum(of:url) == reference.sha256 else { throw LibraryError.integrityFailure }
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 100_000_000 else { throw LibraryError.integrityFailure }
        let body = try tagDecoder().decode(NoteBodyFile.self,from:Data(contentsOf:url))
        guard body.schemaVersion == reference.schemaVersion, body.id == reference.id, body.parentID == reference.parentID else { throw LibraryError.integrityFailure }
        if body.schemaVersion == 1,body.rich != nil { throw LibraryError.integrityFailure }
        if body.schemaVersion == 2 { guard let rich=body.rich,rich.text == body.text,record.schemaVersion == 3 else { throw LibraryError.integrityFailure }; try validateRichNote(rich,record:record) }
        return body
    }
    func writeNoteBody(_ text:String,parent:UUID?,prefix:String,rich:RichNoteDocument? = nil) throws -> NoteContentReference {
        try FileManager.default.createDirectory(at:safeURL("\(prefix)/notes"),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let id = UUID(), path = "notes/\(id.uuidString).json", url = try safeURL("\(prefix)/\(path)")
        let body=NoteBodyFile(schemaVersion:rich == nil ? 1 : 2,id:id,parentID:parent,modifiedAt:Date(),text:text,rich:rich)
        let data = try tagEncoder().encode(body)
        try data.write(to:url,options:.withoutOverwriting)
        let handle = try FileHandle(forWritingTo:url); try handle.synchronize(); try handle.close()
        try syncMigrationDirectory(safeURL("\(prefix)/notes"))
        var reference=NoteContentReference(id:id,parentID:parent,path:path,sha256:try Self.checksum(of:url)); reference.schemaVersion=body.schemaVersion; return reference
    }
}

public extension LocalLibraryStore {
    static func openProduction(at root:URL,localState:URL? = nil) async throws -> LocalLibraryStore {
        guard try LibraryStorageService.descriptor(at:root).kind?.isProduction == true else { throw LibraryStorageError.invalid("Choose a production DocVault library. Test and demonstration libraries remain separate.") }
        return try await open(at:root,fault:nil,localState:localState)
    }
    /// Read-only rescan: never marks another Mac’s active jobs failed or resolves a synchronized conflict.
    func reloadSynchronizedChanges(adoptForWriting:Bool = false) throws -> Bool {
        guard let productionFiles else { return false }
        try checkOpen()
        try productionFiles.checkConflicts()
        try loadTrashCatalogs()
        for (id,record) in pendingProcessingFailures {
            try persistProcessingRecord(record)
            pendingProcessingFailures[id] = nil
            if let localStateRoot { try? FileManager.default.removeItem(at:localStateRoot.appendingPathComponent("processing-recovery/\(id).json")) }
        }
        let fingerprint = try productionFiles.fingerprint()
        guard fingerprint != syncFingerprint || adoptForWriting || trashCatalogChanged || !incompletePublishedRecords.isEmpty else { return false }
        if !adoptForWriting, !trashCatalogChanged, incompletePublishedRecords.isEmpty, try !productionFiles.hasExternalMetadataChanges() {
            // Local checkpoints and upload-status changes are not remote metadata edits.
            // Verify originals without replacing live processing state or drafts.
            for record in records.values { _ = try verify(record,prefix:base(record),includingCompanions:false) }
            syncFingerprint = fingerprint; return false
        }
        if adoptForWriting { try productionFiles.seed() }; verifiedMigrationArchives = []
        try loadProductionRecords(); try loadNotebookCatalog(); try loadTagCatalog()
        syncFingerprint = try productionFiles.fingerprint(); return true
    }
    func backup(to destination:URL,progress:@Sendable(String)->Void = { _ in }) throws -> URL {
        try requireIndexedWrites()
        try checkOpen()
        guard !trashEntries.values.contains(where:{ $0.state == .purged && purgeNeedsRetry($0) }), !records.values.contains(where:{ $0.status == .processing || $0.status == .pendingImport }), !tagRecoveryRequired else { throw LibraryStorageError.pending("Finish active processing or recover interrupted operations before backup.") }
        try productionFiles?.checkConflicts()
        for record in records.values { _ = try documentURL(record.id) }
        if let localWorkRoot { return try backupWithLocalWork(localWorkRoot,to:destination,progress:progress) }
        return try LibraryBackupService.create(source:root,destination:destination,progress:progress)
    }
    func copyTestLibrary(toNewProduction target:URL,kind:LibraryStorageKind) throws -> URL {
        guard storageKind == .test else { throw LibraryStorageError.invalid("Only an explicitly selected test library can be transferred by this action.") }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-Transfer-\(UUID())")
        try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:temporary) }
        let snapshot = try backup(to:temporary)
        return try LibraryBackupService.restore(snapshot,toNewLibrary:target,kind:kind,newIdentity:true)
    }
    func localDeviceStateURL() -> URL? { localStateRoot }
}
private extension LocalLibraryStore {
    func readLibraryData(_ url:URL) throws -> Data { if let productionFiles, !isLocalWork(url) { return try productionFiles.read(url) }; return try Data(contentsOf:url) }
    func writeLibraryData(_ data:Data,to url:URL,logical:String? = nil) throws {
        try requireIndexedWrites()
        if let productionFiles, !isLocalWork(url) { try productionFiles.write(data,to:url,logicalPath:logical) } else {
            try data.write(to:url,options:.atomic)
            try synchronizeLocalArtifact(url)
        }
    }
    func loadForOpen() throws {
        try loadTrashCatalogs()
        if let productionFiles {
            try productionFiles.seed()
            let recovery = try recoverProductionPublications()
            try loadProductionRecords(recoverOwnedJobs:true); try loadNotebookCatalog(); try loadTagCatalog(); warnings += recovery; try reportLegacyPending()
            syncFingerprint = try productionFiles.fingerprint()
            do { try productionFiles.checkConflicts() } catch { warnings.append(error.localizedDescription) }
        } else { try recover(); try loadNotebookCatalog(); try loadTagCatalog(); applyTrashStates() }
    }
    func loadProductionRecords(recoverOwnedJobs:Bool = false) throws {
        var loaded = records, notices:[String] = []
        for directory in ["documents","staging"] {
            for name in try entries(directory) {
                guard let id = UUID(uuidString:name) else { notices.append("Unknown library directory retained."); continue }
                if trashEntry(id)?.state == .purged { loaded[id] = nil; continue }
                let prefix = "\(directory)/\(name)"
                if directory == "staging", loaded[id]?.status == .approved { continue }
                do {
                    var record = try readRecord("\(prefix)/metadata.json")
                    guard record.id == id else { throw LibraryError.integrityFailure }
                    if directory == "documents" { try verifyPublishedPackage(record,prefix:prefix) }
                    _ = try verify(record,prefix:prefix,includingCompanions:false)
                    if recoverOwnedJobs, directory == "staging", trashEntry(id)?.state != .trashed,
                       record.status == .processing || record.extractionSummary?.status == .processing {
                        var recovered = record
                        if recovered.status == .processing { recovered.status = .readyForAnalysis }
                        recovered.extractionSummary = recovered.extractionSummary?.replacingStatus(.partial)
                        recovered.processingDeviceID = nil; recovered.reviewWarnings.append("Interrupted processing on this Mac was retained. Reanalyze explicitly; no automatic model request was repeated.")
                        recovered.recordRevision()
                        do { try writeRecord(recovered,at:"\(prefix)/metadata.json"); record = recovered } catch { notices.append(error.localizedDescription) }
                    }
                    loaded[id] = record
                    if directory == "documents" { incompletePublishedRecords.remove(id) }
                } catch { if directory == "documents" { incompletePublishedRecords.insert(id) }; notices.append("\(id.uuidString.prefix(8)): waiting for coherent downloaded files or integrity/conflict review. Last verified state, if available, is retained. \(error.localizedDescription)") }
            }
        }
        for name in try entries("transactions") {
            do {
                if let r=try? readRecord("transactions/\(name)/metadata.json"), trashEntry(r.id)?.state == .purged { continue }
                guard try completedLocalPublication("transactions/\(name)") else {
                    notices.append("Unfinished local save transaction retained: \(name). Reopen to retry publication; original and draft copies are preserved."); continue
                }
            } catch { notices.append("Retained local save transaction completion could not be verified: \(name). Back up before recovery. \(error.localizedDescription)") }
        }
        records = loaded; warnings = notices; applyTrashStates()
    }
}

private extension LocalLibraryStore {
    /// A fully verified publication already carries explicit approval. Completing that identical
    /// transaction is idempotent; stale or incomplete approvals remain untouched for recovery.
    func recoverProductionPublications() throws -> [String] {
        var notices:[String] = []
        for name in try entries("transactions") {
            guard UUID(uuidString:name) != nil else { continue }
            if let r=try? readRecord("transactions/\(name)/metadata.json"), let entry=trashEntry(r.id), entry.state != .active { continue }
            if FileManager.default.fileExists(atPath:try safeURL("transactions/\(name)/publication-complete.json").path) {
                // A completion marker is evidence only after payload/identity verification.
                do { guard try completedLocalPublication("transactions/\(name)") else { throw LibraryError.integrityFailure } }
                catch { notices.append("Retained completed transaction requires integrity review: \(name). \(error.localizedDescription)") }
                continue
            }
            do {
                let prefix = "transactions/\(name)", record = try readRecord("transactions/\(name)/metadata.json")
                _ = try publishApprovedTransaction(prefix,record:record)
            } catch { notices.append("Approved local transaction retained for retry: \(name). \(error.localizedDescription)") }
        }
        return notices
    }
}

extension LocalLibraryStore {
    func failNextProductionPublicationForTesting() { productionFiles?.failNextPublication = true }
}

extension LocalLibraryStore {
    public func reviewMetadataConflict(_ id:UUID) throws -> MetadataConflictRecoveryPlan {
        try checkOpen(); guard let productionFiles else { throw LibraryError.invalidState }
        return try productionFiles.reviewMetadataConflict(id)
    }
    public func resolveMetadataAncestors(_ plan:MetadataConflictRecoveryPlan) throws {
        try checkOpen(); guard let productionFiles else { throw LibraryError.invalidState }
        try productionFiles.resolveMetadataAncestors(plan)
        // Only recover this device's interrupted processing, after its conflict is resolved.
        _ = try reloadSynchronizedChanges(adoptForWriting:true)
        try loadProductionRecords(recoverOwnedJobs:true)
    }
}

// Production processing uses the same staging paths/implementation as the local library;
// only path resolution differs. Synchronized authority contains approved packages/catalogs.
private extension LocalLibraryStore {
    func synchronizeLocalArtifact(_ url:URL) throws {
        guard isLocalWork(url) else { return }
        let handle = try FileHandle(forWritingTo:url); try handle.synchronize(); try handle.close()
        try syncMigrationDirectory(url.deletingLastPathComponent())
    }
    func isLocalWork(_ url:URL) -> Bool {
        guard let localWorkRoot else { return false }
        return ProductionLibraryFiles.canonicalPath(url).hasPrefix(ProductionLibraryFiles.canonicalPath(localWorkRoot)+"/")
    }
    func verifyPublishedPackage(_ record:DocumentMetadata,prefix:String) throws {
        guard record.status == .approved else { throw LibraryError.invalidState }
        try DocumentPublication.verify(record,folder:safeURL(prefix),libraryID:libraryID)
        if record.migration != nil { try verifyMigrationFiles(record,prefix:prefix) }
    }
    func resumeApprovedPublication(_ id:UUID,expectedRevision:UUID,fields:FilingMetadata) throws -> DocumentMetadata? {
        try requireIndexedWrites()
        for name in try entries("transactions") where UUID(uuidString:name) != nil {
            let prefix = "transactions/\(name)"
            guard let pending = try? readRecord("\(prefix)/metadata.json"), pending.id == id else { continue }
            guard pending.revision.parentID == expectedRevision else { throw LibraryError.staleRevision }
            // A previously approved transaction must finish before approving different edits.
            var requested = fields; requested.filename = FilenamePolicy.sanitize(fields.filename,fileExtension:pending.sourceFormat)
            let mapped = try bindTagFields(requested,create:false)
            guard pending.approved == mapped else { throw LibraryStorageError.pending("A prior approved publication is retained. Retry its original approval or reopen to resume it before changing filing fields.") }
            return try publishApprovedTransaction(prefix,record:pending)
        }
        return nil
    }
    func publishApprovedTransaction(_ prefix:String,record input:DocumentMetadata) throws -> DocumentMetadata {
        guard let productionFiles else { throw LibraryError.invalidState }
        var record = input
        guard trashEntry(record.id)?.state != .trashed, trashEntry(record.id)?.state != .purged else { throw LibraryError.invalidState }
        guard record.status == .approved, let approved = record.approved,
              record.storedFilePath == approved.filename, approved.filename == FilenamePolicy.sanitize(approved.filename,fileExtension:record.sourceFormat) else { throw LibraryError.invalidState }
        let staged = try readRecord("staging/\(record.id)/metadata.json")
        guard staged.sha256 == record.sha256, staged.revision.id == record.revision.parentID else {
            // An already verified identical package can be acknowledged without rewriting it.
            let saved = try readRecord("documents/\(record.id)/metadata.json")
            guard saved.revision.id == record.revision.id, saved.sha256 == record.sha256 else { throw LibraryError.staleRevision }
            try verifyPublishedPackage(saved,prefix:"documents/\(record.id)"); records[record.id] = saved; return saved
        }
        let transaction = try safeURL(prefix)
        _ = try verify(record,prefix:prefix)
        if record.publication == nil {
            // Final record omits device-only drafts/progress; those remain in retained local staging.
            record.schemaVersion = max(2,record.schemaVersion); record.reviewDraft = nil; record.processingDiagnostic = nil; record.processingDeviceID = nil
            let approval = transaction.appendingPathComponent("approval.json")
            let approvalBytes = try MetadataCodec.encode(record)
            if FileManager.default.fileExists(atPath:approval.path) {
                guard try Data(contentsOf:approval) == approvalBytes else { throw LibraryError.integrityFailure }
            } else { try approvalBytes.write(to:approval,options:.withoutOverwriting) }
            let manifestURL = transaction.appendingPathComponent("publication.json")
            let manifest:DocumentPublicationManifest, bytes:Data
            if FileManager.default.fileExists(atPath:manifestURL.path) {
                bytes = try Data(contentsOf:manifestURL); manifest = try JSONDecoder().decode(DocumentPublicationManifest.self,from:bytes)
                guard manifest.files == (try DocumentPublication.inventory(transaction)), manifest.documentID == record.id, manifest.libraryID == libraryID else { throw LibraryError.integrityFailure }
            } else {
                manifest = .init(id:UUID(),libraryID:libraryID,documentID:record.id,files:try DocumentPublication.inventory(transaction))
                bytes = try JSONEncoder().encode(manifest); try bytes.write(to:manifestURL,options:.withoutOverwriting)
            }
            record.publication = .init(id:manifest.id,sha256:ProductionLibraryFiles.hash(bytes))
            try writeRecord(record,at:"\(prefix)/metadata.json")
        }
        try DocumentPublication.verify(record,folder:transaction,libraryID:libraryID)
        // Retain schema-4 libraries on read. Explicit approval upgrades their writer gate;
        // schema-2 document metadata also makes older binaries refuse partial new records.
        let descriptor = try LibraryStorageService.descriptor(at:root)
        if descriptor.schemaVersion < 5 {
            try writeLibraryData(JSONEncoder().encode(LibraryDescriptor(schemaVersion:5,id:libraryID,notebooks:descriptor.notebooks,kind:storageKind)),to:root.appendingPathComponent("library.json"))
        }
        try productionFiles.checkConflicts()
        try fault?(.beforePublication)
        let destination = try directory(record.id,saved:true)
        try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if FileManager.default.fileExists(atPath:destination.appendingPathComponent("metadata.json").path) {
            let existing = try readRecord("documents/\(record.id)/metadata.json")
            guard existing.sha256 == record.sha256, existing.publication == record.publication else { throw LibraryError.destinationExists }
            if existing.revision.id != record.revision.id {
                try verifyPublishedPackage(existing,prefix:"documents/\(record.id)")
                records[record.id] = existing
                try MetadataCodec.encode(existing).write(to:transaction.appendingPathComponent("publication-complete.json"),options:.atomic)
                return existing // a later approved edit is never replaced by this transaction
            }
        }
        let files = try LibraryBackupService.files(in:transaction,requireCurrent:true).filter { $0.lastPathComponent != "publication-complete.json" }
        var copied = 0
        for source in files where source.lastPathComponent != "metadata.json" || source.deletingLastPathComponent() != transaction {
            let relative = try ProductionLibraryFiles.relativePath(source,under:transaction)
            let target = try ProductionLibraryFiles.safe(relative,under:destination)
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            var coordination:NSError?, failure:Error?
            NSFileCoordinator().coordinate(writingItemAt:target,options:[],error:&coordination) { coordinated in
                do {
                    if FileManager.default.fileExists(atPath:coordinated.path) {
                        try ProductionLibraryFiles.available(coordinated,current:true)
                        guard try Self.checksum(of:coordinated) == Self.checksum(of:source) else { throw LibraryError.destinationExists }
                    } else {
                        let transfers = root.appendingPathComponent("publication-transfers/\(record.publication!.id)")
                        try FileManager.default.createDirectory(at:transfers,withIntermediateDirectories:true)
                        let partial = transfers.appendingPathComponent("\(UUID()).partial")
                        try FileManager.default.copyItem(at:source,to:partial)
                        let handle = try FileHandle(forWritingTo:partial); try handle.synchronize(); try handle.close()
                        guard try Self.checksum(of:partial) == Self.checksum(of:source) else { throw LibraryError.integrityFailure }
                        try FileManager.default.moveItem(at:partial,to:coordinated)
                    }
                    let handle = try FileHandle(forWritingTo:coordinated); try handle.synchronize(); try handle.close()
                    guard try Self.checksum(of:coordinated) == Self.checksum(of:source) else { throw LibraryError.integrityFailure }
                } catch { failure = error }
            }
            if let coordination { throw coordination }; if let failure { throw failure }
            copied += 1; try fault?(.publicationFile(copied))
        }
        try DocumentPublication.verify(record,folder:destination,libraryID:libraryID)
        let metadata = destination.appendingPathComponent("metadata.json"), data = try MetadataCodec.encode(record)
        if FileManager.default.fileExists(atPath:metadata.path) {
            guard try productionFiles.read(metadata) == data else { throw LibraryError.destinationExists }
        } else { try productionFiles.write(data,to:metadata) } // one final metadata + receipt
        try fault?(.afterPublication)
        let saved = try readRecord("documents/\(record.id)/metadata.json")
        guard saved.revision.id == record.revision.id, saved.publication == record.publication else { throw LibraryError.integrityFailure }
        try verifyPublishedPackage(saved,prefix:"documents/\(record.id)"); _ = try verify(saved,prefix:"documents/\(record.id)")
        records[record.id] = saved
        try MetadataCodec.encode(saved).write(to:transaction.appendingPathComponent("publication-complete.json"),options:.atomic)
        // Retain transaction, original, drafts and checkpoints. No repeated synchronized writes.
        return saved
    }
    func reportLegacyPending() throws {
        let legacy = root.appendingPathComponent("staging")
        if (try? FileManager.default.contentsOfDirectory(atPath:legacy.path).contains(where:{ UUID(uuidString:$0) != nil })) == true {
            warnings.append("Legacy synchronized Inbox packages are retained unchanged. New captures process locally. Use explicit legacy Inbox recovery before reanalyzing old pending documents; unresolved competing versions require review.")
        }
    }
}

private extension LocalLibraryStore {
    func backupWithLocalWork(_ work:URL,to destination:URL,progress:@Sendable(String)->Void) throws -> URL {
        let fm = FileManager.default, temporary = fm.temporaryDirectory.appendingPathComponent("DocVault-BackupSnapshot-\(UUID())")
        defer { try? fm.removeItem(at:temporary) }
        try fm.createDirectory(at:temporary,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let before = try LibraryBackupService.inventory(root)
        for file in before {
            let from = try ProductionLibraryFiles.safe(file.path,under:root), to = try ProductionLibraryFiles.safe(file.path,under:temporary)
            try fm.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:from,to:to)
            guard try Self.checksum(of:to) == file.sha256 else { throw LibraryError.integrityFailure }
        }
        guard try before == LibraryBackupService.inventory(root) else { throw LibraryError.staleRevision }
        // Keep any legacy cloud staging separately; never replace it with this device's work.
        for area in ["staging","transactions"] {
            let old = temporary.appendingPathComponent(area)
            if fm.fileExists(atPath:old.path) { try fm.moveItem(at:old,to:temporary.appendingPathComponent("legacy-\(area)")) }
            let local = work.appendingPathComponent(area)
            if fm.fileExists(atPath:local.path) { try fm.copyItem(at:local,to:old) }
        }
        let history=work.appendingPathComponent("trash-history")
        if FileManager.default.fileExists(atPath:history.path) {
            let target=temporary.appendingPathComponent("private-trash-history")
            try fm.createDirectory(at:target,withIntermediateDirectories:true)
            for file in try fm.contentsOfDirectory(at:history,includingPropertiesForKeys:nil) {
                let to=target.appendingPathComponent(file.lastPathComponent)
                if fm.fileExists(atPath:to.path) { guard try Self.checksum(of:file) == Self.checksum(of:to) else { throw LibraryError.integrityFailure } }
                else { try fm.copyItem(at:file,to:to) }
            }
        }
        if FileManager.default.fileExists(atPath:privateTrashURL.path) {
            let destination=temporary.appendingPathComponent("local-trash-state.json")
            if FileManager.default.fileExists(atPath:destination.path) { try FileManager.default.moveItem(at:destination,to:temporary.appendingPathComponent("legacy-local-trash-state.json")) }
            try FileManager.default.copyItem(at:privateTrashURL,to:destination)
        }
        return try LibraryBackupService.create(source:temporary,destination:destination,progress:progress)
    }
}
public extension LocalLibraryStore {
    /// Explicit read/copy only. The cloud source, versions, receipts and originals remain unchanged.
    func copyLegacyInboxToLocal(_ id:UUID) throws {
        try requireIndexedWrites()
        try checkOpen(); guard trashEntry(id)?.state != .purged, let localWorkRoot, let productionFiles, records[id] == nil else { throw LibraryError.invalidState }
        let source = try ProductionLibraryFiles.safe("staging/\(id)",under:root), metadata = source.appendingPathComponent("metadata.json")
        let bytes:Data
        do { bytes = try ProductionLibraryFiles.coordinatedRead(metadata) }
        catch {
            // A stale ancestor can be copied safely without resolving its cloud conflict flag.
            let proof = try productionFiles.reviewMetadataConflict(id)
            bytes = try Data(contentsOf:metadata)
            guard ProductionLibraryFiles.hash(bytes) == proof.currentSHA256 else { throw LibraryError.staleRevision }
        }
        var record = try MetadataCodec.decode(bytes)
        guard record.id == id, record.status != .approved else { throw LibraryError.invalidState }
        let temporary = localWorkRoot.appendingPathComponent("legacy-recovery/\(UUID())")
        try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        for file in try LibraryBackupService.files(in:source,requireCurrent:false) {
            let path = try ProductionLibraryFiles.relativePath(file,under:source), target = try ProductionLibraryFiles.safe(path,under:temporary)
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            if path == "metadata.json" { try bytes.write(to:target,options:.withoutOverwriting) }
            else {
                try ProductionLibraryFiles.available(file,current:false)
                try FileManager.default.copyItem(at:file,to:target)
                guard try Self.checksum(of:target) == Self.checksum(of:file) else { throw LibraryError.integrityFailure }
            }
        }
        guard try Data(contentsOf:metadata) == bytes else { throw LibraryError.staleRevision }
        let original = try ProductionLibraryFiles.safe(record.storedFilePath,under:temporary)
        guard try Self.checksum(of:original) == record.sha256, Int64(try original.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1) == record.fileSize else { throw LibraryError.integrityFailure }
        if let path = record.extractedTextPath { guard try Self.checksum(of:ProductionLibraryFiles.safe(path,under:temporary)) == record.extractedTextSHA256 else { throw LibraryError.integrityFailure } }
        if let path = record.analysisPath { guard try Self.checksum(of:ProductionLibraryFiles.safe(path,under:temporary)) == record.analysisSHA256 else { throw LibraryError.integrityFailure } }
        try bytes.write(to:temporary.appendingPathComponent("legacy-metadata.json"),options:.withoutOverwriting)
        if let lifecycle=trashEntry(id), lifecycle.state == .trashed {
            guard record.revision.id == lifecycle.metadataRevision, record.sha256 == lifecycle.sourceSHA256 else { throw LibraryError.staleRevision }
            // A restored Trash snapshot must keep the revision its lifecycle protects.
        } else {
            if record.status == .processing || record.status == .pendingImport {
                record.status = .readyForAnalysis; record.extractionSummary = record.extractionSummary?.replacingStatus(.partial)
            }
            record.processingDeviceID = nil; record.recordRevision()
        }
        try MetadataCodec.encode(record).write(to:temporary.appendingPathComponent("metadata.json"),options:.atomic)
        for file in try LibraryBackupService.files(in:temporary,requireCurrent:true) { let handle = try FileHandle(forWritingTo:file); try handle.synchronize(); try handle.close() }
        let target = try safeURL("staging/\(id)")
        guard !FileManager.default.fileExists(atPath:target.path) else { throw LibraryError.destinationExists }
        try FileManager.default.moveItem(at:temporary,to:target)
        records[id] = record; applyTrashStates()
    }
    func createLocalExtractionCopy(_ id:UUID) throws -> DocumentMetadata {
        let saved = try document(id)
        guard storageKind.isProduction, saved.status == .approved, saved.sourceFormat == "pdf" else { throw LibraryError.invalidState }
        let copy = try importPDF(from:documentURL(id),importSource:"saved-document-working-copy:\(id)",retainDuplicate:true)
        if let fields = saved.approved { try saveDraft(copy.id,draft:fields) }
        return try document(copy.id)
    }
}

private extension LocalLibraryStore {
    func completedLocalPublication(_ prefix:String) throws -> Bool {
        let marker = try safeURL("\(prefix)/publication-complete.json")
        guard FileManager.default.fileExists(atPath:marker.path) else { return false }
        let transaction = try readRecord("\(prefix)/metadata.json")
        let completed = try MetadataCodec.decode(Data(contentsOf:marker))
        let saved = try readRecord("documents/\(transaction.id)/metadata.json")
        guard transaction.status == .approved, completed.status == .approved, saved.status == .approved,
              transaction.publication != nil, transaction.id == completed.id, transaction.id == saved.id,
              transaction.sha256 == completed.sha256, transaction.sha256 == saved.sha256,
              transaction.publication == completed.publication, transaction.publication == saved.publication else { throw LibraryError.integrityFailure }
        try verifyPublishedPackage(saved,prefix:"documents/\(saved.id)")
        _ = try verify(saved,prefix:"documents/\(saved.id)")
        return true
    }
}

public extension LocalLibraryStore {
    /// Always the immutable migrated ENML; edited note revisions remain independently selected.
    func richNotePreview(_ id:UUID,original:Bool=false,inlinePDFs:Bool=false,draftENML:String?=nil,editingSupport:Bool=false) throws -> RichNotePreview {
        let record=try document(id),prefix=try base(record)
        var resources=record.migration?.resources ?? [],added:[RichNoteAsset]=[]
        let enml:String
        if !original,record.note != nil {
            let body=try readNoteBody(record,prefix:prefix)
            enml=body.rich?.enml ?? "<en-note><pre>"+SafeENMLRenderer.escaped(body.text)+"</pre></en-note>"
            added=body.rich?.assets.filter { $0.data != nil } ?? []
            resources += added.map { asset in MigratedResource(file:.init(path:"rich-assets/"+asset.id.uuidString,sha256:asset.sha256,bytes:Int64(asset.data!.count)),mime:asset.mime,originalFilename:asset.name,md5:asset.md5,attributes:[:]) }
        } else if !original,record.sourceFormat == "pdf",record.migration == nil,let draftENML {
            // A native PDF has no ENML authority until its first commentary save.
            // Only an explicit draft preview may use this path; original/migrated guards remain.
            _ = try documentURL(id)
            enml=draftENML
        } else {
            guard let file=record.migration?.files.first(where:{ $0.path == "content.enml" }),file.bytes <= 10_000_000 else { throw LibraryError.invalidState }
            let url=try safeURL("\(prefix)/content.enml")
            if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
            guard try Self.checksum(of:url) == file.sha256 else { throw LibraryError.integrityFailure }
            enml=try String(contentsOf:url,encoding:.utf8)
        }
        var images:[String:Data]=[:],pdfs:[String:InlinePDFSource]=[:],ambiguous:Set<String>=[]
        var total=0
        let originalCount=record.migration?.resources.count ?? 0
        for (index,resource) in resources.enumerated() {
            guard let hash=resource.md5?.lowercased(),let file=resource.file,file.bytes <= 50_000_000 else { continue }
            if resources.filter({ $0.md5?.lowercased() == hash }).count != 1 { ambiguous.insert(hash); continue }
            if inlinePDFs,resource.mime.lowercased() == "application/pdf" {
                if index >= originalCount,let data=added[index-originalCount].data { pdfs[hash]=InlinePDFSource(data:data,sha256:file.sha256) }
                else if let url=try? attachmentURL(id,index:index) { pdfs[hash]=InlinePDFSource(url:url,sha256:file.sha256) }
            } else if resource.mime.lowercased().hasPrefix("image/"),file.bytes <= 25_000_000,total+Int(file.bytes) <= 64_000_000 {
                let data=index >= originalCount ? added[index-originalCount].data : (try? Data(contentsOf:attachmentURL(id,index:index)))
                if let data { images[hash]=data; total += data.count }
            }
        }
        for hash in ambiguous { images[hash]=nil; pdfs[hash]=nil }
        return try SafeENMLRenderer.render(draftENML ?? enml,images:images,resources:resources,pdfs:pdfs,editingSupport:editingSupport)
    }
}

// Lifecycle authority is separate from immutable/approved document payloads. No move-to-Trash
// operation relocates originals. Purge tombstones remain after owned payload deletion.
private extension LocalLibraryStore {
    var trashEntries:[UUID:DocumentTrashEntry] {
        var result:[UUID:DocumentTrashEntry]=[:]
        for entry in privateTrash?.entries.values ?? Dictionary<String,DocumentTrashEntry>().values { result[entry.id]=entry }
        for entry in sharedTrash?.entries.values ?? Dictionary<String,DocumentTrashEntry>().values { result[entry.id]=entry }
        return result
    }
    func trashEntry(_ id:UUID) -> DocumentTrashEntry? { sharedTrash?.entries[id.uuidString] ?? privateTrash?.entries[id.uuidString] }
    var sharedTrashURL:URL { root.appendingPathComponent("trash-state.json") }
    var privateTrashURL:URL { (localWorkRoot ?? root).appendingPathComponent("local-trash-state.json") }
    var trashCacheURL:URL { (localStateRoot ?? root.appendingPathComponent("cache")).appendingPathComponent("known-trash-state.json") }
    func loadTrashCatalogs() throws {
        let prior=sharedTrash
        if FileManager.default.fileExists(atPath:trashCacheURL.path), sharedTrash == nil {
            let cached=try JSONDecoder().decode(DocumentTrashCatalog.self,from:Data(contentsOf:trashCacheURL)); try cached.validate(for:libraryID); sharedTrash=cached
        }
        var required = !(sharedTrash?.entries.isEmpty ?? true)
        if storageKind.isProduction { if try LibraryStorageService.descriptor(at:root).schemaVersion >= 6 { required=true } }
        if FileManager.default.fileExists(atPath:sharedTrashURL.path) {
            let incoming=try JSONDecoder().decode(DocumentTrashCatalog.self,from:readLibraryData(sharedTrashURL)); try incoming.validate(for:libraryID)
            try productionFiles?.verifyTrashHead(incoming)
            if let known=sharedTrash, !known.accepts(incoming) { throw LibraryStorageError.conflict("Older or competing Trash state was retained; document resurrection was blocked.") }
            sharedTrash=incoming; try cacheTrashState(incoming)
        } else if required {
            try? FileManager.default.startDownloadingUbiquitousItem(at:sharedTrashURL)
            throw LibraryStorageError.pending("Required Trash metadata is missing or not downloaded; retained deletion state was not discarded.")
        } else if sharedTrash == nil { sharedTrash = .init(libraryID:libraryID) }
        let localSource = FileManager.default.fileExists(atPath:privateTrashURL.path) ? privateTrashURL : root.appendingPathComponent("local-trash-state.json")
        if FileManager.default.fileExists(atPath:localSource.path), localWorkRoot != nil {
            let local=try JSONDecoder().decode(DocumentTrashCatalog.self,from:Data(contentsOf:localSource)); try local.validate(for:libraryID); privateTrash=local
        } else if privateTrash == nil { privateTrash = .init(libraryID:libraryID) }
        trashCatalogChanged = prior != sharedTrash
    }
    func cacheTrashState(_ catalog:DocumentTrashCatalog) throws {
        try FileManager.default.createDirectory(at:trashCacheURL.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(catalog).write(to:trashCacheURL,options:.atomic)
    }
    func saveTrashEntry(_ entry:DocumentTrashEntry) throws {
        let shared=entry.published || !storageKind.isProduction || sharedTrash?.entries[entry.id.uuidString] != nil
        var catalog=(shared ? sharedTrash : privateTrash) ?? .init(libraryID:libraryID)
        catalog.set(entry); try catalog.validate(for:libraryID)
        let url=shared ? sharedTrashURL : privateTrashURL
        let data=try JSONEncoder().encode(catalog)
        if !shared || productionFiles == nil {
            let history=url.deletingLastPathComponent().appendingPathComponent("trash-history")
            try FileManager.default.createDirectory(at:history,withIntermediateDirectories:true)
            try data.write(to:history.appendingPathComponent("\(catalog.revision.id).json"),options:.withoutOverwriting)
        }
        try writeLibraryData(data,to:url)
        if shared {
            sharedTrash=catalog; try cacheTrashState(catalog)
            if storageKind.isProduction {
                let descriptor=try LibraryStorageService.descriptor(at:root)
                if descriptor.schemaVersion < 6 {
                    try writeLibraryData(JSONEncoder().encode(LibraryDescriptor(schemaVersion:6,id:libraryID,notebooks:descriptor.notebooks,kind:storageKind)),to:root.appendingPathComponent("library.json"))
                }
            }
        } else { privateTrash=catalog }
    }
    func applyTrashStates() {
        for (id,entry) in trashEntries {
            if entry.state == .purged { if records[id] != nil { records[id]=nil }; continue }
            if var record=records[id] {
                if entry.state == .trashed { record.status = .trashed }
                else if record.status == .trashed { record.status=entry.originalStatus }
                if records[id]?.status != record.status { records[id]=record }
            }
        }
    }
    func matchesMigration(_ entry:DocumentTrashEntry,id:UUID?,export:String,ordinal:Int,fingerprint:String?) -> Bool {
        entry.id == id || (entry.migrationExport == export && entry.migrationOrdinal == ordinal) || (fingerprint != nil && entry.migrationFingerprint == fingerprint)
    }
    func activeMigrationRecord(export:String,ordinal:Int,fingerprint:String?) -> DocumentMetadata? {
        records.values.filter { $0.status == .approved && trashEntry($0.id)?.state != .purged && trashEntry($0.id)?.state != .trashed &&
            (($0.migration?.exportSHA256 == export && $0.migration?.noteOrdinal == ordinal) || (fingerprint != nil && $0.migration?.fingerprint == fingerprint && trashEntries.values.contains { $0.migrationFingerprint == fingerprint }))
        }.sorted { $0.id.uuidString < $1.id.uuidString }.first
    }
    func deletedMigrationEntry(id:UUID?,export:String,ordinal:Int,fingerprint:String?) -> DocumentTrashEntry? {
        trashEntries.values.filter { $0.state != .active && matchesMigration($0,id:id,export:export,ordinal:ordinal,fingerprint:fingerprint) }
            .sorted { $0.modifiedAt == $1.modifiedAt ? $0.id.uuidString < $1.id.uuidString : $0.modifiedAt > $1.modifiedAt }.first
    }
    func purgeNeedsRetry(_ entry:DocumentTrashEntry) -> Bool {
        if !entry.purgeComplete { return true }
        let candidates=[root.appendingPathComponent("documents/\(entry.id)"),root.appendingPathComponent("staging/\(entry.id)"),(localWorkRoot ?? root).appendingPathComponent("staging/\(entry.id)")]
        return candidates.contains { FileManager.default.fileExists(atPath:$0.path) }
    }
    func purgeOwnedCopies(_ entry:DocumentTrashEntry) throws {
        let fm=FileManager.default
        var packages:[(URL,Bool)]=[(try safeURL("documents/\(entry.id)"),true),(try safeURL("staging/\(entry.id)"),false)]
        if localWorkRoot != nil { packages.append((try ProductionLibraryFiles.safe("staging/\(entry.id)",under:root),false)) }
        // Local/legacy transactions belong to this UUID only; unrelated transactions are retained.
        for folder in [try safeURL("transactions"),try ProductionLibraryFiles.safe("transactions",under:root)] {
            for candidate in (try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [] where UUID(uuidString:candidate.lastPathComponent) != nil {
                if let metadata=try? MetadataCodec.decode(Data(contentsOf:candidate.appendingPathComponent("metadata.json"))), metadata.id == entry.id { packages.append((candidate,false)) }
            }
        }
        var visited:Set<String>=[]
        for (folder,canonical) in packages where visited.insert(ProductionLibraryFiles.canonicalPath(folder)).inserted {
            guard fm.fileExists(atPath:folder.path) else { continue }
            guard try fm.attributesOfItem(atPath:folder.path)[.type] as? FileAttributeType == .typeDirectory else { throw LibraryError.unsafePath }
            let relative=try ProductionLibraryFiles.relativePath(folder,under:isLocalWork(folder) ? localWorkRoot! : root)
            _ = try ProductionLibraryFiles.safe(relative,under:isLocalWork(folder) ? localWorkRoot! : root)
            var coordination:NSError?,failure:Error?
            NSFileCoordinator().coordinate(writingItemAt:folder,options:.forDeleting,error:&coordination) { target in
                do {
                    let metadata=target.appendingPathComponent("metadata.json")
                    if fm.fileExists(atPath:metadata.path) {
                        try ProductionLibraryFiles.available(metadata,current:true)
                        let value=try MetadataCodec.decode(Data(contentsOf:metadata))
                        guard value.id == entry.id, value.sha256 == entry.sourceSHA256,
                              !canonical || value.revision.id == entry.metadataRevision || value.revision.number < entry.metadataNumber else { throw LibraryError.staleRevision }
                    }
                    try fm.removeItem(at:target)
                } catch { failure=error }
            }
            if let coordination { throw coordination }; if let failure { throw failure }
        }
        let revisions=try ProductionLibraryFiles.safe("revisions",under:root)
        for url in (try? fm.contentsOfDirectory(at:revisions,includingPropertiesForKeys:nil)) ?? [] where url.pathExtension == "json" {
            let revision=try JSONDecoder().decode(LibraryRevisionCopy.self,from:ProductionLibraryFiles.coordinatedRead(url))
            guard ["documents/\(entry.id)/metadata.json","staging/\(entry.id)/metadata.json"].contains(revision.path) else { continue }
            let metadata=try MetadataCodec.decode(revision.data)
            guard metadata.id == entry.id, metadata.sha256 == entry.sourceSHA256 else { throw LibraryError.integrityFailure }
            try ProductionLibraryFiles.available(url,current:true); try fm.removeItem(at:url)
        }
        if let localStateRoot {
            for name in ["processing-recovery","conflicts","failed-publications","metadata-recovery"] {
                let folder=localStateRoot.appendingPathComponent(name)
                guard let files=fm.enumerator(at:folder,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey]) else { continue }
                for case let file as URL in files {
                    let attributes=try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
                    if attributes.isSymbolicLink == true { files.skipDescendants(); continue }
                    guard attributes.isRegularFile == true, file.pathExtension == "json" else { continue }
                    let data=try Data(contentsOf:file)
                    let payload=(try? JSONDecoder().decode(LibraryRevisionCopy.self,from:data))?.data ?? data
                    if let metadata=try? MetadataCodec.decode(payload), metadata.id == entry.id {
                        guard metadata.sha256 == entry.sourceSHA256 else { throw LibraryError.integrityFailure }
                        try fm.removeItem(at:file)
                    }
                }
            }
        }
        // Shared source ENEX archives/checkpoints and independent backups are intentionally retained.
    }
}
public extension LocalLibraryStore {
    func performTrashAction(_ action:DocumentTrashAction,selections:[DocumentTrashSelection]) throws -> DocumentTrashResult {
        try requireTagReady(); try loadTrashCatalogs()
        var result=DocumentTrashResult()
        for request in selections {
            do {
                var existing=trashEntry(request.id)
                guard existing?.revision.id == request.trashRevision else { throw LibraryError.staleRevision }
                if case .deletePermanently = action, let entry=existing, entry.state == .purged {
                    try purgeOwnedCopies(entry); var finished=entry; finished.purgeComplete=true; finished.transition(.purged); try saveTrashEntry(finished); result.succeeded += 1; continue
                }
                let record=try document(request.id)
                guard record.revision.id == request.metadataRevision, record.status != .processing, !savedExtractionIDs.contains(record.id) else { throw LibraryError.staleRevision }
                let current=try readRecord("\(try base(record))/metadata.json")
                guard current.revision.id == record.revision.id, current.sha256 == record.sha256 else { throw LibraryError.staleRevision }
                switch action {
                case .moveToTrash:
                    guard record.status != .trashed else { throw LibraryError.invalidState }
                    var entry=DocumentTrashEntry(record:record,published:record.status == .approved,state:.trashed)
                    if let previous=existing { entry.revision = .init(parentID:previous.revision.id,number:previous.revision.number+1) }
                    try saveTrashEntry(entry)
                case .restore:
                    guard record.status == .trashed, var entry=existing, entry.state == .trashed else { throw LibraryError.invalidState }
                    let raw=try readRecord("\(try base(record))/metadata.json")
                    guard raw.revision.id == entry.metadataRevision, raw.sha256 == entry.sourceSHA256 else { throw LibraryError.staleRevision }
                    entry.transition(.active); try saveTrashEntry(entry)
                    let originalFields=raw.approved ?? raw.editableFields
                    if (originalFields.tagIDs ?? []).compactMap({ $0 }).contains(where:{ id in !tagCatalog.active.contains(where:{ $0.id == id }) }) {
                        result.messages.append("Some original tags are unavailable. Their retained associations need manual review; no tags were recreated.")
                    }
                    if let notebook=(raw.approved ?? raw.reviewDraft ?? raw.suggested)?.notebookID, !notebookCatalog.notebooks.contains(where:{ $0.id == notebook }) {
                        result.messages.append("An original notebook is unavailable; its identifier is retained for manual reassignment.")
                    }
                case .deletePermanently:
                    guard record.status == .trashed, var entry=existing, entry.state == .trashed else { throw LibraryError.invalidState }
                    entry.transition(.purged); entry.purgeComplete=false
                    try saveTrashEntry(entry) // durable tombstone BEFORE any owned payload is removed
                    existing=entry; applyTrashStates()
                    try fault?(.trashTombstone(entry.id))
                    try purgeOwnedCopies(entry)
                    entry.purgeComplete=true; entry.transition(.purged); try saveTrashEntry(entry)
                }
                applyTrashStates(); result.succeeded += 1
            } catch { result.failed += 1; result.messages.append("\(request.id.uuidString.prefix(8)): \(error.localizedDescription)"); applyTrashStates() }
        }
        do { try synchronizeSearchIndex() } catch { result.messages.append("Search index refresh is pending; use Rebuild Search Index.") }
        return result
    }
    func trashSelections(includePendingPurges:Bool = false) throws -> [DocumentTrashSelection] {
        try checkOpen()
        return trashEntries.values.filter { $0.state == .trashed || (includePendingPurges && $0.state == .purged && purgeNeedsRetry($0)) }.map {
            .init(id:$0.id,metadataRevision:records[$0.id]?.revision.id ?? $0.metadataRevision,trashRevision:$0.revision.id)
        }
    }
    func deleteEmptyNotebook(_ id:UUID) throws {
        try requireTagReady()
        if productionFiles != nil { _ = try reloadSynchronizedChanges() }
        guard incompletePublishedRecords.isEmpty, !records.values.contains(where:{ ($0.approved ?? $0.reviewDraft ?? $0.suggested)?.notebookID == id }) else { throw LibraryStorageError.invalid("This notebook still has documents or recoverable assignments. Move them first; nothing was deleted.") }
        var updated=notebookCatalog; try updated.deleteEmptyNotebook(id); try publishNotebookCatalog(updated)
    }
}

public struct LibrarySynchronizationStatus:Sendable,Equatable {
    public var phase="opening", message="Opening device-local library index…"
    public var processed=0, total=0, pending=0, metadataReads=0
    public var writable=false
    public init() { }
}

public extension LocalLibraryStore {
    /// UI startup only. Return the disposable local projection before touching document trees.
    static func openIndexed(at root:URL,localState:URL? = nil) async throws -> LocalLibraryStore {
        let store=try LocalLibraryStore(root:root,fault:nil,notebookFault:nil,tagFault:nil,localState:localState)
        await store.loadIndexedProjection()
        return store
    }
    func checkpointLocalIndex() throws {
        try checkOpen(); try openLocalIndex()
        let snapshot=try snapshot()
        let header=CachedLibraryHeader(libraryID:libraryID,root:ProductionLibraryFiles.canonicalPath(root),notebooks:notebookCatalog,tags:tagCatalog,sharedTrash:sharedTrash,privateTrash:privateTrash,warnings:warnings,notebookCounts:snapshot.notebookCounts,tagCounts:snapshot.tagCounts,groupCounts:snapshot.groupCounts)
        try searchIndex?.saveLibrary(header,records:records,stamps:recordStamps)
    }
    /// Bounded, cooperative work; cached navigation/reads can interleave at each batch.
    func reconcileIndexed(adoptForWriting:Bool = false,progress:@escaping @Sendable(LibrarySynchronizationStatus)->Void = { _ in }) async -> Bool {
        guard indexedMode, !reconciliationRunning, !productionMigrationAuthorized, !closed else { return false }
        reconciliationRunning=true
        defer { reconciliationRunning=false }
        let previous=synchronization
        synchronization.phase="checking"; synchronization.message="Checking synchronized metadata; cached documents remain available."; synchronization.processed=0; synchronization.metadataReads=0
        progress(synchronization)
        pendingDownloads=[]
        var notices:[String]=[]
        do {
            try checkOpen()
            if productionFiles == nil {
                // Existing local recovery remains authoritative; it is off the startup path.
                indexedReady=true
                if !initialRecovery { try loadForOpen(); initialRecovery=true }
            } else {
                try productionFiles?.checkConflicts()
                if adoptForWriting { try productionFiles?.adoptCatalogBaselines() }
                try loadTrashCatalogs(); applyTrashStates()
                try loadNotebookCatalog(); try loadTagCatalog()
                var items:[(String,String)]=[]
                for directory in ["documents","staging"] {
                    do { items += try entries(directory).filter { UUID(uuidString:$0) != nil }.map { (directory,$0) } }
                    catch { requestIndexedDownload(try safeURL(directory)); throw error }
                }
                synchronization.total=items.count
                var seen:Set<UUID>=[]
                for (offset,item) in items.enumerated() {
                    if closed || Task.isCancelled { throw CancellationError() }
                    let (directory,name)=item, id=UUID(uuidString:name)!
                    if trashEntry(id)?.state == .purged { if records[id] != nil { records[id]=nil }; recordStamps[id]=nil; continue }
                    if directory == "staging", records[id]?.status == .approved { continue }
                    seen.insert(id)
                    let prefix="\(directory)/\(name)"
                    do {
                        let metadata=try safeURL("\(prefix)/metadata.json")
                        try ProductionLibraryFiles.available(metadata,current:false)
                        let metadataStamp=try ProductionLibraryFiles.signature(metadata)
                        var stamp=metadataStamp
                        if let record=records[id] { stamp += ":original:" + (try ProductionLibraryFiles.signature(safeURL("\(prefix)/\(record.storedFilePath)"))) }
                        if let cached=recordStamps[id], cached.hasPrefix(stamp+"#"), records[id] != nil {
                            let hash=String(cached.suffix(64))
                            productionFiles?.prime("\(prefix)/metadata.json",hash:hash,stamp:metadataStamp,adopt:adoptForWriting)
                            incompletePublishedRecords.remove(id)
                        } else {
                            synchronization.metadataReads += 1
                            let record=try readRecord("\(prefix)/metadata.json")
                            guard record.id == id else { throw LibraryError.integrityFailure }
                            if directory == "documents" { try verifyPublishedPackage(record,prefix:prefix) }
                            _ = try verify(record,prefix:prefix,includingCompanions:false)
                            records[id]=record
                            stamp=(try ProductionLibraryFiles.signature(metadata))+":original:"+(try ProductionLibraryFiles.signature(safeURL("\(prefix)/\(record.storedFilePath)")))
                            let actual=try Self.checksum(of:metadata)
                            recordStamps[id]=stamp+"#"+actual
                            productionFiles?.prime("\(prefix)/metadata.json",hash:actual,stamp:try ProductionLibraryFiles.signature(metadata),adopt:adoptForWriting)
                            incompletePublishedRecords.remove(id)
                        }
                    } catch {
                        incompletePublishedRecords.insert(id)
                        if let url=try? safeURL("\(prefix)/metadata.json") { requestIndexedDownload(url) }
                        if let record=records[id], let url=try? safeURL("\(prefix)/\(record.storedFilePath)") { requestIndexedDownload(url) }
                        if notices.count < 20 { notices.append("\(id.uuidString.prefix(8)): retained last indexed state; awaiting download or integrity/conflict review. \(error.localizedDescription)") }
                    }
                    synchronization.processed=offset+1
                    if offset % 64 == 63 { progress(synchronization); await Task.yield() }
                }
                // Missing packages are not deletion authority. Retain cached records until a
                // validated lifecycle tombstone arrives, and retry possible placeholders.
                for id in Set(records.keys).subtracting(seen) where trashEntry(id)?.state != .purged {
                    if records[id]?.status == .approved || records[id]?.status == .trashed {
                        requestIndexedDownload(try safeURL("documents/\(id)/metadata.json"))
                        if notices.count < 20 { notices.append("\(id.uuidString.prefix(8)): package unavailable; last indexed record retained.") }
                    }
                }
                applyTrashStates(); indexedReady=true
                if !initialRecovery {
                    for var record in records.values where record.status != .trashed && (record.status == .processing || record.extractionSummary?.status == .processing) {
                        guard try base(record).hasPrefix("staging/") else { continue }
                        if record.status == .processing { record.status = .readyForAnalysis }
                        record.extractionSummary=record.extractionSummary?.replacingStatus(.partial); record.processingDeviceID=nil
                        record.reviewWarnings.append("Interrupted local processing retained; retry explicitly."); record.recordRevision()
                        try writeRecord(record,at:"\(try base(record))/metadata.json"); records[record.id]=record; recordStamps[record.id]=nil
                    }
                }
                if !initialRecovery { notices += try recoverProductionPublications(); initialRecovery=true }
            }
            warnings=notices; synchronization.writable=indexedReady && !tagRecoveryRequired
            try checkpointLocalIndex()
            synchronization.phase="indexing"; synchronization.message="Updating local search for changed documents…"
            synchronization.total=try pendingSearchRecords(); synchronization.processed=0; progress(synchronization)
            var lastPending=Int.max
            while !Task.isCancelled, !closed {
                let count=try pendingSearchRecords()
                guard count > 0, count < lastPending else { break }; lastPending=count
                try synchronizeSearchIndex(limit:64)
                synchronization.processed=synchronization.total-(try pendingSearchRecords()); progress(synchronization)
                await Task.yield()
            }
            synchronization.pending=pendingDownloads.count + searchRetryAfter.count
            synchronization.phase=synchronization.pending == 0 ? "current" : "waiting"
            synchronization.message=synchronization.pending == 0 ? "Library up to date · \(records.count) indexed records. Local search updated." : "Waiting for \(synchronization.pending) files/downloads or search updates or integrity review. Last indexed documents remain available; retries are automatic."
        } catch {
            indexedReady=false
            synchronization.writable=indexedReady && !tagRecoveryRequired
            synchronization.phase="waiting"; synchronization.pending=max(1,pendingDownloads.count)
            synchronization.message="Synchronization paused; indexed documents retained. Retrying automatically. \(error.localizedDescription)"
            // Still overlay locally known deletion high-water state on all cached records.
            applyTrashStates()
        }
        progress(synchronization)
        return previous != synchronization
    }
}

private extension LocalLibraryStore {
    func requireIndexedWrites() throws {
        if indexedMode && !indexedReady { throw LibraryStorageError.pending("Checking the library’s catalogs and deletion/conflict state. Cached documents remain readable; retry editing after synchronization.") }
    }
    func openLocalIndex(rebuild:Bool = false) throws {
        let cache=try localStateRoot?.appendingPathComponent("cache") ?? safeURL("cache")
        try FileManager.default.createDirectory(at:cache,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let url=cache.appendingPathComponent("search.sqlite")
        if searchIndex == nil {
            do { searchIndex=try LocalSearchIndex(url:url) }
            catch {
                guard rebuild else { throw error }
                for suffix in ["","-wal","-shm"] { let file=URL(fileURLWithPath:url.path+suffix);if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.moveItem(at:file,to:cache.appendingPathComponent("unreadable-\(UUID()).sqlite"+suffix)) } }
                searchIndex=try LocalSearchIndex(url:url);backgroundArtifacts.removeAll();backgroundPaused=nil
            }
        }
        if rebuild { try searchIndex?.clearSearchDocuments() }
    }
    func loadIndexedProjection() {
        indexedMode=true
        do {
            try openLocalIndex()
            if let cached=try searchIndex?.loadLibrary(id:libraryID,root:ProductionLibraryFiles.canonicalPath(root)) {
                records=cached.records; recordStamps=cached.stamps
                notebookCatalog=cached.header.notebooks; tagCatalog=cached.header.tags
                sharedTrash=cached.header.sharedTrash; privateTrash=cached.header.privateTrash; warnings=cached.header.warnings
                projection=(records.values.sorted { $0.importedAt > $1.importedAt },cached.header.notebookCounts,cached.header.tagCounts,cached.header.groupCounts)
                synchronization.message="\(records.count) cached records available · checking synchronized changes in background."
            } else { synchronization.message="Building the device-local library index in background…" }
            if FileManager.default.fileExists(atPath:trashCacheURL.path) {
                let latest=try JSONDecoder().decode(DocumentTrashCatalog.self,from:Data(contentsOf:trashCacheURL)); try latest.validate(for:libraryID)
                if sharedTrash?.accepts(latest) != false { sharedTrash=latest }
            }
            applyTrashStates()

        } catch {
            records=[:]; recordStamps=[:]
            searchIndex=nil
            if let cache=try? localStateRoot?.appendingPathComponent("cache") ?? safeURL("cache") {
                let database=cache.appendingPathComponent("search.sqlite"), quarantine=cache.appendingPathComponent("unreadable-\(UUID()).sqlite")
                for suffix in ["","-wal","-shm"] {
                    let from=URL(fileURLWithPath:database.path+suffix), to=URL(fileURLWithPath:quarantine.path+suffix)
                    if FileManager.default.fileExists(atPath:from.path) { try? FileManager.default.moveItem(at:from,to:to) }
                }
            }
            synchronization.message="Local index unavailable; rebuilding the projection from authoritative files in background. \(error.localizedDescription)"
        }
    }
    func requestIndexedDownload(_ url:URL) {
        pendingDownloads.insert(url)
        try? FileManager.default.startDownloadingUbiquitousItem(at:url)
    }
    func pendingSearchRecords() throws -> Int {
        try openLocalIndex()
        try refreshBackgroundCatalog()
        return records.values.filter { $0.status != .trashed && (searchRetryAfter[$0.id] ?? .distantPast) <= Date() && searchIndex?.revisions[$0.id.uuidString] != backgroundSearchRevision($0) }.count
    }
}


public extension LocalLibraryStore {
    /// Only a visible row calls this; inspect one representative asset, never all attachments.
    func previewSource(_ id:UUID) throws -> DocumentPreviewSource {
        let record=try document(id), fields=record.approved ?? record.editableFields
        let cache=(localStateRoot ?? root).appendingPathComponent("cache/previews")
        var excerpt=fields.summary?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        if excerpt.isEmpty, record.note != nil || record.migration != nil { excerpt=(try? noteContent(id).text) ?? "" }
        excerpt=String(excerpt.split(whereSeparator: { $0.isWhitespace }).joined(separator:" ").prefix(320))
        var url:URL?, mime:String?
        if let resources=record.migration?.resources, let index=resources.firstIndex(where:{ resource in
            guard let file=resource.file, file.bytes <= 25_000_000 else { return false }
            return resource.mime == "application/pdf" || ["image/png","image/jpeg","image/tiff","image/gif","image/bmp","image/heic","image/heif","image/webp"].contains(resource.mime.lowercased())
        }) { url=try? attachmentURL(id,index:index); mime=resources[index].mime }
        else if record.sourceFormat == "pdf", record.migration == nil, record.fileSize <= 50_000_000 { url=try? documentURL(id); mime="application/pdf" }
        return .init(key:DocumentPreviewSource.identity(libraryID:libraryID,root:root,record:record),excerpt:excerpt,url:url,mime:mime,cacheDirectory:cache)
    }
}

extension LocalLibraryStore {
    private func validateRichNote(_ rich:RichNoteDocument,record:DocumentMetadata?) throws {
        guard rich.enml.utf8.count <= 5_000_000,rich.text.utf8.count <= 5_000_000,rich.assets.count <= 128,
              Set(rich.assets.map(\.id)).count == rich.assets.count,
              rich.assets.reduce(0,{ $0+($1.data?.count ?? 0) }) <= 64_000_000 else { throw LibraryError.invalidState }
        _ = try SafeENMLRenderer.render(rich.enml)
        for asset in rich.assets {
            guard asset.name.utf8.count <= 1024,asset.mime.range(of:"^[a-zA-Z0-9.+-]+/[a-zA-Z0-9.+-]+$",options:.regularExpression) != nil else { throw LibraryError.invalidState }
            if let data=asset.data {
                guard asset.importedIndex == nil,data.count <= 25_000_000,ProductionLibraryFiles.hash(data) == asset.sha256,
                      Insecure.MD5.hash(data:data).map({String(format:"%02x",$0)}).joined() == asset.md5 else { throw LibraryError.integrityFailure }
            } else {
                guard let index=asset.importedIndex,let resources=record?.migration?.resources,resources.indices.contains(index),
                      resources[index].md5 == asset.md5,resources[index].file?.sha256 == asset.sha256,resources[index].mime == asset.mime else { throw LibraryError.integrityFailure }
            }
        }
    }
    public func editableNote(_ id:UUID) throws -> RichNoteDocument {
        let record=try document(id),prefix=try base(record)
        if record.note != nil {
            let body=try readNoteBody(record,prefix:prefix)
            if let rich=body.rich { return rich }
            return .init(enml:"<en-note><pre>"+SafeENMLRenderer.escaped(body.text)+"</pre></en-note>",text:body.text,assets:try importedNoteAssets(record))
        }
        if record.sourceFormat == "pdf",record.migration == nil { return PDFNoteText().document }
        guard let file=record.migration?.files.first(where:{ $0.path == "content.enml" }),file.bytes <= 5_000_000 else { throw LibraryError.invalidState }
        let url=try safeURL("\(prefix)/\(file.path)")
        if productionFiles != nil { try ProductionLibraryFiles.available(url,current:false) }
        guard try Self.checksum(of:url) == file.sha256 else { throw LibraryError.integrityFailure }
        return .init(enml:try String(contentsOf:url,encoding:.utf8),text:try noteContent(id).text,assets:try importedNoteAssets(record))
    }
    private func importedNoteAssets(_ record:DocumentMetadata) throws -> [RichNoteAsset] {
        (record.migration?.resources ?? []).enumerated().compactMap { index,resource in
            guard let file=resource.file,let md5=resource.md5 else { return nil }
            let key=ProductionLibraryFiles.hash(Data("\(record.id):\(index):\(file.sha256)".utf8)),h=Array(key.prefix(32))
            let uuid=String(h[0..<8])+"-"+String(h[8..<12])+"-"+String(h[12..<16])+"-"+String(h[16..<20])+"-"+String(h[20..<32])
            return .init(id:UUID(uuidString:uuid)!,name:resource.originalFilename,mime:resource.mime,sha256:file.sha256,md5:md5,importedIndex:index)
        }
    }
    public func richNoteAsset(_ id:UUID,assetID:UUID) throws -> (Data,String,String) {
        let document=try editableNote(id)
        guard let asset=document.assets.first(where:{ $0.id == assetID }) else { throw LibraryError.missingDocument }
        if let data=asset.data { return (data,asset.mime,asset.name) }
        guard let index=asset.importedIndex else { throw LibraryError.missingDocument }
        return (try Data(contentsOf:attachmentURL(id,index:index)),asset.mime,asset.name)
    }
}

public extension LocalLibraryStore {
    /// Explicit export only: complete, verified bytes or an error, never a partial report.
    func exportPortableNote(_ id:UUID) throws -> Data {
        var note=try editableNote(id)
        var total=0
        for index in note.assets.indices {
            let asset=note.assets[index]
            let data:Data
            if let embedded=asset.data { data=embedded }
            else if let source=asset.importedIndex { data=try Data(contentsOf:attachmentURL(id,index:source)) }
            else { throw LibraryError.missingDocument }
            total += data.count;guard total <= 100_000_000 else { throw LibraryStorageError.invalid("Portable note export is limited to 100 MB. Export large original attachments separately.") }
            note.assets[index] = .init(id:asset.id,name:asset.name,mime:asset.mime,sha256:asset.sha256,md5:asset.md5,data:data)
        }
        struct Export:Codable { let schemaVersion=1;let metadata:DocumentMetadata;let content:RichNoteDocument }
        return try tagEncoder().encode(Export(metadata:document(id),content:note))
    }
}

// Device-local, disposable search enrichment. Never writes document metadata or source files.
extension LocalLibraryStore {
    private var backgroundBinding:String { ProductionLibraryFiles.hash(Data((libraryID.uuidString+ProductionLibraryFiles.canonicalPath(root)).utf8)) }
    private func refreshBackgroundCatalog() throws {
        guard backgroundCatalogVersion != contentVersion || (!backgroundMissing.isEmpty && Date().timeIntervalSince(backgroundCatalogChecked) > 30) else { return }
        backgroundSources.removeAll();backgroundDocumentSources.removeAll();backgroundMissing.removeAll()
        let binding=backgroundBinding,engine=VisionOCRRecognizer.engineSignature+"/background5-automatic-en-US-200-2400"
        func add(_ record:DocumentMetadata,sha:String,mime:String,name:String,location:BackgroundSource.Location,recognition:String?=nil,md5:String?=nil) {
            let type=mime.lowercased()
            guard type == "application/pdf" || ["image/png","image/jpeg","image/tiff","image/gif","image/bmp","image/heic","image/heif","image/webp"].contains(type) else { return }
            let key=ProductionLibraryFiles.hash(Data((binding+sha+type+engine+(recognition.map { ProductionLibraryFiles.hash(Data($0.utf8)) } ?? "")).utf8))
            let source=BackgroundSource(documentID:record.id,key:key,sha256:sha,mime:type,name:String(name.prefix(256)),location:location,recognition:recognition,md5:md5)
            backgroundSources[key,default:[]].append(source)
            if backgroundDocumentSources[record.id]?.contains(key) != true { backgroundDocumentSources[record.id,default:[]].append(key) }
        }
        for record in records.values where ![.trashed,.cancelled,.pendingImport,.processing].contains(record.status) {
            if record.sourceFormat == "pdf",record.migration == nil { add(record,sha:record.sha256,mime:"application/pdf",name:record.originalFilename,location:.original) }
            for (index,resource) in (record.migration?.resources ?? []).enumerated() {
                if let file=resource.file { add(record,sha:file.sha256,mime:resource.mime,name:resource.originalFilename,location:.imported(index),recognition:resource.attributes["recognition"],md5:resource.md5) }
            }
            if record.note?.schemaVersion == 2 {
                do { for asset in try readNoteBody(record,prefix:base(record)).rich?.assets ?? [] where asset.data != nil { add(record,sha:asset.sha256,mime:asset.mime,name:asset.name,location:.rich(asset.id)) } }
                catch { backgroundMissing.insert(record.id) }
            }
        }
        backgroundOrder=backgroundSources.keys.sorted()
        backgroundCatalogVersion=contentVersion;backgroundCatalogChecked=Date()
    }
    private func backgroundArtifact(_ key:String) throws -> BackgroundTextArtifact? {
        if let existing=backgroundArtifacts[key] { return existing }
        guard let index=searchIndex else { return nil }
        do {
            guard let value=try index.backgroundArtifact(key) else { return nil }
            if backgroundArtifacts.count >= 24 { backgroundArtifacts.removeAll() }
            backgroundArtifacts[key]=value;return value
        } catch {
            try index.removeBackgroundArtifact(key);backgroundGeneration += 1
            return nil // A corrupt disposable checkpoint is regenerated; authority is untouched.
        }
    }
    private func saveBackgroundArtifact(_ value:BackgroundTextArtifact) throws {
        var bounded=value
        if try JSONEncoder().encode(value).count > 19_000_000 {
            // Keep the last valid page checkpoint rather than repeatedly recognizing
            // a page whose derived text cannot fit the bounded local artifact.
            bounded=try backgroundArtifact(value.key) ?? .init(key:value.key)
            bounded.state="partial";bounded.warning="Search-text checkpoint capacity reached. Previously indexed pages are retained; open the original for complete content."
            bounded.revision=UUID().uuidString;bounded.retryAfter=nil
        }
        try searchIndex?.saveBackgroundArtifact(bounded)
        if backgroundArtifacts.count >= 24 { backgroundArtifacts.removeAll() }
        backgroundArtifacts[value.key]=bounded;backgroundGeneration += 1
    }
    private func backgroundSearchRevision(_ record:DocumentMetadata) -> String {
        let additions=(backgroundDocumentSources[record.id] ?? []).compactMap { key -> String? in
            guard let header=searchIndex?.sourceHeaders[key],header.processed > 0 else { return nil };return key+header.revision
        }.sorted().joined()
        return "package1-v1:"+record.revision.id.uuidString+notebookCatalog.revision.id.uuidString+(record.note?.schemaVersion == 2 ? ":rich-attachments5" : "")+((backgroundDocumentSources[record.id] ?? []).isEmpty ? "" : ":background5-catalog")+(additions.isEmpty ? "" : ":background5:"+ProductionLibraryFiles.hash(Data(additions.utf8)))
    }
    private func backgroundInput(_ source:BackgroundSource) throws -> Data {
        if let cached=backgroundBytes,cached.0 == source.key { return cached.1 }
        let data:Data
        switch source.location {
        case .original,.imported:
            let url:URL
            switch source.location { case .original:url=try documentURL(source.documentID);case .imported(let index):url=try attachmentURL(source.documentID,index:index);default:throw LibraryError.invalidState }
            let handle=try FileHandle(forReadingFrom:url);defer { try? handle.close() }
            data=try handle.read(upToCount:50_000_001) ?? Data()
        case .rich(let asset):data=try richNoteAsset(source.documentID,assetID:asset).0
        }
        guard data.count <= 50_000_000,ProductionLibraryFiles.hash(data) == source.sha256 else { throw LibraryError.integrityFailure }
        backgroundBytes=(source.key,data);return data
    }
    /// Preserve native text immediately, even while OCR is paused. Usable pages
    /// become completed checkpoints; only remaining pages need Vision later.
    private func backgroundNativeText(_ source:BackgroundSource) throws -> String {
        var artifact=try backgroundArtifact(source.key) ?? .init(key:source.key)
        if let text=artifact.nativeText { return text }
        let data=try backgroundInput(source)
        guard let pdf=PDFDocument(data:data),!pdf.isLocked,pdf.pageCount > 0 else { throw PDFExtractionError.unreadable }
        var parts:[String]=[],size=0,usable:[SourceTextPage]=[]
        for index in 0..<pdf.pageCount {
            let text=pdf.page(at:index)?.string ?? "";size += text.utf8.count
            if size > 8_000_000 { artifact.warning="Existing text exceeds the 8 MB search-text limit. Open the PDF for complete content.";break }
            parts.append(text)
            if index < 256,TextQualityAssessment.assess(text).isUsable { usable.append(.init(number:index+1,text:text,method:.nativeText,status:.completed)) }
        }
        artifact.nativeText=parts.joined(separator:"\n")
        if pdf.pageCount <= 256 {
            artifact.totalPages=pdf.pageCount
            let old=Dictionary(uniqueKeysWithValues:artifact.pages.map { ($0.number,$0) })
            artifact.pages=usable.map { old[$0.number] ?? $0 }+artifact.pages.filter { page in !usable.contains { $0.number == page.number } }
            artifact.pages.sort { $0.number < $1.number }
            if artifact.pages.count == artifact.totalPages { artifact.state=artifact.pages.allSatisfy { $0.status == .completed || $0.status == .blank } ? "complete" : "partial" }
        } else { artifact.state="failed";artifact.warning="Background OCR supports up to 256 pages; existing PDF text remains searchable." }
        artifact.revision=UUID().uuidString;try saveBackgroundArtifact(artifact);backgroundBytes=nil
        return artifact.nativeText ?? ""
    }
    private func indexedBackgroundText(_ source:BackgroundSource) throws -> String {
        let artifact=try backgroundArtifact(source.key)
        if artifact?.state == "complete" { return (artifact?.nativeText ?? "")+"\n"+(artifact?.text ?? "") }
        let reused=source.recognition.flatMap { EvernoteRecognitionText.read($0,resourceMD5:source.md5) } ?? ""
        if source.mime == "application/pdf" { return (try backgroundNativeText(source))+"\n"+(artifact?.text ?? "") }
        return reused+"\n"+(artifact?.text ?? "")
    }
    public func backgroundTextStatus() throws -> BackgroundTextStatus {
        try checkOpen();try openLocalIndex();try refreshBackgroundCatalog()
        if backgroundPaused == nil { backgroundPaused=try searchIndex?.backgroundPaused(backgroundBinding) ?? true }
        var status=BackgroundTextStatus();status.paused=backgroundPaused ?? true;status.running=backgroundRunning;status.generation=backgroundGeneration
        status.total=backgroundSources.count;status.waiting=backgroundMissing.count
        for key in backgroundOrder {
            switch searchIndex?.sourceHeaders[key]?.state {
            case "complete":status.completed += 1
            case "partial":status.partial += 1
            case "failed":status.failed += 1
            case "waiting":status.waiting += 1
            default:break
            }
        }
        status.indexPending=records.values.count { $0.status != .trashed && searchIndex?.revisions[$0.id.uuidString] != backgroundSearchRevision($0) }
        status.stage=status.paused ? "Background OCR paused" : status.completed+status.partial+status.failed == status.total && status.waiting == 0 ? (status.indexPending == 0 ? "Search text up to date; inspect any incomplete files" : "Updating local search (\(status.indexPending) notes remaining)") : "Preparing local search text"
        if indexedMode && !indexedReady { status.stage="Waiting for initial library verification" }
        return status
    }
    public func setBackgroundTextPaused(_ paused:Bool) throws {
        try checkOpen();try openLocalIndex();try searchIndex?.setBackgroundPaused(paused,binding:backgroundBinding)
        backgroundPaused=paused
        if paused { backgroundCancellation.cancel();backgroundBytes=nil } else { backgroundCancellation=ExtractionCancellation() }
    }
    public func retryBackgroundTextFailures() throws {
        try openLocalIndex();try refreshBackgroundCatalog()
        for key in backgroundOrder where ["partial","failed","waiting"].contains(searchIndex?.sourceHeaders[key]?.state ?? "") {
            if var artifact=try backgroundArtifact(key) {
                artifact.pages.removeAll { $0.status != .completed && $0.status != .blank }
                artifact.state="pending";artifact.retryAfter=nil;artifact.warning="";artifact.revision=UUID().uuidString
                try saveBackgroundArtifact(artifact)
            }
        }
    }
    public func runBackgroundTextStep(extractor:(any BackgroundTextExtracting)?=nil,progress:@escaping @Sendable(BackgroundTextStatus)->Void = { _ in }) async throws -> BackgroundTextStatus {
        var status=try backgroundTextStatus()
        guard !status.paused,!backgroundRunning,(!indexedMode || indexedReady) else { return status }
        var selected:BackgroundSource?,artifact:BackgroundTextArtifact?
        for key in backgroundOrder {
            if let header=searchIndex?.sourceHeaders[key],["complete","partial","failed"].contains(header.state) { continue }
            let saved=try backgroundArtifact(key)
            if let retry=saved?.retryAfter,retry > Date() { continue }
            selected=backgroundSources[key]?.first;artifact=saved;break
        }
        guard let source=selected else {
            if status.indexPending > 0 { try synchronizeSearchIndex(limit:64) }
            return try backgroundTextStatus()
        }
        backgroundRunning=true;defer { backgroundRunning=false;backgroundBytes=nil }
        let cancellation=backgroundCancellation
        var value=artifact ?? .init(key:source.key)
        status.running=true;status.filename=source.name;status.stage="Reading verified source";progress(status)
        do {
            // Try another identical library copy if the first one is cloud-only.
            var bytes:Data?,lastError:(any Error)?
            for candidate in backgroundSources[source.key] ?? [] {
                do { bytes=try backgroundInput(candidate);break } catch { lastError=error }
            }
            guard let bytes else { throw lastError ?? LibraryError.missingDocument }
            if source.mime != "application/pdf",let recognition=source.recognition.flatMap({ EvernoteRecognitionText.read($0,resourceMD5:source.md5) }) {
                value.totalPages=1;value.pages=[.init(number:1,text:recognition,method:.nativeText,status:.completed,warnings:["Reused preserved Evernote recognition."])];value.state="complete"
            } else {
                if case .original=source.location,let existing=try extractedText(source.documentID),existing.sourceSHA256 == source.sha256,!existing.pages.isEmpty,existing.pages.count <= 256 {
                    value.totalPages=existing.pages.count
                    for page in existing.pages where page.status == .completed || page.status == .blank {
                        if !value.pages.contains(where:{ $0.number == page.number }) { value.pages.append(page) }
                    }
                }
                let done=Set(value.pages.map(\.number)),next=(1...max(1,value.totalPages)).first { !done.contains($0) }
                if let next {
                    let initial=status,worker=extractor ?? backgroundExtractor
                    let output=try await worker.page(.init(data:bytes,mime:source.mime,key:source.key),number:next,cancellation:cancellation) { update in
                        var current=initial;current.page=update.pageNumber;current.totalPages=update.totalPages;current.stage=update.stage;progress(current)
                    }
                    guard !cancellation.isCancelled,!Task.isCancelled,!closed else { return try backgroundTextStatus() }
                    guard (1...256).contains(output.totalPages),output.page.number == next,output.page.text.utf8.count <= 2_000_000 else { throw LibraryError.invalidState }
                    try refreshBackgroundCatalog();guard backgroundSources[source.key] != nil else { return try backgroundTextStatus() }
                    if let latest=try backgroundArtifact(source.key) { for page in latest.pages where !value.pages.contains(where:{ $0.number == page.number }) { value.pages.append(page) } }
                    value.totalPages=output.totalPages;value.pages.removeAll { $0.number == output.page.number };value.pages.append(output.page)
                }
                value.pages.sort { $0.number < $1.number }
                value.state=value.pages.count == value.totalPages ? (value.pages.allSatisfy { $0.status == .completed || $0.status == .blank } ? "complete" : "partial") : "pending"
            }
            guard !cancellation.isCancelled,!Task.isCancelled else { return try backgroundTextStatus() }
            value.revision=UUID().uuidString;value.retryAfter=nil;try saveBackgroundArtifact(value)
            try synchronizeSearchIndex(limit:32)
        } catch is CancellationError { return try backgroundTextStatus() }
        catch {
            guard !cancellation.isCancelled,!closed else { return try backgroundTextStatus() }
            if case LibraryStorageError.pending = error { value.state="waiting";value.retryAfter=Date().addingTimeInterval(30) }
            else if (error as NSError).domain == NSCocoaErrorDomain, [NSFileReadNoSuchFileError,NSFileReadNoPermissionError].contains((error as NSError).code) { value.state="waiting";value.retryAfter=Date().addingTimeInterval(30) }
            else { value.state="failed" }
            value.warning=error.localizedDescription;try saveBackgroundArtifact(value)
        }
        return try backgroundTextStatus()
    }
}

extension LocalLibraryStore {
    public func stopBackgroundTextWork() { backgroundCancellation.cancel() }
    public func backgroundTextWarnings() throws -> [String] {
        try refreshBackgroundCatalog()
        var warnings:[String]=[]
        for key in backgroundOrder where warnings.count < 20 {
            guard let value=try backgroundArtifact(key) else { continue }
            let details=([value.warning]+value.pages.flatMap(\.warnings)).filter { !$0.isEmpty }
            if !details.isEmpty { warnings.append((backgroundSources[key]?.first?.name ?? "File")+": "+details.prefix(3).joined(separator:"; ")) }
        }
        return warnings
    }
}

public struct InlineNoteDraft:Codable,Sendable {
    public let documentID:UUID?
    public let libraryID:UUID?
    public let revision:UUID
    public let document:RichNoteDocument
    public let title:String?
    public init(documentID:UUID,libraryID:UUID?,revision:UUID,document:RichNoteDocument,title:String?=nil) { self.documentID=documentID;self.libraryID=libraryID;self.revision=revision;self.document=document;self.title=title }
}
extension LocalLibraryStore {
    private func inlineDraftURL(_ id:UUID) throws -> URL {
        let directory=try localStateRoot?.appendingPathComponent("inline-drafts") ?? safeURL("cache/inline-drafts")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        return try ProductionLibraryFiles.safe(id.uuidString+".json",under:directory)
    }
    public func inlineDraft(_ id:UUID) throws -> InlineNoteDraft? {
        try checkOpen();_ = try document(id)
        let url=try inlineDraftURL(id)
        guard FileManager.default.fileExists(atPath:url.path) else { return nil }
        let draft=try JSONDecoder().decode(InlineNoteDraft.self,from:Data(contentsOf:url))
        guard draft.documentID == id,draft.libraryID == libraryID else { throw LibraryStorageError.invalid("An older or mismatched local note draft is retained for recovery, but cannot safely be assigned to this note automatically.") }
        return draft
    }
    public func retainInlineDraft(_ id:UUID,draft:InlineNoteDraft) throws {
        try checkOpen();_ = try document(id)
        guard draft.documentID == id,draft.libraryID == libraryID else { throw LibraryError.staleRevision }
        guard draft.title?.count ?? 0 <= 200 else { throw LibraryError.invalidState }
        guard draft.document.enml.utf8.count <= 5_000_000 else { throw LibraryError.invalidState }
        _ = try SafeENMLRenderer.render(draft.document.enml)
        let data=try JSONEncoder().encode(draft)
        guard data.count <= 150_000_000 else { throw LibraryError.invalidState }
        let url=try inlineDraftURL(id)
        if FileManager.default.fileExists(atPath:url.path) {
            let previous=try Data(contentsOf:url)
            let old=try? JSONDecoder().decode(InlineNoteDraft.self,from:previous)
            if old?.documentID != id || old?.libraryID != libraryID {
                let retained=url.deletingLastPathComponent().appendingPathComponent("unverified-\(id)-\(UUID()).json")
                try previous.write(to:retained,options:.withoutOverwriting)
                guard try Data(contentsOf:retained) == previous else { throw LibraryError.integrityFailure }
            }
        }
        try data.write(to:url,options:.atomic)
    }
    public func removeInlineDraft(_ id:UUID) throws {
        let url=try inlineDraftURL(id)
        if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
    }
}
