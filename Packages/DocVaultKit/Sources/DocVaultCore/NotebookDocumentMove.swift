import Foundation

public struct NotebookDocumentMove: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let id:UUID, revision:UUID
        public init(id:UUID,revision:UUID) { self.id = id; self.revision = revision }
    }
    public var schemaVersion = 1
    public let libraryID:UUID
    public let items:[Item]
    public init(libraryID:UUID,items:[Item]) { self.libraryID = libraryID; self.items = items }
    public func encode() throws -> Data { try JSONEncoder().encode(self) }
    public static func decode(_ data:Data) throws -> Self {
        guard data.count <= 100_000 else { throw NotebookError.missingNotebook }
        let value = try JSONDecoder().decode(Self.self,from:data)
        guard value.schemaVersion == 1, !value.items.isEmpty, value.items.count <= 500,
              Set(value.items.map(\.id)).count == value.items.count else { throw NotebookError.missingNotebook }
        return value
    }
    public func isValid(libraryID:UUID?,documents:[DocumentMetadata]) -> Bool {
        guard libraryID == self.libraryID, schemaVersion == 1, !items.isEmpty, items.count <= 500,
              Set(items.map(\.id)).count == items.count else { return false }
        let records = Dictionary(uniqueKeysWithValues:documents.map { ($0.id,$0) })
        return items.allSatisfy { item in records[item.id].map { $0.status == .approved && $0.revision.id == item.revision } ?? false }
    }
}
