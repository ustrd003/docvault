import Foundation

public enum DocumentTrashState:String,Codable,Sendable { case active, trashed, purged }
public enum DocumentTrashAction:Sendable { case moveToTrash, restore, deletePermanently }
public struct DocumentTrashSelection:Sendable {
    public let id:UUID, metadataRevision:UUID
    public let trashRevision:UUID?
    public init(id:UUID,metadataRevision:UUID,trashRevision:UUID?) { self.id=id; self.metadataRevision=metadataRevision; self.trashRevision=trashRevision }
}
public struct DocumentTrashEntry:Codable,Equatable,Sendable {
    public let id:UUID, sourceSHA256:String, published:Bool, originalStatus:ProcessingStatus
    public let metadataRevision:UUID
    public let metadataNumber:Int
    public let migrationExport:String?, migrationOrdinal:Int?, migrationFingerprint:String?
    public var state:DocumentTrashState
    public var revision = RevisionInformation()
    public var modifiedAt = Date()
    public var purgeComplete = false
    public init(record:DocumentMetadata,published:Bool,state:DocumentTrashState) {
        id=record.id; sourceSHA256=record.sha256; self.published=published; originalStatus=record.status; metadataRevision=record.revision.id; metadataNumber=record.revision.number
        migrationExport=record.migration?.exportSHA256; migrationOrdinal=record.migration?.noteOrdinal; migrationFingerprint=record.migration?.fingerprint; self.state=state
    }
    public mutating func transition(_ next:DocumentTrashState) {
        state=next; revision = .init(parentID:revision.id,number:revision.number+1); modifiedAt=Date()
    }
}
public struct DocumentTrashCatalog:Codable,Equatable,Sendable {
    public var schemaVersion = 1
    public let libraryID:UUID
    public var revision = RevisionInformation()
    public var entries:[String:DocumentTrashEntry] = [:]
    public init(libraryID:UUID) { self.libraryID=libraryID }
    public func validate(for id:UUID) throws {
        guard schemaVersion == 1, libraryID == id, revision.number > 0 else { throw LibraryErrorForTrash.invalidCatalog }
        for (key,item) in entries {
            guard key == item.id.uuidString, item.revision.number > 0, item.metadataNumber > 0, item.originalStatus != .trashed,
                  item.sourceSHA256.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil else { throw LibraryErrorForTrash.invalidCatalog }
        }
    }
    /// Old metadata/catalog arrivals must not roll back a known lifecycle or purge.
    public func accepts(_ incoming:Self) -> Bool {
        guard incoming.libraryID == libraryID, incoming.revision.number >= revision.number,
              incoming.revision.number != revision.number || incoming.revision.id == revision.id else { return false }
        return entries.allSatisfy { key,old in
            guard let next=incoming.entries[key], next.revision.number >= old.revision.number,
                  next.revision.number != old.revision.number || next.revision.id == old.revision.id,
                  old.state != .purged || next.state == .purged else { return false }
            return true
        }
    }
    public mutating func set(_ entry:DocumentTrashEntry) {
        entries[entry.id.uuidString]=entry; revision = .init(parentID:revision.id,number:revision.number+1)
    }
}
public enum LibraryErrorForTrash:Error,LocalizedError {
    case invalidCatalog
    public var errorDescription:String? { "Trash metadata could not be validated. Files and deletion safeguards were retained." }
}
public struct DocumentTrashResult:Sendable {
    public var succeeded=0
    public var failed=0
    public var messages:[String]=[]
    public init() { }
}
