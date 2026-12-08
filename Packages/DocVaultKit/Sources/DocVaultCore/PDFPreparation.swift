import Foundation

public struct PDFPreparationPage: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public let sourceID: UUID
    public let page: Int
    public var rotation: Int
    public init(sourceID: UUID, page: Int, rotation: Int = 0) { self.sourceID = sourceID; self.page = page; self.rotation = rotation }
}
public struct PDFPreparationSource: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let documentID: UUID?
    public let originalFilename: String
    public let sha256: String
    public let archivePath: String
    public init(id: UUID, documentID: UUID?, originalFilename: String, sha256: String, archivePath: String) {
        self.id = id; self.documentID = documentID; self.originalFilename = originalFilename; self.sha256 = sha256; self.archivePath = archivePath
    }
}
public struct PDFPreparationProvenance: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public let sessionID: UUID
    public let createdAt: Date
    public let kind: String
    public let sources: [PDFPreparationSource]
    public let pages: [PDFPreparationPage]
    public init(sessionID: UUID, kind: String, sources: [PDFPreparationSource], pages: [PDFPreparationPage]) {
        self.sessionID = sessionID; self.createdAt = Date(); self.kind = kind; self.sources = sources; self.pages = pages
    }
}
public struct NativeScanProfile: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var name: String
    public var unit: UInt
    public var resolution: Int
    public var pixelDataType: UInt
    public var duplex: Bool
    public init(name: String, unit: UInt, resolution: Int, pixelDataType: UInt, duplex: Bool) {
        self.name = name; self.unit = unit; self.resolution = resolution; self.pixelDataType = pixelDataType; self.duplex = duplex
    }
}
