import Foundation

public struct CleanupCandidate: Codable, Equatable, Sendable {
    public let path: String
    public let sha256: String
    public let bytes: Int
    public let reason: String
    public init(path: String, sha256: String, bytes: Int, reason: String) { self.path = path; self.sha256 = sha256; self.bytes = bytes; self.reason = reason }
}
public struct CleanupPreview: Codable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let policyVersion: String
    public let candidates: [CleanupCandidate]
    public let retainedDirectories: [String]
    public let warnings: [String]
    public init(candidates: [CleanupCandidate], retainedDirectories: [String], warnings: [String]) {
        id = UUID(); createdAt = Date(); policyVersion = "preview-only-v1"; self.candidates = candidates
        self.retainedDirectories = retainedDirectories; self.warnings = warnings
    }
}
