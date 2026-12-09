import Foundation
public enum LibraryStorageKind: String, Codable, Sendable, CaseIterable {
    case test, demonstration, privateProduction, sharedProduction
    public var isProduction:Bool { self == .privateProduction || self == .sharedProduction }
    public var label:String { switch self { case .test:"Local Test Library"; case .demonstration:"Demonstration Library"; case .privateProduction:"Private Production Library"; case .sharedProduction:"Shared Production Library" } }
}
public struct LibraryDescriptor: Codable, Sendable {
    public let schemaVersion:Int, id:UUID, purpose:String
    public let notebooks:[NotebookChoice]?
    public let kind:LibraryStorageKind?
    public init(schemaVersion:Int = 4,id:UUID = UUID(),purpose:String = "production-library",notebooks:[NotebookChoice]? = nil,kind:LibraryStorageKind? = nil) { self.schemaVersion = schemaVersion; self.id = id; self.purpose = purpose; self.notebooks = notebooks; self.kind = kind }
}
public enum LibraryStorageError: Error, LocalizedError, Sendable {
    case pending(String), conflict(String), invalid(String)
    public var errorDescription:String? { switch self { case .pending(let s):"Waiting for synchronization: \(s)"; case .conflict(let s):"Conflicting changes retained; nothing overwritten. \(s)"; case .invalid(let s):s } }
}
public struct LibraryBackupFile: Codable, Sendable, Equatable { public let path:String, sha256:String; public let bytes:Int64
    public init(path:String,sha256:String,bytes:Int64) { self.path = path; self.sha256 = sha256; self.bytes = bytes }
}
public struct LibraryBackupManifest: Codable, Sendable {
    public var schemaVersion = 1
    public let id:UUID, libraryID:UUID, createdAt:Date, files:[LibraryBackupFile]
    public init(id:UUID = UUID(),libraryID:UUID,createdAt:Date = Date(),files:[LibraryBackupFile]) { self.id = id; self.libraryID = libraryID; self.createdAt = createdAt; self.files = files }
}

public struct DocumentPublicationReference: Codable, Equatable, Sendable {
    public let id: UUID
    public let sha256: String
    public init(id:UUID,sha256:String) { self.id = id; self.sha256 = sha256 }
}
public struct DocumentPublicationManifest: Codable, Sendable {
    public var schemaVersion = 1
    public let id: UUID
    public let libraryID: UUID
    public let documentID: UUID
    public let files: [LibraryBackupFile]
    public init(id:UUID,libraryID:UUID,documentID:UUID,files:[LibraryBackupFile]) { self.id = id; self.libraryID = libraryID; self.documentID = documentID; self.files = files }
}
