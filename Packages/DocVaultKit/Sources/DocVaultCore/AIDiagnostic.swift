import Foundation

public struct ModelReadiness: Codable, Equatable, Sendable {
    public let isAvailable: Bool
    public let message: String
    public init(isAvailable: Bool, message: String) {
        self.isAvailable = isAvailable
        self.message = message
    }
}

/// Diagnostic suggestions only. These are never approved or persisted as document metadata.
public struct MetadataSuggestion: Codable, Equatable, Sendable {
    public var filename: String
    public var documentType: String
    public var billingPeriod: String?
    public var notebook: String
    public var tags: [String]
    public var summary: String
    public var billingPeriodEvidence: String?

    public init(filename: String, documentType: String, billingPeriod: String?, notebook: String,
                tags: [String], summary: String, billingPeriodEvidence: String?) {
        self.filename = filename; self.documentType = documentType
        self.billingPeriod = billingPeriod; self.notebook = notebook
        self.tags = tags; self.summary = summary; self.billingPeriodEvidence = billingPeriodEvidence
    }

    public func validationIssues(source: String, allowedNotebooks: [String]) -> [String] {
        var issues: [String] = []
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed != filename || filename.count > 180 ||
            filename.contains("/") || filename.contains("\\") || filename.contains(":") ||
            filename.hasPrefix(".") || filename.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) ||
            !filename.lowercased().hasSuffix(".pdf") {
            issues.append("Filename must be a safe, visible PDF basename of at most 180 characters.")
        }
        if documentType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || documentType.count > 100 {
            issues.append("Document type is missing or too long.")
        }
        if !allowedNotebooks.contains(notebook) { issues.append("Notebook must be an existing allowed notebook.") }
        if tags.count > 12 || tags.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.count > 60 }) {
            issues.append("Tags must contain at most 12 nonempty values of at most 60 characters.")
        }
        if summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || summary.count > 1500 {
            issues.append("Summary is missing or too long.")
        }
        if let period = billingPeriod, period.range(of: #"^\d{4}-(0[1-9]|1[0-2])$"#, options: .regularExpression) == nil {
            issues.append("Billing period must be YYYY-MM or absent.")
        }
        if let evidence = billingPeriodEvidence {
            if evidence.isEmpty || evidence.count > 300 || !source.contains(evidence) {
                issues.append("Billing-period evidence must be a short verbatim source excerpt.")
            }
        }
        if billingPeriod != nil && billingPeriodEvidence == nil { issues.append("Billing period has no supporting excerpt.") }
        return issues
    }
}

public enum SyntheticBill {
    public static let allowedNotebooks = ["Bills 2026", "Receipts", "Owner's Manuals"]
    public static let text = """
    SYNTHETIC TEST DOCUMENT — FICTIONAL DATA ONLY
    Page 1
    Clearbrook Example Water Utility
    Customer: Morgan Example
    Service address: 123 Fictional Lane, Sampletown, ZZ 00000
    Account: DEMO-000123
    Document type: Water Bill
    Billing period: June 2026
    Service period: June 1, 2026 through June 30, 2026
    Statement date: July 2, 2026
    Amount due: USD 42.75
    Due date: July 20, 2026
    Water usage: 3,000 gallons
    """

    /// Ground-truth checks for this fixed fixture, not a general document validator.
    public static func evaluationIssues(_ value: MetadataSuggestion) -> [String] {
        var issues = value.validationIssues(source: text, allowedNotebooks: allowedNotebooks)
        if value.billingPeriod != "2026-06" { issues.append("Synthetic evaluation: expected June 2026 billing period, distinct from July statement date.") }
        if value.notebook != "Bills 2026" { issues.append("Synthetic evaluation: expected Bills 2026 notebook.") }
        if !value.documentType.lowercased().contains("water") || !value.documentType.lowercased().contains("bill") {
            issues.append("Synthetic evaluation: expected water bill document type.")
        }
        if !value.filename.lowercased().contains("water") || !value.filename.contains("2026") ||
            !(value.filename.lowercased().contains("june") || value.filename.contains("2026-06")) {
            issues.append("Synthetic evaluation: filename should identify the water bill and June 2026.")
        }
        if let evidence = value.billingPeriodEvidence,
            !(evidence.contains("June 2026") || evidence.contains("June 1, 2026 through June 30, 2026")) {
            issues.append("Synthetic evaluation: excerpt does not support the stated billing month.")
        }
        return issues
    }
}

public struct DiagnosticReport: Codable, Sendable {
    public let provider: String
    public let readiness: ModelReadiness
    public let suggestion: MetadataSuggestion?
    public let issues: [String]
    public let durationSeconds: Double?
    public let outcome: String
    public init(readiness: ModelReadiness, suggestion: MetadataSuggestion? = nil, issues: [String] = [],
                durationSeconds: Double? = nil, outcome: String) {
        self.provider = "Apple SystemLanguageModel (on-device only)"
        self.readiness = readiness; self.suggestion = suggestion; self.issues = issues
        self.durationSeconds = durationSeconds; self.outcome = outcome
    }
}

public protocol LocalAIProvider: Sendable {
    func readiness() async -> ModelReadiness
    func runSyntheticDiagnostic() async -> DiagnosticReport
}
