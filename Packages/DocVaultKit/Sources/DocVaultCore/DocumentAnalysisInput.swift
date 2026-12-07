import Foundation

/// In-memory diagnostic input. No document filing or approval is implied.
public struct DocumentAnalysisInput: Sendable {
    public static let maximumCharacters = 9_000
    public let text: String
    public let allowedNotebooks: [String]
    public init(text: String, allowedNotebooks: [String]) {
        self.text = text
        self.allowedNotebooks = allowedNotebooks
    }
    public var validationIssues: [String] {
        var issues: [String] = []
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append("No extractable text. OCR is not implemented in this diagnostic yet.")
        }
        if text.count > Self.maximumCharacters {
            issues.append("Document exceeds the diagnostic context limit. No text was silently truncated; long-document analysis is not implemented yet.")
        }
        if allowedNotebooks.isEmpty || allowedNotebooks.count > 100 ||
            allowedNotebooks.contains(where: { $0.isEmpty || $0.count > 100 }) {
            issues.append("A bounded list of existing notebook choices is required.")
        }
        return issues
    }
}
