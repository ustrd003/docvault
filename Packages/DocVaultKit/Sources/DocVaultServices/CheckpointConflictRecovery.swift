import Foundation
import CryptoKit

/// Resolves only OS-retained ancestors of an unchanged, receipt-verified checkpoint.
/// No document bytes, checkpoint bytes or revision receipts are rewritten/deleted.
public enum CheckpointConflictRecovery {
    public enum RecoveryError: Error { case unsafePath, unverifiedHistory, changedDuringRecovery }
    struct Receipt: Codable { var schemaVersion:Int; var id:UUID; var device:UUID; var path:String; var parent:String; var sha256:String; var data:Data }
    struct Header: Decodable, Equatable {
        var schemaVersion:Int; var libraryID:UUID; var exportSHA256:String; var sessionID:UUID?; var revision:Int; var parsed:Bool
        func sameImport(_ other:Self)->Bool { schemaVersion == 1 && other.schemaVersion == 1 && libraryID == other.libraryID && exportSHA256 == other.exportSHA256 && sessionID == other.sessionID && parsed && other.parsed }
    }
    private static func localData(_ url:URL,allowConflicts:Bool = false) throws -> Data {
        let values=try url.resourceValues(forKeys:[.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemIsDownloadingKey,.ubiquitousItemHasUnresolvedConflictsKey,.isSymbolicLinkKey])
        guard values.isSymbolicLink != true else { throw RecoveryError.unsafePath }
        if values.isUbiquitousItem == true {
            guard values.ubiquitousItemIsDownloading != true,
                  values.ubiquitousItemDownloadingStatus == .current || values.ubiquitousItemDownloadingStatus == .downloaded else { throw RecoveryError.unverifiedHistory }
        }
        if !allowConflicts, values.ubiquitousItemHasUnresolvedConflicts == true || !(NSFileVersion.unresolvedConflictVersionsOfItem(at:url) ?? []).isEmpty { throw RecoveryError.unverifiedHistory }
        return try Data(contentsOf:url)
    }
    static func hash(_ data:Data)->String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }
    /// Pure proof seam: rejects missing links, altered receipts and any competing branch.
    static func prove(current:Data,older:[Data],path:String,receipts:[Receipt]) throws {
        let decoder=JSONDecoder(), head=try decoder.decode(Header.self,from:current)
        let parts=path.split(separator:"/").map(String.init)
        guard parts.count == 3 || parts.count == 5, parts[0] == "migrations", parts[1] == head.exportSHA256,
              (parts.count == 3 ? head.sessionID == nil : (parts[2] == "sessions" && UUID(uuidString:parts[3]) == head.sessionID)) else { throw RecoveryError.unverifiedHistory }
        let relevant=receipts.filter { $0.path == path }
        var byHash:[String:Receipt]=[:], children:[String:String]=[:]
        for receipt in relevant {
            guard receipt.schemaVersion == 1, hash(receipt.data) == receipt.sha256 else { throw RecoveryError.unverifiedHistory }
            let header=try decoder.decode(Header.self,from:receipt.data)
            guard head.sameImport(header) else { throw RecoveryError.unverifiedHistory }
            if let prior=children[receipt.parent],prior != receipt.sha256 { throw RecoveryError.unverifiedHistory }
            children[receipt.parent]=receipt.sha256; byHash[receipt.sha256]=receipt
        }
        guard byHash[hash(current)] != nil else { throw RecoveryError.unverifiedHistory }
        // Never resolve while a newer recorded publication exists beyond the visible head.
        guard children[hash(current)] == nil else { throw RecoveryError.unverifiedHistory }
        for old in older {
            let header=try decoder.decode(Header.self,from:old), target=hash(old)
            guard head.sameImport(header), header.revision <= head.revision, byHash[target] != nil else { throw RecoveryError.unverifiedHistory }
            var cursor=hash(current), seen=Set<String>()
            while cursor != target {
                guard seen.insert(cursor).inserted,let receipt=byHash[cursor] else { throw RecoveryError.unverifiedHistory }
                cursor=receipt.parent
            }
        }
    }
    @discardableResult public static func recoverIfNeeded(root:URL,checkpoint:URL,recoveryDirectory:URL) throws -> Int {
        let base=root.standardizedFileURL.path+"/", target=checkpoint.standardizedFileURL
        let recoveryPath=recoveryDirectory.resolvingSymlinksInPath().path, rootPath=root.resolvingSymlinksInPath().path
        guard recoveryPath != rootPath, !recoveryPath.hasPrefix(rootPath+"/") else { throw RecoveryError.unsafePath }
        guard target.path.hasPrefix(base) else { throw RecoveryError.unsafePath }
        let path=String(target.path.dropFirst(base.count))
        guard path.range(of:"^migrations/[a-f0-9]{64}(/sessions/[A-Fa-f0-9-]{36})?/checkpoint\\.json$",options:.regularExpression) != nil,
              !recoveryDirectory.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path+"/") else { throw RecoveryError.unsafePath }
        // First publication has no OS version to recover. Do not require the
        // checkpoint to exist before the coordinated writer creates it.
        guard FileManager.default.fileExists(atPath:target.path) else { return 0 }
        var component=root
        for part in path.split(separator:"/") {
            component.appendPathComponent(String(part))
            guard try component.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw RecoveryError.unsafePath }
        }
        let initial=NSFileVersion.unresolvedConflictVersionsOfItem(at:target) ?? []
        guard !initial.isEmpty else { return 0 }
        var coordination:NSError?, failure:Error?, resolved=0
        NSFileCoordinator().coordinate(writingItemAt:target,options:.forMerging,error:&coordination) { url in
            do {
                let versions=NSFileVersion.unresolvedConflictVersionsOfItem(at:url) ?? []
                guard !versions.isEmpty else { return }
                let current=try localData(url,allowConflicts:true), old=try versions.map { try localData($0.url,allowConflicts:true) }
                let header=try JSONDecoder().decode(Header.self,from:current)
                let manifest=try JSONSerialization.jsonObject(with:localData(root.appendingPathComponent("library.json"))) as? [String:Any]
                guard (manifest?["id"] as? String).flatMap(UUID.init(uuidString:)) == header.libraryID else { throw RecoveryError.unverifiedHistory }
                let folder=root.appendingPathComponent("revisions")
                guard try folder.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw RecoveryError.unsafePath }
                let decoder=JSONDecoder()
                var receipts:[Receipt]=[]
                for file in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isSymbolicLinkKey]) where file.pathExtension == "json" {
                    guard try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw RecoveryError.unsafePath }
                    let receipt=try decoder.decode(Receipt.self,from:localData(file))
                    if receipt.path == path { receipts.append(receipt) }
                }
                try prove(current:current,older:old,path:path,receipts:receipts)
                let recovery=recoveryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:recovery,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                var copies=["current.json":current,"receipts.json":try JSONEncoder().encode(receipts)]
                for (i,data) in old.enumerated() { copies["older-\(i).json"]=data }
                for (name,data) in copies {
                    let file=recovery.appendingPathComponent(name)
                    try data.write(to:file,options:.withoutOverwriting)
                    let handle=try FileHandle(forWritingTo:file); try handle.synchronize(); try handle.close()
                    guard try Data(contentsOf:file) == data else { throw RecoveryError.unverifiedHistory }
                }
                guard try Data(contentsOf:url) == current,
                      versions.count == (NSFileVersion.unresolvedConflictVersionsOfItem(at:url) ?? []).count else { throw RecoveryError.changedDuringRecovery }
                for (i,version) in versions.enumerated() {
                    guard try Data(contentsOf:version.url) == old[i] else { throw RecoveryError.changedDuringRecovery }
                }
                for version in versions { version.isResolved=true; resolved += 1 }
            } catch { failure=error }
        }
        if let coordination { throw coordination }; if let failure { throw failure }
        return resolved
    }
}
