import Foundation

public struct NotebookRecord: Identifiable, Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public let id: UUID
    public var name: String
    public let createdAt: Date
    public var modifiedAt: Date
    public var revision: RevisionInformation
    public init(id: UUID = UUID(), name: String, now: Date = Date()) {
        self.id = id; self.name = name; createdAt = now; modifiedAt = now; revision = .init()
    }
    public var choice: NotebookChoice { .init(id: id, name: name) }
}

public struct NotebookCatalog: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var revision = RevisionInformation()
    public var notebooks: [NotebookRecord] = []
    /// Immutable historical versions, including the imported/created initial record.
    public var history: [NotebookRecord] = []
    public init(legacy: [NotebookChoice] = [], now: Date = Date()) {
        notebooks = legacy.map { .init(id: $0.id, name: $0.name, now: now) }; history = notebooks
    }
    public var choices: [NotebookChoice] {
        notebooks.map(\.choice).sorted { a, b in
            let comparison = a.name.localizedStandardCompare(b.name)
            return comparison == .orderedSame ? a.id.uuidString < b.id.uuidString : comparison == .orderedAscending
        }
    }
    public static func nameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    public static func validatedName(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !name.isEmpty, name.count <= 100, !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else {
            throw NotebookError.invalidName
        }
        return name
    }
    public static func documentCounts(_ documents: [DocumentMetadata]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for document in documents where document.status != .cancelled {
            if let id = (document.approved ?? document.editableFields).notebookID { counts[id, default: 0] += 1 }
        }
        return counts
    }
    public func resolve(_ name: String) -> UUID? {
        let matches = notebooks.filter { Self.nameKey($0.name) == Self.nameKey(name) }
        return matches.count == 1 ? matches[0].id : nil
    }
    @discardableResult public mutating func create(name: String, id: UUID = UUID(), now: Date = Date()) throws -> NotebookRecord {
        let name = try Self.validatedName(name)
        guard !notebooks.contains(where: { Self.nameKey($0.name) == Self.nameKey(name) || $0.id == id }) else { throw NotebookError.duplicateName }
        let record = NotebookRecord(id: id, name: name, now: now)
        notebooks.append(record); history.append(record); advance(); return record
    }
    public mutating func rename(id: UUID, name: String, now: Date = Date()) throws {
        let name = try Self.validatedName(name)
        guard let index = notebooks.firstIndex(where: { $0.id == id }) else { throw NotebookError.missingNotebook }
        guard !notebooks.contains(where: { $0.id != id && Self.nameKey($0.name) == Self.nameKey(name) }) else { throw NotebookError.duplicateName }
        guard notebooks[index].name != name else { return }
        notebooks[index].name = name; notebooks[index].modifiedAt = now
        let old = notebooks[index].revision
        notebooks[index].revision = .init(parentID: old.id, number: old.number + 1)
        history.append(notebooks[index]); advance()
    }
    private mutating func advance() { revision = .init(parentID: revision.id, number: revision.number + 1) }
    public func validate() throws {
        guard schemaVersion == 1, revision.number > 0, revision.number < Int.max, Set(notebooks.map(\.id)).count == notebooks.count,
              notebooks.allSatisfy({ $0.schemaVersion == 1 && $0.revision.number > 0 && $0.revision.number < Int.max }),
              history.allSatisfy({ $0.schemaVersion == 1 && $0.revision.number > 0 && $0.revision.number < Int.max }) else { throw NotebookError.invalidCatalog }
        // Legacy duplicate display names are retained, never silently merged. Resolution remains ambiguous.
    }
}

public enum NotebookError: Error, LocalizedError, Equatable {
    case invalidName, duplicateName, missingNotebook, invalidCatalog
    public var errorDescription: String? {
        switch self {
        case .invalidName: "Enter a notebook name of 1–100 characters without control characters or line breaks."
        case .duplicateName: "A notebook with that name already exists (ignoring case and surrounding spaces). Choose another name."
        case .missingNotebook: "This notebook is unavailable. Existing assignments have been preserved."
        case .invalidCatalog: "The notebook catalog could not be validated. Its files have been preserved."
        }
    }
}

public struct NotebookAssignmentChange: Codable, Equatable, Sendable {
    public let from: UUID?
    public let to: UUID?
    public let date: Date
    public let revisionID: UUID
    public init(from: UUID?, to: UUID?, date: Date, revisionID: UUID) {
        self.from = from; self.to = to; self.date = date; self.revisionID = revisionID
    }
}
