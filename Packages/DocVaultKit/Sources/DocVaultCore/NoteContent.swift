import Foundation
public struct NoteContentReference: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public let id: UUID, parentID: UUID?
    public let path: String, sha256: String
    public init(id:UUID,parentID:UUID?,path:String,sha256:String) { self.id = id; self.parentID = parentID; self.path = path; self.sha256 = sha256 }
}
public struct NoteTextRun: Codable, Equatable, Sendable {
    public var text: String
    public var bold = false, italic = false, underline = false
    public init(_ text:String,bold:Bool = false,italic:Bool = false,underline:Bool = false) { self.text = text; self.bold = bold; self.italic = italic; self.underline = underline }
}
public struct SafeNoteContent: Sendable {
    public var runs: [NoteTextRun]
    public var warnings: [String]
    public var text: String { runs.map(\.text).joined() }
    public init(runs:[NoteTextRun],warnings:[String] = []) { self.runs = runs; self.warnings = warnings }
}
