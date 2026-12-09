import Foundation

public struct NotebookRecord: Identifiable, Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public let id: UUID
    public var name: String
    public let createdAt: Date
    public var modifiedAt: Date
    public var revision: RevisionInformation
    public var parentGroupID: UUID?
    public var order: Int?
    public init(id: UUID = UUID(), name: String, now: Date = Date(), parentGroupID: UUID? = nil, order: Int? = nil) {
        self.id = id; self.name = name; createdAt = now; modifiedAt = now; revision = .init(); self.parentGroupID = parentGroupID; self.order = order
    }
    public var choice: NotebookChoice { .init(id: id, name: name) }
}

public struct NotebookCatalog: Codable, Equatable, Sendable {
    public var schemaVersion = 2
    public var revision = RevisionInformation()
    public var notebooks: [NotebookRecord] = []
    /// Immutable historical versions, including the imported/created initial record.
    public var history: [NotebookRecord] = []
    public var groups: [NotebookGroup] = []
    public var groupHistory: [NotebookGroup] = []
    public var ordering: NotebookOrdering = .alphabetical
    public init(legacy: [NotebookChoice] = [], now: Date = Date()) {
        notebooks = legacy.map { .init(id: $0.id, name: $0.name, now: now) }; history = notebooks
    }
    private enum CodingKeys: String, CodingKey { case schemaVersion, revision, notebooks, history, groups, groupHistory, ordering }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        revision = try values.decode(RevisionInformation.self, forKey: .revision)
        notebooks = try values.decode([NotebookRecord].self, forKey: .notebooks)
        history = try values.decode([NotebookRecord].self, forKey: .history)
        groups = try values.decodeIfPresent([NotebookGroup].self, forKey: .groups) ?? []
        groupHistory = try values.decodeIfPresent([NotebookGroup].self, forKey: .groupHistory) ?? []
        ordering = try values.decodeIfPresent(NotebookOrdering.self, forKey: .ordering) ?? .alphabetical
    }
    public var choices: [NotebookChoice] {
        let labels = notebooks.map { path(to: $0.parentGroupID).map(\.name) + [$0.name] }.map { $0.joined(separator: " / ") }
        let counts = Dictionary(grouping: labels, by: Self.nameKey).mapValues(\.count)
        return notebooks.enumerated().map { index, notebook in
            let label = labels[index]
            let disambiguated = counts[Self.nameKey(label), default: 0] > 1 ? label + " [" + notebook.id.uuidString + "]" : label
            return NotebookChoice(id: notebook.id, name: notebook.name, path: notebook.parentGroupID != nil || disambiguated != notebook.name ? disambiguated : nil)
        }.sorted { $0.classificationName.localizedStandardCompare($1.classificationName) == .orderedAscending }
    }
    public func path(to id: UUID?) -> [NotebookGroup] {
        var result: [NotebookGroup] = [], current = id, seen: Set<UUID> = []
        while let id = current, seen.insert(id).inserted, let group = groups.first(where: { $0.id == id }) {
            result.insert(group, at: 0); current = group.parentGroupID
        }
        return result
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
        for document in documents where document.status != .cancelled && document.status != .trashed {
            if let id = (document.approved ?? document.editableFields).notebookID { counts[id, default: 0] += 1 }
        }
        return counts
    }
    public static func resolve(_ name: String, in choices: [NotebookChoice]) -> UUID? {
        let exact = choices.filter { nameKey($0.classificationName) == nameKey(name) }
        if exact.count == 1 { return exact[0].id }
        let legacy = choices.filter { nameKey($0.name) == nameKey(name) }
        return legacy.count == 1 ? legacy[0].id : nil
    }
    public func resolve(_ name: String) -> UUID? { Self.resolve(name, in: choices) }
    @discardableResult public mutating func create(name: String, id: UUID = UUID(), now: Date = Date(), parentGroupID: UUID? = nil) throws -> NotebookRecord {
        let name = try Self.validatedName(name)
        try requireParent(parentGroupID)
        guard !groups.contains(where: { $0.id == id }), !notebooks.contains(where: { ($0.parentGroupID == parentGroupID && Self.nameKey($0.name) == Self.nameKey(name)) || $0.id == id }) else { throw NotebookError.duplicateName }
        let record = NotebookRecord(id: id, name: name, now: now, parentGroupID: parentGroupID, order: nextOrder(parentGroupID))
        notebooks.append(record); history.append(record); advance(); return record
    }
    public mutating func rename(id: UUID, name: String, now: Date = Date()) throws {
        let name = try Self.validatedName(name)
        guard let index = notebooks.firstIndex(where: { $0.id == id }) else { throw NotebookError.missingNotebook }
        guard !notebooks.contains(where: { $0.id != id && $0.parentGroupID == notebooks[index].parentGroupID && Self.nameKey($0.name) == Self.nameKey(name) }) else { throw NotebookError.duplicateName }
        guard notebooks[index].name != name else { return }
        notebooks[index].name = name; notebooks[index].modifiedAt = now
        let old = notebooks[index].revision
        notebooks[index].revision = .init(parentID: old.id, number: old.number + 1)
        history.append(notebooks[index]); advance()
    }
    private mutating func advance() { revision = .init(parentID: revision.id, number: revision.number + 1) }
    public func validate() throws {
        guard [1, 2].contains(schemaVersion), revision.number > 0, revision.number < Int.max, Set(notebooks.map(\.id)).count == notebooks.count,
              notebooks.allSatisfy({ $0.schemaVersion == 1 && $0.revision.number > 0 && $0.revision.number < Int.max }),
              history.allSatisfy({ $0.schemaVersion == 1 && $0.revision.number > 0 && $0.revision.number < Int.max }) else { throw NotebookError.invalidCatalog }
        try validateHierarchy()
        // Legacy duplicate display names are retained, never silently merged. Resolution remains ambiguous.
    }
}

