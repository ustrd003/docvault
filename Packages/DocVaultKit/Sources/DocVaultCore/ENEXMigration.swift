import Foundation

public enum MigratedRecordKind: String, Codable, Sendable { case pdf, image, richNote, nativeFile, composite }
public struct MigratedFile: Codable, Equatable, Sendable {
    public let path: String, sha256: String
    public let bytes: Int64
    public init(path: String, sha256: String, bytes: Int64) { self.path = path; self.sha256 = sha256; self.bytes = bytes }
}
public struct MigratedResource: Codable, Equatable, Sendable {
    public var file: MigratedFile?
    public var mime: String, originalFilename: String, md5: String?
    public var attributes: [String:String]
    public init(file: MigratedFile?, mime: String, originalFilename: String, md5: String?, attributes: [String:String]) {
        self.file = file; self.mime = mime; self.originalFilename = originalFilename; self.md5 = md5; self.attributes = attributes
    }
}
public struct ENEXMigrationProvenance: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var exportSHA256: String, archivePath: String, noteOrdinal: Int, fingerprint: String
    public var kind: MigratedRecordKind, sourceCreated: String, sourceUpdated: String
    public var sourceTags: [String], sourceAttributes: [String:String], resources: [MigratedResource], files: [MigratedFile]
    public var potentialDuplicateIDs: [UUID]
    public init(exportSHA256: String, archivePath: String, noteOrdinal: Int, fingerprint: String, kind: MigratedRecordKind, sourceCreated: String, sourceUpdated: String, sourceTags: [String], sourceAttributes: [String:String], resources: [MigratedResource], files: [MigratedFile], potentialDuplicateIDs: [UUID]) {
        self.exportSHA256 = exportSHA256; self.archivePath = archivePath; self.noteOrdinal = noteOrdinal; self.fingerprint = fingerprint; self.kind = kind; self.sourceCreated = sourceCreated; self.sourceUpdated = sourceUpdated; self.sourceTags = sourceTags; self.sourceAttributes = sourceAttributes; self.resources = resources; self.files = files; self.potentialDuplicateIDs = potentialDuplicateIDs
    }
}
public enum MigrationTagPolicy: String, Codable, Sendable { case requireExplicitMapping, preserveDistinctSpellings }
public struct MigrationTagMapping: Codable, Equatable, Sendable {
    public var source: String, targetID: UUID
    public init(source: String, targetID: UUID) { self.source = source; self.targetID = targetID }
}
public struct ENEXMigrationMapping: Codable, Equatable, Sendable {
    public var notebookID: UUID, parentGroupID: UUID?
    public var tagPolicy: MigrationTagPolicy, tags: [MigrationTagMapping]
    public init(notebookID: UUID, parentGroupID: UUID? = nil, tagPolicy: MigrationTagPolicy = .requireExplicitMapping, tags: [MigrationTagMapping] = []) {
        self.notebookID = notebookID; self.parentGroupID = parentGroupID; self.tagPolicy = tagPolicy; self.tags = tags
    }
}
public struct MigrationDeletedNote: Codable, Sendable, Identifiable {
    public let id:Int, documentID:UUID, trashRevision:UUID, state:DocumentTrashState
    public init(ordinal:Int,entry:DocumentTrashEntry) { id=ordinal; documentID=entry.id; trashRevision=entry.revision.id; state=entry.state }
}
public struct MigrationDeletedDecision: Codable, Sendable {
    public let documentID:UUID, trashRevision:UUID, state:DocumentTrashState, replacementID:UUID
    public init(_ note:MigrationDeletedNote) { documentID=note.documentID; trashRevision=note.trashRevision; state=note.state; replacementID=UUID() }
}
public struct ENEXMigrationDecisions: Codable, Sendable {
    // Optional so plans created before explicit deleted-note recovery remain readable.
    public var deletedNotes:[Int:MigrationDeletedDecision]?
    public var skipOrdinals: Set<Int>, retainOverlapOrdinals: Set<Int>, retrySkippedOrdinals: Set<Int>
    public init(skipOrdinals: Set<Int> = [], retainOverlapOrdinals: Set<Int> = [], retrySkippedOrdinals: Set<Int> = []) { self.skipOrdinals = skipOrdinals; self.retainOverlapOrdinals = retainOverlapOrdinals; self.retrySkippedOrdinals = retrySkippedOrdinals }
}
public struct ENEXMigrationReconciliation: Codable, Sendable {
    public var exportSHA256: String, total: Int, imported = 0, alreadyImported = 0, failed = 0, skipped = 0, unresolved = 0
    public var indexPending:Bool?
    public var cancelled = false, totalIsKnown = true
    public var diagnostics: [String] = []
    public init(exportSHA256: String, total: Int) { self.exportSHA256 = exportSHA256; self.total = total }
}
