import Foundation

public struct MonitoredCaptureFolder: Codable, Sendable, Identifiable {
    public var id = UUID(), name: String, bookmark: Data, displayPath: String
    public var enabled = true, paused = false, autoOCR = false, autoAI = false, moveProcessed = false
    public var error: String?
    public var ocrDPI: Int?
    public var effectiveOCRDPI: Int { ocrDPI ?? 200 }
    public init(name: String, bookmark: Data, displayPath: String) { self.name = name; self.bookmark = bookmark; self.displayPath = displayPath }
}
public struct CaptureFileSignature: Codable, Equatable, Sendable {
    public var bytes: Int64, modifiedMicros: Int64, createdMicros: Int64, inode: UInt64, device: UInt64
    public init(bytes: Int64, modifiedMicros: Int64, createdMicros: Int64, inode: UInt64, device: UInt64) { self.bytes = bytes; self.modifiedMicros = modifiedMicros; self.createdMicros = createdMicros; self.inode = inode; self.device = device }
}
public struct FolderCaptureEntry: Codable, Sendable, Identifiable {
    /// This UUID is also the intended Inbox document UUID; intent precedes any import.
    public var id = UUID(), folderID: UUID, filename: String, signature: CaptureFileSignature
    public var observedAt: Date, updatedAt: Date, state = "waiting", message = "Waiting for a stable, complete PDF."
    public var sha256: String?, documentID: UUID?, processing = "notRequested", move = "notRequested"
    public var autoOCR = false, autoAI = false, moveProcessed = false
    public var synchronization: String?
    public var ocrDPI: Int?
    public init(folderID: UUID, filename: String, signature: CaptureFileSignature, now: Date) { self.folderID = folderID; self.filename = filename; self.signature = signature; observedAt = now; updatedAt = now }
}
public struct FolderCaptureState: Codable, Sendable {
    public var schemaVersion = 1, revision = 1, libraryID: UUID
    public var folders: [MonitoredCaptureFolder] = [], history: [FolderCaptureEntry] = []
    public init(libraryID: UUID) { self.libraryID = libraryID }
}
public struct CaptureFolderStatus: Sendable {
    public var lastScan: Date?, message: String
    public init(lastScan: Date? = nil, message: String) { self.lastScan = lastScan; self.message = message }
}
public struct FolderCaptureSnapshot: Sendable {
    public var state: FolderCaptureState, statuses: [UUID:CaptureFolderStatus]
    public init(state: FolderCaptureState, statuses: [UUID:CaptureFolderStatus]) { self.state = state; self.statuses = statuses }
}

public enum CaptureFolderOption: Sendable {
    case name(String), enabled(Bool), paused(Bool), ocr(Bool), ai(Bool), processed(Bool), dpi(Int)
}
