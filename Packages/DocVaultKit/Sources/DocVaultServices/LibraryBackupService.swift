import Foundation
import DocVaultCore

public enum LibraryBackupService {
    private static let omitted:Set<String> = ["cache","capture","maintenance",".writer.lock",".DS_Store","publication-transfers"]
    static func files(in root:URL,requireCurrent:Bool) throws -> [URL] {
        var enumerationFailure: Error?
        guard let enumerator = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[],errorHandler:{ _,error in enumerationFailure = error; return false }) else { throw LibraryError.unsafePath }
        var result:[URL] = []
        for case let url as URL in enumerator {
            let relative = try ProductionLibraryFiles.relativePath(url,under:root), top = relative.split(separator:"/").first.map(String.init) ?? ""
            if omitted.contains(top) { enumerator.skipDescendants(); continue }
            _ = try ProductionLibraryFiles.safe(relative,under:root)
            let v = try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard v.isSymbolicLink != true else { throw LibraryError.unsafePath }
            if url.lastPathComponent.hasPrefix("."), url.pathExtension == "icloud" {
                let name = String(url.lastPathComponent.dropFirst().dropLast(7))
                try? FileManager.default.startDownloadingUbiquitousItem(at:url.deletingLastPathComponent().appendingPathComponent(name))
                if requireCurrent { throw LibraryStorageError.pending("A cloud placeholder remains: \(name). No complete backup was declared.") }; continue
            }
            if v.isDirectory == true { continue }
            if requireCurrent { try ProductionLibraryFiles.available(url,current:true) }
            else { try? ProductionLibraryFiles.available(url,current:false) }
            result.append(url)
        }
        if let enumerationFailure { throw enumerationFailure }
        return result.sorted { $0.path < $1.path }
    }
    static func inventory(_ root:URL) throws -> [LibraryBackupFile] {
        try files(in:root,requireCurrent:true).map { url in
            .init(path:try ProductionLibraryFiles.relativePath(url,under:root),sha256:try LocalLibraryStore.checksum(of:url),bytes:Int64(try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1))
        }
    }
    public static func create(source:URL,destination:URL,progress:@Sendable(String)->Void = { _ in }) throws -> URL {
        try create(source:source,destination:destination,progress:progress,availability:nil)
    }
    static func create(source:URL,destination:URL,progress:@Sendable(String)->Void = { _ in },availability:(any CaptureAvailabilityChecking)?) throws -> URL {
        let fm = FileManager.default, source = source.standardizedFileURL.resolvingSymlinksInPath(), destination = destination.standardizedFileURL.resolvingSymlinksInPath()
        guard try destination.resourceValues(forKeys:[.isDirectoryKey]).isDirectory == true,
              !destination.path.hasPrefix(source.path+"/"), destination != source,
              (try? destination.resourceValues(forKeys:[.isUbiquitousItemKey]).isUbiquitousItem) != true,
              !destination.path.contains("/Mobile Documents/"), !destination.path.contains("/Library/CloudStorage/") else { throw LibraryStorageError.invalid("Choose an independent local or mounted NAS backup folder outside the library and cloud-synchronized folders.") }
        progress("Checking required downloads, conflicts and source integrity…")
        let descriptor = try LibraryStorageService.descriptor(at:source)
        if let availability { for file in try files(in:source,requireCurrent:false) { if case .waiting(let message,_) = try availability.inspect(file) { try? availability.requestDownload(file); throw LibraryStorageError.pending(message) } } }
        let before = try inventory(source); try validatePortableLibrary(source,files:before)
        let id = UUID(), partial = destination.appendingPathComponent("DocVault-Backup-\(id).partial"), final = destination.appendingPathComponent("DocVault-Backup-\(id)")
        try fm.createDirectory(at:partial.appendingPathComponent("library"),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        for (index,file) in before.enumerated() {
            progress("Copying verified file \(index+1) of \(before.count)…")
            let from = try ProductionLibraryFiles.safe(file.path,under:source), to = try ProductionLibraryFiles.safe(file.path,under:partial.appendingPathComponent("library"))
            try fm.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
            var error:NSError?, failure:Error?
            NSFileCoordinator().coordinate(readingItemAt:from,options:.withoutChanges,error:&error) { coordinated in
                do { try ProductionLibraryFiles.available(coordinated,current:true); try fm.copyItem(at:coordinated,to:to); guard try LocalLibraryStore.checksum(of:to) == file.sha256 else { throw LibraryError.integrityFailure }; let handle = try FileHandle(forWritingTo:to); try handle.synchronize(); try handle.close() }
                catch { failure = error }
            }
            if let error { throw error }; if let failure { throw failure }
        }
        guard try inventory(source) == before else { throw LibraryStorageError.conflict("Library changed during backup. Partial files were retained; retry for a consistent version.") }
        let manifest = LibraryBackupManifest(id:id,libraryID:descriptor.id,files:before), encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to:partial.appendingPathComponent("backup.json"),options:.withoutOverwriting)
        try Data(ProductionLibraryFiles.hash(data).utf8).write(to:partial.appendingPathComponent("backup.sha256"),options:.withoutOverwriting)
        _ = try verify(partial)
        try fm.moveItem(at:partial,to:final); progress("Backup complete: \(before.count) files verified."); return final
    }
    @discardableResult public static func verify(_ backup:URL) throws -> LibraryBackupManifest {
        let manifestURL = try ProductionLibraryFiles.safe("backup.json",under:backup), hashURL = try ProductionLibraryFiles.safe("backup.sha256",under:backup)
        let data = try Data(contentsOf:manifestURL), expected = try String(contentsOf:hashURL,encoding:.utf8)
        guard ProductionLibraryFiles.hash(data) == expected else { throw LibraryError.integrityFailure }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(LibraryBackupManifest.self,from:data)
        guard manifest.schemaVersion == 1, Set(manifest.files.map(\.path)).count == manifest.files.count, manifest.files.contains(where:{ $0.path == "library.json" }) else { throw LibraryStorageError.invalid("Invalid backup manifest.") }
        let payload = try ProductionLibraryFiles.safe("library",under:backup)
        for file in manifest.files {
            let url = try ProductionLibraryFiles.safe(file.path,under:payload)
            guard try LocalLibraryStore.checksum(of:url) == file.sha256, Int64(try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1) == file.bytes else { throw LibraryError.integrityFailure }
        }
        guard try inventory(payload) == manifest.files else { throw LibraryStorageError.invalid("Backup contains missing or unexpected payload files.") }
        try validatePortableLibrary(payload,files:manifest.files)
        guard try LibraryStorageService.descriptor(at:payload).id == manifest.libraryID else { throw LibraryError.integrityFailure }
        return manifest
    }
    public static func restore(_ backup:URL,toNewLibrary target:URL,kind:LibraryStorageKind = .privateProduction,newIdentity:Bool = false) throws -> URL {
        let fm = FileManager.default, manifest = try verify(backup)
        guard kind.isProduction, !fm.fileExists(atPath:target.path), !target.standardizedFileURL.path.hasPrefix(backup.standardizedFileURL.path+"/") else { throw LibraryStorageError.invalid("Restore requires a new, separate library location; existing libraries are never overwritten.") }
        var ancestor = target.deletingLastPathComponent()
        while ancestor.path != "/" { if fm.fileExists(atPath:ancestor.appendingPathComponent("library.json").path) || fm.fileExists(atPath:ancestor.appendingPathComponent(".git").path) { throw LibraryError.unsafePath }; ancestor.deleteLastPathComponent() }
        let parent = target.deletingLastPathComponent(), staging = parent.appendingPathComponent(".DocVault-Restore-\(UUID()).partial")
        try fm.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        for file in manifest.files {
            let source = try ProductionLibraryFiles.safe(file.path,under:backup.appendingPathComponent("library")), destination = try ProductionLibraryFiles.safe(file.path,under:staging)
            try fm.createDirectory(at:destination.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:source,to:destination)
            guard try LocalLibraryStore.checksum(of:destination) == file.sha256 else { throw LibraryError.integrityFailure }
        }
        try validatePortableLibrary(staging,files:manifest.files)
        // Trash lifecycle protects the exact metadata revision. Do not normalize an
        // archived extraction flag inside a trashed record and invalidate its restore basis.
        var protectedTrash:Set<UUID>=[]
        for name in ["trash-state.json","local-trash-state.json"] {
            let url=staging.appendingPathComponent(name)
            if fm.fileExists(atPath:url.path) {
                let catalog=try JSONDecoder().decode(DocumentTrashCatalog.self,from:Data(contentsOf:url))
                protectedTrash.formUnion(catalog.entries.values.filter { $0.state != .active }.map(\.id))
            }
        }
        // Only this new restore namespace is changed; backup and active library remain byte-identical.
        for file in manifest.files where file.path.hasSuffix("/metadata.json") && (file.path.hasPrefix("documents/") || file.path.hasPrefix("staging/")) {
            let url = try ProductionLibraryFiles.safe(file.path,under:staging)
            var record = try MetadataCodec.decode(Data(contentsOf:url))
            guard !protectedTrash.contains(record.id) else { continue }
            guard record.status == .processing || record.extractionSummary?.status == .processing else { continue }
            if record.status == .processing { record.status = .readyForAnalysis }
            record.processingDeviceID = nil; record.extractionSummary = record.extractionSummary?.replacingStatus(.partial)
            record.reviewWarnings.append("Restored unfinished processing. Retained checkpoints require explicit reanalysis; no automatic OCR/AI was run.")
            record.recordRevision()
            let data = try MetadataCodec.encode(record), revision = LibraryRevisionCopy(id:UUID(),device:manifest.id,path:file.path,parent:file.sha256,sha256:ProductionLibraryFiles.hash(data),data:data)
            try fm.createDirectory(at:staging.appendingPathComponent("revisions"),withIntermediateDirectories:true)
            try JSONEncoder().encode(revision).write(to:staging.appendingPathComponent("revisions/\(revision.id).json"),options:.withoutOverwriting)
            try data.write(to:url,options:.atomic)
        }
        let old = try LibraryStorageService.descriptor(at:staging)
        let descriptor = LibraryDescriptor(schemaVersion:max(4,old.schemaVersion),id:newIdentity ? UUID() : old.id,notebooks:old.notebooks,kind:kind)
        try JSONEncoder().encode(descriptor).write(to:staging.appendingPathComponent("library.json"),options:.atomic)
        if newIdentity {
            for name in ["trash-state.json","local-trash-state.json"] {
                let url=staging.appendingPathComponent(name)
                if fm.fileExists(atPath:url.path) {
                    let oldCatalog=try JSONDecoder().decode(DocumentTrashCatalog.self,from:Data(contentsOf:url))
                    var migrated=DocumentTrashCatalog(libraryID:descriptor.id); migrated.revision=oldCatalog.revision; migrated.entries=oldCatalog.entries
                    try JSONEncoder().encode(migrated).write(to:url,options:.atomic)
                }
            }
        }
        // Restored packages keep document IDs/history; only an explicitly requested transfer gets a new library identity.
        try fm.moveItem(at:staging,to:target); return target
    }
    static func validatePortableLibrary(_ root:URL,files:[LibraryBackupFile]) throws {
        let byPath = Dictionary(uniqueKeysWithValues:files.map { ($0.path,$0) })
        let descriptor = try LibraryStorageService.descriptor(at:root)
        if descriptor.schemaVersion >= 6 {
            let trash = try JSONDecoder().decode(DocumentTrashCatalog.self,from:Data(contentsOf:ProductionLibraryFiles.safe("trash-state.json",under:root)))
            try trash.validate(for:descriptor.id)
        }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        guard byPath["notebooks.json"] != nil, byPath["tags.json"] != nil else { throw LibraryStorageError.invalid("Required notebook/tag catalogs are missing; open the source library before making a new backup.") }
        try decoder.decode(NotebookCatalog.self,from:Data(contentsOf:ProductionLibraryFiles.safe("notebooks.json",under:root))).validate()
        try decoder.decode(TagCatalog.self,from:Data(contentsOf:ProductionLibraryFiles.safe("tags.json",under:root))).validate()
        for file in files where file.path.hasSuffix("/metadata.json") && (file.path.hasPrefix("documents/") || file.path.hasPrefix("staging/") || file.path.hasPrefix("transactions/")) {
            let record = try MetadataCodec.decode(Data(contentsOf:ProductionLibraryFiles.safe(file.path,under:root)))
            let prefix = String(file.path.dropLast("metadata.json".count))
            if record.publication != nil { try DocumentPublication.verify(record,folder:ProductionLibraryFiles.safe(String(prefix.dropLast()),under:root),libraryID:LibraryStorageService.descriptor(at:root).id) }
            guard (file.path.hasPrefix("transactions/") || file.path.split(separator:"/").dropFirst().first.map(String.init) == record.id.uuidString),
                  let original = byPath[prefix+record.storedFilePath], original.sha256 == record.sha256, original.bytes == record.fileSize else { throw LibraryError.integrityFailure }
            if let path = record.extractedTextPath { guard byPath[prefix+path]?.sha256 == record.extractedTextSHA256 else { throw LibraryError.integrityFailure } }
            if let path = record.analysisPath {
                guard byPath[prefix+path]?.sha256 == record.analysisSHA256 else { throw LibraryError.integrityFailure }
                let run = try decoder.decode(AnalysisRun.self,from:Data(contentsOf:ProductionLibraryFiles.safe(prefix+path,under:root)))
                guard run.documentID == record.id, run.sourceSHA256 == record.sha256, byPath[prefix+run.extractionArtifact]?.sha256 == run.extractionSHA256 else { throw LibraryError.integrityFailure }
            }
            if let note = record.note { guard byPath[prefix+note.path]?.sha256 == note.sha256 else { throw LibraryError.integrityFailure } }
            for source in record.preparation?.sources ?? [] { guard byPath[prefix+source.archivePath]?.sha256 == source.sha256 else { throw LibraryError.integrityFailure } }
            if let migration = record.migration {
                guard byPath[migration.archivePath]?.sha256 == migration.exportSHA256 else { throw LibraryError.integrityFailure }
                for source in migration.files + migration.resources.compactMap(\.file) { guard byPath[prefix+source.path]?.sha256 == source.sha256 else { throw LibraryError.integrityFailure } }
            }
        }
    }
}
public enum LibraryStorageService {
    public static func descriptor(at root:URL) throws -> LibraryDescriptor { try descriptorSnapshot(at:root).descriptor }
    static func descriptorSnapshot(at root:URL) throws -> (descriptor:LibraryDescriptor,data:Data) {
        let url = try ProductionLibraryFiles.safe("library.json",under:root)
        guard FileManager.default.fileExists(atPath:url.path) else {
            try? FileManager.default.startDownloadingUbiquitousItem(at:url)
            throw LibraryStorageError.pending("Library marker is missing or not downloaded. Select an existing DocVault library or retry synchronization.")
        }
        let data=try ProductionLibraryFiles.coordinatedRead(url)
        let descriptor = try JSONDecoder().decode(LibraryDescriptor.self,from:data)
        guard ([1,2,3].contains(descriptor.schemaVersion) && descriptor.purpose == "local-test-library") || ([4,5,6].contains(descriptor.schemaVersion) && descriptor.purpose == "production-library" && descriptor.kind?.isProduction == true) else { throw LibraryError.unsupportedLibrary }
        return (descriptor,data)
    }
    public static func create(at root:URL,kind:LibraryStorageKind) throws {
        guard kind.isProduction, root.isFileURL, root.path != "/", (try? root.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true else { throw LibraryError.unsafePath }
        let fm = FileManager.default
        if fm.fileExists(atPath:root.path) { guard try fm.contentsOfDirectory(atPath:root.path).isEmpty else { throw LibraryStorageError.invalid("Create requires an empty folder. Existing content is never adopted or overwritten.") } }
        var ancestor = root.deletingLastPathComponent()
        while ancestor.path != "/" { if fm.fileExists(atPath:ancestor.appendingPathComponent(".git").path) || fm.fileExists(atPath:ancestor.appendingPathComponent("library.json").path) { throw LibraryError.unsafePath }; ancestor.deleteLastPathComponent() }
        try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(NotebookCatalog()).write(to:root.appendingPathComponent("notebooks.json"),options:.withoutOverwriting)
        try encoder.encode(TagCatalog()).write(to:root.appendingPathComponent("tags.json"),options:.withoutOverwriting)
        for name in ["documents","staging","transactions"] { try fm.createDirectory(at:root.appendingPathComponent(name),withIntermediateDirectories:false) }
        try encoder.encode(LibraryDescriptor(kind:kind)).write(to:root.appendingPathComponent("library.json"),options:.withoutOverwriting)
    }
}
