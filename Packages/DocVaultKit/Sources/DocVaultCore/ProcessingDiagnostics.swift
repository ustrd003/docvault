import Foundation

public struct PageVisualAssessment: Codable, Equatable, Sendable {
    public let confidentlyBlank: Bool
    public let background: Int, markedFraction: Double
    public let reason: String
    public init(confidentlyBlank: Bool, background: Int, markedFraction: Double, reason: String) { self.confidentlyBlank = confidentlyBlank; self.background = background; self.markedFraction = markedFraction; self.reason = reason }
}
public struct ProcessingDiagnostic: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public let state: String, reason: String, usablePages: [Int], blankPages: [Int], unavailablePages: [Int], analyzedPages: [Int]
    public let updatedAt: Date
    public init(state: String, reason: String, extraction: DocumentExtractionResult? = nil, analyzedPages: [Int] = []) {
        self.state = state; self.reason = reason; usablePages = extraction?.pages.filter { $0.status == .completed && !$0.text.isEmpty }.map(\.number) ?? []
        blankPages = extraction?.pages.filter { $0.status == .blank }.map(\.number) ?? []
        unavailablePages = extraction?.pages.filter { ![.completed,.blank].contains($0.status) }.map(\.number) ?? []
        self.analyzedPages = analyzedPages; updatedAt = Date()
    }
}
extension DocumentExtractionResult {
    public var coverageDescription: String {
        let usable = pages.filter { $0.status == .completed && !$0.text.isEmpty }.map(\.number)
        let blank = pages.filter { $0.status == .blank }.map(\.number)
        let missing = pages.filter { ![.completed,.blank].contains($0.status) }.map(\.number)
        return "Usable text pages: \(usable). Confirmed blank pages: \(blank) (retained, not analyzed as text). Unavailable extraction pages: \(missing) (not analyzed)."
    }
}