public enum NotebookError: Error, LocalizedError, Equatable {
    case invalidName, duplicateName, missingNotebook, invalidCatalog, missingGroup, invalidParent, circularGroup, groupNotEmpty
    public var errorDescription: String? {
        switch self {
        case .missingGroup: "This Notebook Group is unavailable."
        case .invalidParent: "Choose an existing Notebook Group or the root."
        case .circularGroup: "A Notebook Group cannot contain itself or one of its ancestors."
        case .groupNotEmpty: "Only empty Notebook Groups can be deleted. Move their notebooks and child groups first."
        case .invalidName: "Enter a notebook or Notebook Group name of 1–100 characters without control characters or line breaks."
        case .duplicateName: "That name is already used in this location. Choose another name."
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

public enum NotebookOrdering: String, Codable, CaseIterable, Sendable { case alphabetical, manual }
public struct NotebookGroup: Identifiable, Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public let id: UUID
    public var name: String
    public var parentGroupID: UUID?
    public var order: Int?
    public let createdAt: Date
    public var modifiedAt: Date
    public var revision: RevisionInformation
    public var deleted = false
    public init(id: UUID = UUID(), name: String, parentGroupID: UUID? = nil, order: Int? = nil, now: Date = Date()) {
        self.id = id; self.name = name; self.parentGroupID = parentGroupID; self.order = order
        createdAt = now; modifiedAt = now; revision = .init()
    }
}
public struct NotebookCatalogEntry: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let parentGroupID: UUID?
    public let order: Int
    public let isGroup: Bool
}
extension NotebookCatalog {
    public func children(of parent: UUID?) -> [NotebookCatalogEntry] {
        let folders = groups.enumerated().filter { $0.element.parentGroupID == parent }.map {
            NotebookCatalogEntry(id: $0.element.id, name: $0.element.name, parentGroupID: parent, order: $0.element.order ?? $0.offset, isGroup: true)
        }
        let books = notebooks.enumerated().filter { $0.element.parentGroupID == parent }.map {
            NotebookCatalogEntry(id: $0.element.id, name: $0.element.name, parentGroupID: parent, order: $0.element.order ?? $0.offset, isGroup: false)
        }
        return (folders + books).sorted {
            if ordering == .manual, $0.order != $1.order { return $0.order < $1.order }
            let compare = $0.name.localizedStandardCompare($1.name)
            return compare == .orderedSame ? $0.id.uuidString < $1.id.uuidString : compare == .orderedAscending
        }
    }
    public func descendantNotebookIDs(of groupID: UUID) -> Set<UUID> {
        guard groups.contains(where: { $0.id == groupID }) else { return [] }
        return Set(notebooks.filter { path(to: $0.parentGroupID).contains { $0.id == groupID } }.map(\.id))
    }
    public func groupCounts(notebookCounts: [UUID: Int]) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for notebook in notebooks {
            for group in path(to: notebook.parentGroupID) { result[group.id, default: 0] += notebookCounts[notebook.id, default: 0] }
        }
        return result
    }
    public func upgraded() throws -> NotebookCatalog {
        try validate()
        guard schemaVersion == 1 else { return self }
        var next = self; next.schemaVersion = 2
        next.advance(); return next
    }
    private func requireParent(_ parent: UUID?) throws {
        if let parent, !groups.contains(where: { $0.id == parent }) { throw NotebookError.invalidParent }
    }
    private func nextOrder(_ parent: UUID?) -> Int { (children(of: parent).map(\.order).max() ?? -1) + 1 }
    private func validateHierarchy() throws {
        let ids = Set(groups.map(\.id))
        guard ids.count == groups.count, ids.isDisjoint(with: notebooks.map(\.id)),
              groups.allSatisfy({ $0.schemaVersion == 1 && !$0.deleted && $0.revision.number > 0 && $0.revision.number < Int.max }),
              groupHistory.allSatisfy({ $0.schemaVersion == 1 && $0.revision.number > 0 && $0.revision.number < Int.max }),
              (schemaVersion != 1 || (groups.isEmpty && groupHistory.isEmpty && notebooks.allSatisfy { $0.parentGroupID == nil })),
              (groups.compactMap(\.order) + notebooks.compactMap(\.order)).allSatisfy({ $0 >= 0 && $0 < Int.max - 1 }) else { throw NotebookError.invalidCatalog }
        let parents = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.parentGroupID) })
        for parent in notebooks.compactMap(\.parentGroupID) where !ids.contains(parent) { throw NotebookError.invalidParent }
        for group in groups {
            var current: UUID? = group.id, visited: Set<UUID> = []
            while let id = current {
                guard ids.contains(id) else { throw NotebookError.invalidParent }
                guard visited.insert(id).inserted, visited.count <= 64 else { throw NotebookError.circularGroup }
                current = parents[id] ?? nil
            }
        }
    }
    @discardableResult public mutating func createGroup(name: String, parent: UUID? = nil, id: UUID = UUID()) throws -> NotebookGroup {
        try requireParent(parent); let name = try Self.validatedName(name)
        guard !groups.contains(where: { $0.id == id || ($0.parentGroupID == parent && Self.nameKey($0.name) == Self.nameKey(name)) }), !notebooks.contains(where: { $0.id == id }) else { throw NotebookError.duplicateName }
        let record = NotebookGroup(id: id, name: name, parentGroupID: parent, order: nextOrder(parent))
        var next = self; next.groups.append(record); try next.validate(); next.groupHistory.append(record); next.advance(); self = next; return record
    }
    public mutating func renameGroup(_ id: UUID, name: String) throws {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { throw NotebookError.missingGroup }
        let name = try Self.validatedName(name)
        guard !groups.contains(where: { $0.id != id && $0.parentGroupID == groups[index].parentGroupID && Self.nameKey($0.name) == Self.nameKey(name) }) else { throw NotebookError.duplicateName }
        let previous = self; groups[index].name = name; recordChanges(from: previous)
    }
    public mutating func move(_ id: UUID, isGroup: Bool, parent: UUID?, before: UUID? = nil) throws {
        try requireParent(parent)
        var next = self
        if isGroup {
            guard let index = next.groups.firstIndex(where: { $0.id == id }) else { throw NotebookError.missingGroup }
            guard parent != id, !path(to: parent).contains(where: { $0.id == id }) else { throw NotebookError.circularGroup }
            guard !groups.contains(where: { $0.id != id && $0.parentGroupID == parent && Self.nameKey($0.name) == Self.nameKey(groups[index].name) }) else { throw NotebookError.duplicateName }
            if groups[index].parentGroupID != parent { next.groups[index].parentGroupID = parent; next.groups[index].order = nextOrder(parent) }
        } else {
            guard let index = next.notebooks.firstIndex(where: { $0.id == id }) else { throw NotebookError.missingNotebook }
            guard !notebooks.contains(where: { $0.id != id && $0.parentGroupID == parent && Self.nameKey($0.name) == Self.nameKey(notebooks[index].name) }) else { throw NotebookError.duplicateName }
            if notebooks[index].parentGroupID != parent { next.notebooks[index].parentGroupID = parent; next.notebooks[index].order = nextOrder(parent) }
        }
        if let before, before != id {
            var entries = next.children(of: parent).filter { $0.id != id }
            guard let target = entries.firstIndex(where: { $0.id == before }), let entry = next.children(of: parent).first(where: { $0.id == id }) else { throw NotebookError.invalidParent }
            entries.insert(entry, at: target); next.assignOrders(entries); next.ordering = .manual
        }
        try next.validate(); next.recordChanges(from: self); self = next
    }
    public mutating func reorder(_ id: UUID, offset: Int) throws {
        guard let entry = (children(of: nil) + groups.flatMap { children(of: $0.id) }).first(where: { $0.id == id }) else { throw NotebookError.missingNotebook }
        var entries = children(of: entry.parentGroupID)
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let target = max(0, min(entries.count - 1, index + offset))
        guard target != index else { return }
        entries.remove(at: index); entries.insert(entry, at: target)
        let previous = self; assignOrders(entries); ordering = .manual; recordChanges(from: previous)
    }
    public mutating func setOrdering(_ value: NotebookOrdering) { guard ordering != value else { return }; ordering = value; advance() }
    public mutating func deleteEmptyNotebook(_ id:UUID) throws {
        guard let index=notebooks.firstIndex(where:{ $0.id == id }) else { throw NotebookError.missingNotebook }
        // Historical versions remain in history; deletion never cascades to documents.
        notebooks.remove(at:index); revision = .init(parentID:revision.id,number:revision.number+1)
    }
    public mutating func deleteEmptyGroup(_ id: UUID) throws {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { throw NotebookError.missingGroup }
        guard !groups.contains(where: { $0.parentGroupID == id }), !notebooks.contains(where: { $0.parentGroupID == id }) else { throw NotebookError.groupNotEmpty }
        var deleted = groups.remove(at: index); deleted.deleted = true; deleted.modifiedAt = Date()
        deleted.revision = .init(parentID: deleted.revision.id, number: deleted.revision.number + 1)
        groupHistory.append(deleted); advance()
    }
    private mutating func assignOrders(_ entries: [NotebookCatalogEntry]) {
        for (position, entry) in entries.enumerated() {
            if entry.isGroup, let index = groups.firstIndex(where: { $0.id == entry.id }) { groups[index].order = position }
            else if let index = notebooks.firstIndex(where: { $0.id == entry.id }) { notebooks[index].order = position }
        }
    }
    private mutating func recordChanges(from previous: NotebookCatalog) {
        let now = Date()
        for index in notebooks.indices {
            if let old = previous.notebooks.first(where: { $0.id == notebooks[index].id }), old != notebooks[index] {
                notebooks[index].modifiedAt = now; notebooks[index].revision = .init(parentID: old.revision.id, number: old.revision.number + 1); history.append(notebooks[index])
            }
        }
        for index in groups.indices {
            if let old = previous.groups.first(where: { $0.id == groups[index].id }), old != groups[index] {
                groups[index].modifiedAt = now; groups[index].revision = .init(parentID: old.revision.id, number: old.revision.number + 1); groupHistory.append(groups[index])
            }
        }
        if self != previous { advance() }
    }
}

public enum NotebookOrganizationAction: Sendable {
    case createGroup(name: String, parent: UUID?)
    case renameGroup(UUID, name: String)
    case move(UUID, isGroup: Bool, parent: UUID?, before: UUID?)
    case reorder(UUID, offset: Int)
    case ordering(NotebookOrdering)
    case deleteGroup(UUID)
}
extension NotebookCatalog {
    public mutating func apply(_ action: NotebookOrganizationAction) throws {
        switch action {
        case .createGroup(let name, let parent): try createGroup(name: name, parent: parent)
        case .renameGroup(let id, let name): try renameGroup(id, name: name)
        case .move(let id, let group, let parent, let before): try move(id, isGroup: group, parent: parent, before: before)
        case .reorder(let id, let offset): try reorder(id, offset: offset)
        case .ordering(let mode): setOrdering(mode)
        case .deleteGroup(let id): try deleteEmptyGroup(id)
        }
    }
}
