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

/// Presentation only: never changes imported content or the current edited revision.
public enum NoteAttachmentPresentation {
    public static func supportsInline(_ mime:String) -> Bool {
        mime.lowercased() == "application/pdf" || ["image/png","image/jpeg","image/tiff","image/gif","image/bmp","image/heic","image/heif","image/webp"].contains(mime.lowercased())
    }
    public static func defaultAttachment(kind:MigratedRecordKind,resources:[MigratedResource],hasEditedNote:Bool) -> Int? {
        guard !hasEditedNote, resources.count == 1, kind == .pdf || kind == .image, supportsInline(resources[0].mime) else { return nil }
        return 0
    }
    public static func label(_ resource:MigratedResource,index:Int) -> String {
        resource.originalFilename.isEmpty ? "Attachment \(index+1) (\(resource.mime))" : resource.originalFilename
    }
}
