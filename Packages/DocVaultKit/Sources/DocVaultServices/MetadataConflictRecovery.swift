import Foundation
import DocVaultCore

public struct MetadataConflictRecoveryPlan: Sendable {
    public let documentID: UUID
    public let currentSHA256: String
    public let conflictSHA256: [String]
    let path: String
}

extension ProductionLibraryFiles {
    /// Pure proof: every conflict must be an exact, strictly older ancestor of the current
    /// metadata in one verified, unbranched receipt chain. Any uncertainty refuses recovery.
    static func proveAncestors(current:Data, conflicts:[Data], receipts:[LibraryRevisionCopy], path:String, documentID:UUID) throws {
        guard !conflicts.isEmpty else { throw LibraryStorageError.invalid("No unresolved metadata versions were found.") }
        let currentHash = hash(current)
        var byHash:[String:LibraryRevisionCopy] = [:], children:[String:String] = [:]
        for receipt in receipts where receipt.path == path {
            guard receipt.schemaVersion == 1, hash(receipt.data) == receipt.sha256 else { throw LibraryError.integrityFailure }
            let record = try MetadataCodec.decode(receipt.data)
            guard record.id == documentID else { throw LibraryError.integrityFailure }
            if let child = children[receipt.parent], child != receipt.sha256 { throw LibraryStorageError.conflict("Competing receipt revisions require manual review; no versions were resolved.") }
            children[receipt.parent] = receipt.sha256
            if let existing = byHash[receipt.sha256], existing.parent != receipt.parent { throw LibraryError.integrityFailure }
            byHash[receipt.sha256] = receipt
        }
        guard let head = byHash[currentHash], head.data == current else { throw LibraryStorageError.conflict("Current metadata has no matching verified receipt.") }
        var ancestors:Set<String> = [], visited:Set<String> = [currentHash], child = head
        while child.parent != "missing" {
            guard let parent = byHash[child.parent], visited.insert(parent.sha256).inserted else { throw LibraryStorageError.conflict("Incomplete or circular revision history; no versions were resolved.") }
            let c = try MetadataCodec.decode(child.data), p = try MetadataCodec.decode(parent.data)
            guard c.revision.parentID == p.revision.id, c.revision.number == p.revision.number + 1 else { throw LibraryStorageError.conflict("Revision identities do not establish ancestry.") }
            ancestors.insert(parent.sha256); child = parent
        }
        for conflict in conflicts {
            guard ancestors.contains(hash(conflict)), try MetadataCodec.decode(conflict).id == documentID else { throw LibraryStorageError.conflict("An unresolved version is not a proven older ancestor. Genuine or unknown conflicts are preserved.") }
        }
    }
    private func recoverySnapshot(documentID:UUID,path:String) throws -> (Data,[NSFileVersion],[Data]) {
        let url = try Self.safe(path,under:root)
        let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at:url) ?? []
        guard versions.allSatisfy(\.hasLocalContents) else { throw LibraryStorageError.pending("Conflict versions must be downloaded before review.") }
        let current = try Data(contentsOf:url), conflicts = try versions.map { try Data(contentsOf:$0.url) }
        let receipts = try FileManager.default.contentsOfDirectory(at:root.appendingPathComponent("revisions"),includingPropertiesForKeys:nil).filter { $0.pathExtension == "json" }.map { try JSONDecoder().decode(LibraryRevisionCopy.self,from:Self.coordinatedRead($0)) }
        try Self.proveAncestors(current:current,conflicts:conflicts,receipts:receipts,path:path,documentID:documentID)
        return (current,versions,conflicts)
    }
    func reviewMetadataConflict(_ id:UUID) throws -> MetadataConflictRecoveryPlan {
        let candidates = ["staging/\(id)/metadata.json","documents/\(id)/metadata.json"].filter { (try? Self.safe($0,under:root)).map { FileManager.default.fileExists(atPath:$0.path) } ?? false }
        guard candidates.count == 1, let path = candidates.first else { throw LibraryStorageError.invalid("Enter the complete document UUID. Exactly one metadata location is required; no files were changed.") }
        let (current,_,conflicts) = try recoverySnapshot(documentID:id,path:path)
        return .init(documentID:id,currentSHA256:Self.hash(current),conflictSHA256:conflicts.map(Self.hash).sorted(),path:path)
    }
    /// Only called by an explicitly confirmed user action. Does not replace metadata,
    /// delete versions, modify originals, select a competing branch, or run AI.
    func resolveMetadataAncestors(_ plan:MetadataConflictRecoveryPlan) throws {
        let url = try Self.safe(plan.path,under:root)
        var coordination:NSError?, failure:Error?
        NSFileCoordinator().coordinate(writingItemAt:url,options:.forMerging,error:&coordination) { _ in
            do {
                let (current,versions,conflicts) = try recoverySnapshot(documentID:plan.documentID,path:plan.path)
                guard Self.hash(current) == plan.currentSHA256, conflicts.map(Self.hash).sorted() == plan.conflictSHA256 else { throw LibraryStorageError.conflict("Versions changed after review. Review again; nothing resolved.") }
                let archive = localState.appendingPathComponent("metadata-recovery/\(UUID())")
                try FileManager.default.createDirectory(at:archive,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                for (name,data) in [("current.json",current)] + conflicts.enumerated().map({ ("conflict-\($0.offset).json",$0.element) }) {
                    let target = archive.appendingPathComponent(name)
                    try data.write(to:target,options:.withoutOverwriting)
                    let handle = try FileHandle(forWritingTo:target); try handle.synchronize(); try handle.close()
                    guard Self.hash(try Data(contentsOf:target)) == Self.hash(data) else { throw LibraryError.integrityFailure }
                }
                for version in versions { version.isResolved = true }
                // Keep all NSFileVersion copies and original portable receipts.
            } catch { failure = error }
        }
        if let coordination { throw coordination }; if let failure { throw failure }
    }
}
