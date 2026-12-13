import Foundation

public struct MigrationExecutionProgress: Sendable {
    public let completed: Int, total: Int, stage: String
    public var noteTitle:String?
    public var imported=0, skipped=0, failed=0
    public init(completed: Int, total: Int, stage: String) { self.completed = completed; self.total = total; self.stage = stage }
}
public struct WizardNotebookProposal: Codable, Sendable, Identifiable {
    public var id = UUID(), name: String, parentID: UUID?
    public init(name: String, parentID: UUID? = nil) { self.name = name; self.parentID = parentID }
}
public struct WizardGroupProposal: Codable, Sendable, Identifiable {
    public var id = UUID(), name: String, parentID: UUID?
    public init(name: String, parentID: UUID? = nil) { self.name = name; self.parentID = parentID }
}
public struct WizardNotePreview: Codable, Sendable, Identifiable {
    public var id: Int, fingerprint: String, attachments: Int, potentialDuplicates: [UUID]
    public var title:String?
    public init(ordinal: Int, fingerprint: String, attachments: Int, potentialDuplicates: [UUID],title:String? = nil) { self.title=title; id = ordinal; self.fingerprint = fingerprint; self.attachments = attachments; self.potentialDuplicates = potentialDuplicates }
}
public struct WizardExportPreview: Codable, Sendable {
    public var crossExportOverlapOrdinals: [Int] = []
    public var notes: [WizardNotePreview], sourceTags: [String], warnings: [String:Int], estimatedBytes: Int64
    public init(notes: [WizardNotePreview], sourceTags: [String], warnings: [String:Int], estimatedBytes: Int64) { self.notes = notes; self.sourceTags = sourceTags; self.warnings = warnings; self.estimatedBytes = estimatedBytes }
}
public struct WizardExportPlan: Codable, Sendable, Identifiable {
    public var id = UUID(), sourceName: String, sha256: String
    public var targetNotebookID: UUID?, tagPolicy = MigrationTagPolicy.requireExplicitMapping
    public var tagMappings: [MigrationTagMapping] = [], decisions = ENEXMigrationDecisions()
    public var preview: WizardExportPreview?, error: String?, latestRun: ENEXMigrationReconciliation?
    public init(sourceName: String, sha256: String) { self.sourceName = sourceName; self.sha256 = sha256 }
}
public struct ENEXWizardPlan: Codable, Sendable, Identifiable {
    public var schemaVersion = 1, id = UUID(), libraryID: UUID
    public var createdAt = Date(), updatedAt = Date(), step = 0, status = "draft", confirmed = false
    public var simpleImport:Bool?
    public var exports: [WizardExportPlan] = [], notebooks: [WizardNotebookProposal] = [], groups: [WizardGroupProposal] = []
    public init(libraryID: UUID) { self.libraryID = libraryID }
}
public struct WizardNoteReconciliation: Codable, Sendable, Identifiable {
    public var id: Int, documentID: UUID, fingerprint: String, status: String, attachments: Int, verifiedAttachments: Int
    public var sha256: [String], md5: [String], diagnostics: [String]
    public init(ordinal: Int, documentID: UUID, fingerprint: String, status: String, attachments: Int, verifiedAttachments: Int, sha256: [String], md5: [String], diagnostics: [String]) { id = ordinal; self.documentID = documentID; self.fingerprint = fingerprint; self.status = status; self.attachments = attachments; self.verifiedAttachments = verifiedAttachments; self.sha256 = sha256; self.md5 = md5; self.diagnostics = diagnostics }
}
public struct WizardExportReconciliation: Codable, Sendable, Identifiable {
    public var id: UUID, sourceName: String, sourceSHA256: String, status: String
    public var counts: ENEXMigrationReconciliation?, notes: [WizardNoteReconciliation], error: String?
    public init(id: UUID, sourceName: String, sourceSHA256: String, status: String, counts: ENEXMigrationReconciliation?, notes: [WizardNoteReconciliation], error: String?) { self.id = id; self.sourceName = sourceName; self.sourceSHA256 = sourceSHA256; self.status = status; self.counts = counts; self.notes = notes; self.error = error }
}
public struct ENEXWizardReport: Codable, Sendable {
    public var schemaVersion = 1, generatedAt = Date(), planID: UUID, libraryID: UUID, status: String
    public var exports: [WizardExportReconciliation]
    public init(planID: UUID, libraryID: UUID, status: String, exports: [WizardExportReconciliation]) { self.planID = planID; self.libraryID = libraryID; self.status = status; self.exports = exports }
}

/// Presentation derived from verified reconciliation, not a saved plan's stale status.
public enum ENEXImportContinuation: Sendable, Equatable {
    case complete, indexing, needsAttention, interrupted
}
extension ENEXWizardReport {
    public var continuation: ENEXImportContinuation {
        guard !exports.isEmpty else { return .needsAttention }
        if exports.contains(where: { $0.error != nil || $0.counts == nil || ($0.counts?.failed ?? 0) > 0 || $0.notes.contains(where: { $0.status == "unresolved" }) }) { return .needsAttention }
        if exports.contains(where: { ($0.counts?.unresolved ?? 0) > 0 }) { return .interrupted }
        if exports.contains(where: { $0.counts?.indexPending == true }) { return .indexing }
        return .complete
    }
}
