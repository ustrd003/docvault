import Foundation
import CryptoKit
import Darwin
import DocVaultCore

struct LibraryRevisionCopy: Codable {
    var schemaVersion = 1
    let id:UUID, device:UUID, path:String, parent:String, sha256:String, data:Data
}
/// Synchronous file-coordination callbacks; each instance is confined to one library actor/operation.
final class ProductionLibraryFiles {
    let root:URL, localState:URL
    private let device:UUID
    var deviceIdentifier:UUID { device }
    private var known:[String:String] = [:]
    var failNextPublication = false
    private var observed:[String:String]=[:]
    func hasExternalMetadataChanges() throws -> Bool {
        for url in try metadataFiles() {
            let path=try relative(url), stamp=try Self.signature(url)
            if observed[path] == stamp { continue }
            let data=try Self.coordinatedRead(url)
            if known[path] != Self.hash(data) { return true }
            observed[path]=stamp
        }
        return false
    }
    static func signature(_ url:URL) throws -> String {
        var fresh=url; fresh.removeAllCachedResourceValues()
        let a=try fresh.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey,.fileResourceIdentifierKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemIsDownloadingKey,.ubiquitousItemHasUnresolvedConflictsKey])
        guard a.isSymbolicLink != true else { throw LibraryError.unsafePath }
        return "\(a.contentModificationDate?.timeIntervalSince1970 ?? 0):\(a.fileSize ?? -1):\(String(describing:a.fileResourceIdentifier)):\(String(describing:a.ubiquitousItemDownloadingStatus)):\(a.ubiquitousItemIsDownloading ?? false):\(a.ubiquitousItemHasUnresolvedConflicts ?? false)"
    }
    func adoptCatalogBaselines() throws {
        for path in ["library.json","notebooks.json","tags.json","trash-state.json","tag-operation.json"] {
            let url=try Self.safe(path,under:root)
            if FileManager.default.fileExists(atPath:url.path) { let data=try Self.coordinatedRead(url); known[path]=Self.hash(data); observed[path]=try Self.signature(url) }
        }
    }
    func prime(_ path:String,hash:String,stamp:String,adopt:Bool = false) { if adopt || known[path] == nil { known[path]=hash; observed[path]=stamp } }
    private var journalCache:[String:LibraryRevisionCopy] = [:]
    init(root:URL,localState:URL) throws {
        self.root = root; self.localState = localState
        guard !Self.canonicalPath(localState).hasPrefix(Self.canonicalPath(root)+"/"), Self.canonicalPath(localState) != Self.canonicalPath(root) else { throw LibraryStorageError.invalid("Device state must remain outside the shared library.") }
        try FileManager.default.createDirectory(at:localState,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let marker = localState.appendingPathComponent("device.json")
        if FileManager.default.fileExists(atPath:marker.path) { device = try JSONDecoder().decode(UUID.self,from:Data(contentsOf:marker)) }
        else { let id = UUID(); try JSONEncoder().encode(id).write(to:marker,options:.withoutOverwriting); device = id }
    }
    static func canonicalPath(_ url:URL) -> String {
        var existing = url.standardizedFileURL, tail:[String] = []
        while true {
            if let pointer = realpath(existing.path,nil) {
                let path = String(cString:pointer); free(pointer)
                return tail.reduce(path) { ($0 as NSString).appendingPathComponent($1) }
            }
            if existing.path == "/" { return url.standardizedFileURL.path }
            tail.insert(existing.lastPathComponent,at:0); existing.deleteLastPathComponent()
        }
    }
    static func relativePath(_ url:URL,under root:URL) throws -> String {
        let base = canonicalPath(root), path = canonicalPath(url)
        guard path.hasPrefix(base+"/") else { throw LibraryError.unsafePath }
        return String(path.dropFirst(base.count+1))
    }
    static func safe(_ relative:String,under root:URL) throws -> URL {
        let parts = relative.split(separator:"/",omittingEmptySubsequences:false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains(":") && !$0.contains("\0") }) else { throw LibraryError.unsafePath }
        var url = root
        for part in parts { url.appendPathComponent(String(part)); if (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == true { throw LibraryError.unsafePath } }
        return url
    }
    static func hash(_ data:Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }
    static func available(_ url:URL,current:Bool) throws {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys:[.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemIsDownloadingKey,.ubiquitousItemIsUploadingKey,.ubiquitousItemHasUnresolvedConflictsKey])
        if values.ubiquitousItemHasUnresolvedConflicts == true || !(NSFileVersion.unresolvedConflictVersionsOfItem(at:url) ?? []).isEmpty { throw LibraryStorageError.conflict(url.lastPathComponent) }
        if values.isUbiquitousItem == true {
            let local = values.ubiquitousItemDownloadingStatus == .current || (!current && values.ubiquitousItemDownloadingStatus == .downloaded)
            guard local, values.ubiquitousItemIsDownloading != true else {
                try? FileManager.default.startDownloadingUbiquitousItem(at:url)
                throw LibraryStorageError.pending("\(url.lastPathComponent) is not yet a complete \(current ? "current" : "downloaded") local file. Retry when iCloud is available.")
            }
        }
    }
    static func coordinatedRead(_ url:URL) throws -> Data {
        try available(url,current:false)
        var coordination:NSError?, result:Result<Data,Error>?
        NSFileCoordinator().coordinate(readingItemAt:url,options:.withoutChanges,error:&coordination) { coordinated in result = Result { try Data(contentsOf:coordinated) } }
        if let coordination { throw coordination }; guard let result else { throw LibraryError.invalidState }; return try result.get()
    }
    func read(_ url:URL) throws -> Data {
        if url.lastPathComponent == "checkpoint.json" {
            try CheckpointConflictRecovery.recoverIfNeeded(root:root,checkpoint:url,recoveryDirectory:localState.appendingPathComponent("checkpoint-recovery"))
        }
        let data = try Self.coordinatedRead(url), path = try relative(url)
        if known[path] == nil { known[path] = Self.hash(data) }; observed[path]=try Self.signature(url); return data
    }
    func seed() throws {
        known = [:]
        for url in try metadataFiles() { _ = try? read(url) }
    }
    private func relative(_ url:URL) throws -> String { try Self.relativePath(url,under:root) }
    private func metadataFiles() throws -> [URL] {
        var result:[URL]=[]
        for name in ["library.json","notebooks.json","tags.json","tag-operation.json","trash-state.json"] {
            let url=try Self.safe(name,under:root)
            if FileManager.default.fileExists(atPath:url.path) { result.append(url) }
        }
        let documents=try Self.safe("documents",under:root)
        for url in try FileManager.default.contentsOfDirectory(at:documents,includingPropertiesForKeys:[.isSymbolicLinkKey],options:.skipsHiddenFiles) where UUID(uuidString:url.lastPathComponent) != nil {
            guard try url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw LibraryError.unsafePath }
            result.append(url.appendingPathComponent("metadata.json"))
        }
        return result
    }
    func fingerprint() throws -> String {
        // Revisions/catalogs/document metadata, never recursive ENEX/assets/backup walks.
        let urls=try metadataFiles()+journalFiles()
        var parts:[String]=[]
        for url in urls.sorted(by:{ $0.path < $1.path }) {
            do { parts.append(try relative(url)+":"+Self.signature(url)) }
            catch { try? FileManager.default.startDownloadingUbiquitousItem(at:url); parts.append(url.lastPathComponent+":pending") }
        }
        return Self.hash(Data(parts.joined(separator:"\n").utf8))
    }
    private static let receiptKeys:Set<URLResourceKey> = [.contentModificationDateKey,.fileSizeKey,.fileResourceIdentifierKey,.generationIdentifierKey,.isRegularFileKey,.isSymbolicLinkKey,.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemIsDownloadingKey,.ubiquitousItemHasUnresolvedConflictsKey]
    private var receiptStamps:[String:String]=[:]
    private(set) var receiptValidations=0
    private func receiptStamp(_ url:URL) throws -> String {
        // These URLs are freshly enumerated with prefetched resource values on
        // every scan. Never reuse a directory listing across publications.
        let v=try url.resourceValues(forKeys:Self.receiptKeys)
        guard v.isSymbolicLink != true,v.isRegularFile == true else { throw LibraryError.unsafePath }
        if v.ubiquitousItemHasUnresolvedConflicts == true { throw LibraryStorageError.conflict(url.lastPathComponent) }
        if v.isUbiquitousItem == true {
            guard v.ubiquitousItemIsDownloading != true,v.ubiquitousItemDownloadingStatus == .current || v.ubiquitousItemDownloadingStatus == .downloaded else { throw LibraryStorageError.pending("Revision receipt is not downloaded; nothing overwritten.") }
        }
        guard let date=v.contentModificationDate,let size=v.fileSize,let identity=v.fileResourceIdentifier else { throw LibraryError.integrityFailure }
        return "\(date.timeIntervalSince1970):\(size):\(identity):\(String(describing:v.generationIdentifier)):\(String(describing:v.ubiquitousItemDownloadingStatus))"
    }
    private func journalFiles() throws -> [URL] {
        let folder = root.appendingPathComponent("revisions")
        guard FileManager.default.fileExists(atPath:folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:Array(Self.receiptKeys)).filter { $0.pathExtension == "json" }
    }
    func checkConflicts() throws {
        var heads:[String:String] = [:]
        for url in try journalFiles() {
            let stamp=try receiptStamp(url)
            let entry:LibraryRevisionCopy
            if receiptStamps[url.lastPathComponent] == stamp,let cached=journalCache[url.lastPathComponent] { entry=cached }
            else {
                // Immutable receipts are fully revalidated on first sight or any
                // metadata/generation/download change, including OS conflict checks.
                entry = try JSONDecoder().decode(LibraryRevisionCopy.self,from:Self.coordinatedRead(url))
                receiptValidations += 1
                guard entry.schemaVersion == 1,Self.hash(entry.data) == entry.sha256,UUID(uuidString:url.deletingPathExtension().lastPathComponent) == entry.id else { throw LibraryError.integrityFailure }
                if let previous=journalCache[url.lastPathComponent],previous.sha256 != entry.sha256 { throw LibraryStorageError.conflict("An immutable revision receipt changed; both states require review.") }
                _ = try Self.safe(entry.path,under:root); journalCache[url.lastPathComponent] = entry
                receiptStamps[url.lastPathComponent]=stamp
            }
            // Operational plan lifecycles may legitimately delete/recreate this one path.
            // Its snapshots stay retained; authoritative document/catalog branches are checked normally.
            if entry.path == "tag-operation.json" { continue }
            let identity = try revisionIdentity(path:entry.path,data:entry.data)
            let parent = identity+":"+entry.parent
            if let prior = heads[parent], prior != entry.sha256 { throw LibraryStorageError.conflict("Divergent revisions for \(identity). Both versions remain in revisions; resolve with verified copies before further editing.") }
            heads[parent] = entry.sha256
        }
    }
    /// Migration work paths are reused after publication/purge. Their record UUID, not
    /// the ordinal staging path, identifies the metadata revision stream. Legacy receipts
    /// stay byte-for-byte retained; malformed bindings and same-document branches fail closed.
    private func revisionIdentity(path:String,data:Data) throws -> String {
        let parts=path.split(separator:"/").map(String.init)
        let legacy=parts.count == 5 && parts[0] == "migrations" && parts[2] == "work" && parts[4] == "metadata.json"
        let session=parts.count == 7 && parts[0] == "migrations" && parts[2] == "sessions" && UUID(uuidString:parts[3]) != nil && parts[4] == "work" && parts[6] == "metadata.json"
        guard legacy || session else { return path }
        let record=try MetadataCodec.decode(data)
        guard parts[1].range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil,
              let ordinal=Int(parts[parts.count-2]), ordinal > 0, String(ordinal) == parts[parts.count-2],
              record.status == .approved, record.sourceFormat == "enml", record.storedFilePath == "content.enml",
              let migration=record.migration, migration.schemaVersion == 1, migration.exportSHA256 == parts[1], migration.noteOrdinal == ordinal,
              migration.archivePath == "migrations/\(parts[1])/source.enex",
              migration.files.contains(where:{ $0.path == "content.enml" && $0.sha256 == record.sha256 && $0.bytes == record.fileSize }),
              migration.files.contains(where:{ $0.path == "source-note.xml" && $0.sha256 == migration.fingerprint }) else { throw LibraryError.integrityFailure }
        return "documents/\(record.id)/metadata.json"
    }
    func didPublishMigrationWork(from source:URL,to destination:URL) throws {
        let sourcePath=try relative(source), data=try Self.coordinatedRead(destination)
        let identity=try revisionIdentity(path:sourcePath,data:data)
        guard identity == (try relative(destination)), !FileManager.default.fileExists(atPath:source.path), known[sourcePath] == Self.hash(data) else { throw LibraryError.integrityFailure }
        // Only retire our verified moved working-file baseline, never authoritative baselines.
        known[sourcePath]=nil; known[identity]=Self.hash(data)
    }
    func remove(_ url:URL) throws {
        try checkConflicts()
        let path = try relative(url), expected = known[path] ?? "missing"
        var coordination:NSError?, failure:Error?
        NSFileCoordinator().coordinate(writingItemAt:url,options:.forDeleting,error:&coordination) { target in
            do {
                let exists = FileManager.default.fileExists(atPath:target.path)
                if exists { try Self.available(target,current:true) }
                let actual = exists ? Self.hash(try Data(contentsOf:target)) : "missing"
                guard actual == expected else { throw LibraryStorageError.conflict("A newer operation plan was retained; deletion refused.") }
                if exists { try FileManager.default.removeItem(at:target) }; known[path] = nil
            } catch { failure = error }
        }
        if let coordination { throw coordination }; if let failure { throw failure }
    }
    func write(_ data:Data,to url:URL,logicalPath:String? = nil) throws {
        if url.lastPathComponent == "checkpoint.json" {
            try CheckpointConflictRecovery.recoverIfNeeded(root:root,checkpoint:url,recoveryDirectory:localState.appendingPathComponent("checkpoint-recovery"))
        }
        try checkConflicts()
        let path = try relative(url), expected = known[path] ?? "missing", hash = Self.hash(data)
        var coordination:NSError?, failure:Error?
        NSFileCoordinator().coordinate(writingItemAt:url,options:.forReplacing,error:&coordination) { target in
            do {
                let exists = FileManager.default.fileExists(atPath:target.path)
                if exists { try Self.available(target,current:true) }
                let actual = exists ? try Self.hash(Data(contentsOf:target)) : "missing"
                guard actual == expected else {
                    let retained = localState.appendingPathComponent("conflicts",isDirectory:true)
                    try FileManager.default.createDirectory(at:retained,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                    try data.write(to:retained.appendingPathComponent("\(UUID()).json"),options:.withoutOverwriting)
                    throw LibraryStorageError.conflict("\(path) changed since it was loaded. Your attempted revision is retained in this Mac’s private conflict folder.")
                }
                if actual == hash { return }
                let identity:String
                if let logicalPath { identity=logicalPath } else { identity=try revisionIdentity(path:path,data:data) }
                let revision = LibraryRevisionCopy(id:UUID(),device:device,path:identity,parent:logicalPath.map { known[$0] ?? "missing" } ?? actual,sha256:hash,data:data)
                let folder = try Self.safe("revisions",under:root)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                let receipt = folder.appendingPathComponent("\(revision.id).json")
                try JSONEncoder().encode(revision).write(to:receipt,options:.withoutOverwriting)
                do {
                    if failNextPublication { failNextPublication = false; throw CocoaError(.fileWriteNoPermission) }
                    try data.write(to:target,options:.atomic)
                } catch {
                    // A rejected write is not a committed branch. Retain its receipt privately,
                    // then withdraw only our own unpublished proposal while coordination is held.
                    let current = FileManager.default.fileExists(atPath:target.path) ? try Self.hash(Data(contentsOf:target)) : "missing"
                    if current == actual {
                        let rejected = localState.appendingPathComponent("failed-publications")
                        try FileManager.default.createDirectory(at:rejected,withIntermediateDirectories:true)
                        try FileManager.default.copyItem(at:receipt,to:rejected.appendingPathComponent(receipt.lastPathComponent))
                        try FileManager.default.removeItem(at:receipt)
                    }
                    throw error
                }
                let handle = try FileHandle(forWritingTo:target); try handle.synchronize(); try handle.close()
                known[path] = hash
            } catch { failure = error }
        }
        if let coordination { throw coordination }; if let failure { throw failure }
    }
}

extension ProductionLibraryFiles {
    func verifyTrashHead(_ current:DocumentTrashCatalog) throws {
        for url in try journalFiles() {
            let receipt:LibraryRevisionCopy
            if let cached=journalCache[url.lastPathComponent] { receipt=cached }
            else { receipt=try JSONDecoder().decode(LibraryRevisionCopy.self,from:Self.coordinatedRead(url)); journalCache[url.lastPathComponent]=receipt }
            guard receipt.path == "trash-state.json" else { continue }
            guard Self.hash(receipt.data) == receipt.sha256 else { throw LibraryError.integrityFailure }
            let historical=try JSONDecoder().decode(DocumentTrashCatalog.self,from:receipt.data)
            try historical.validate(for:current.libraryID)
            guard historical.accepts(current) else { throw LibraryStorageError.conflict("Trash state is older than retained revision evidence. Stale document resurrection was blocked.") }
        }
    }
}
