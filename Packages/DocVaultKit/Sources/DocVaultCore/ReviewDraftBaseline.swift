import Foundation

/// The record actually shown by an editor, independent of later list refreshes.
public struct ReviewDraftBaseline: Sendable {
    public let record:DocumentMetadata
    public init(_ record:DocumentMetadata) { self.record = record }
    public var fields:FilingMetadata { [ProcessingStatus.approved,.trashed].contains(record.status) ? (record.approved ?? record.editableFields) : record.editableFields }
    public func hasEdits(_ draft:FilingMetadata) -> Bool { draft != fields }
    /// Processing may update suggestions/checkpoints, but must not overwrite a competing manual draft.
    public func permitsRebase(to latest:DocumentMetadata) -> Bool {
        latest.id == record.id && latest.sha256 == record.sha256 && latest.sourceFormat == record.sourceFormat &&
        ![ProcessingStatus.processing,.approved,.cancelled,.trashed].contains(latest.status) && latest.reviewDraft == record.reviewDraft
    }
}
