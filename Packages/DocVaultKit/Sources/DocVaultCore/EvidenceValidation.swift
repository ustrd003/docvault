import Foundation

public struct SourceTextPage: Codable, Equatable, Sendable {
    public let number: Int
    public let text: String
    public init(number: Int, text: String) { self.number = number; self.text = text }
}

public enum EvidenceMatch: String, Codable, Sendable { case exact, whitespaceNormalized, unverified, missing }
public enum EvidenceDisposition: String, Codable, Sendable { case explicit, inferred, missing, ambiguous }

public struct EvidenceValidation: Codable, Equatable, Sendable {
    public let match: EvidenceMatch
    public let matchingPages: [Int]
    public let warning: String?
    public var isSourceMatched: Bool { match == .exact || match == .whitespaceNormalized }
}

public struct SupportingEvidence: Codable, Equatable, Sendable {
    public let field: String
    public let excerpt: String?
    public let claimedPage: Int?
    public let disposition: EvidenceDisposition
    public var validation: EvidenceValidation
    public init(field: String, excerpt: String?, claimedPage: Int? = nil, disposition: EvidenceDisposition, pages: [SourceTextPage]) {
        self.field = field; self.excerpt = excerpt; self.claimedPage = claimedPage; self.disposition = disposition
        validation = EvidenceValidator.validate(excerpt: excerpt, claimedPage: claimedPage, pages: pages)
    }
}

public enum EvidenceValidator {
    public static func normalizeWhitespace(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    public static func validate(excerpt: String?, claimedPage: Int? = nil, pages: [SourceTextPage]) -> EvidenceValidation {
        guard let excerpt, !excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .init(match: .missing, matchingPages: [], warning: "No supporting source excerpt was provided.")
        }
        guard excerpt.count <= 300 else {
            return .init(match: .unverified, matchingPages: [], warning: "Evidence exceeds the short-excerpt limit; review it against the PDF.")
        }
        let exact = pages.filter { $0.text.contains(excerpt) }.map(\.number)
        let normalized = normalizeWhitespace(excerpt)
        let matches = exact.isEmpty ? pages.filter { normalizeWhitespace($0.text).contains(normalized) }.map(\.number) : exact
        if let claimedPage, !matches.contains(claimedPage) {
            return .init(match: .unverified, matchingPages: matches, warning: "The claimed page does not contain this excerpt. Verify the page and text.")
        }
        guard !matches.isEmpty else {
            return .init(match: .unverified, matchingPages: [], warning: "Excerpt is not source-matched. It may be paraphrased, incomplete or unsupported; compare with the PDF.")
        }
        return .init(match: exact.isEmpty ? .whitespaceNormalized : .exact, matchingPages: matches, warning: nil)
    }
}
