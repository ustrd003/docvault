import Foundation

public struct SourceTextPage: Codable, Equatable, Sendable {
    public let number: Int
    public let text: String
    public var method: ExtractionMethod
    public var status: ExtractionPageStatus
    public var warnings: [String]
    public var nativeQuality: TextQualityAssessment?
    public var nativeDurationSeconds: Double?
    public var ocrDurationSeconds: Double?
    public var extractedAt: Date?
    public var recognitionLanguages: [String]?
    public var meanRecognitionConfidence: Double?
    public var renderWidth: Int?
    public var renderHeight: Int?
    public var appliedOCROrientation: String?
    public var visualAssessment: PageVisualAssessment?
    public var suggestedPreviewRotation: Int?
    public init(number: Int, text: String, method: ExtractionMethod = .nativeText, status: ExtractionPageStatus? = nil, warnings: [String] = []) {
        self.number = number; self.text = text; self.method = method
        self.status = status ?? (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .skipped : .completed)
        self.warnings = warnings
    }
    enum CodingKeys: String, CodingKey { case number, text, method, status, warnings, nativeQuality, nativeDurationSeconds, ocrDurationSeconds, extractedAt, recognitionLanguages, meanRecognitionConfidence, renderWidth, renderHeight, appliedOCROrientation, visualAssessment, suggestedPreviewRotation }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        number = try c.decode(Int.self, forKey: .number); text = try c.decode(String.self, forKey: .text)
        method = try c.decodeIfPresent(ExtractionMethod.self, forKey: .method) ?? .nativeText
        status = try c.decodeIfPresent(ExtractionPageStatus.self, forKey: .status) ?? (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .skipped : .completed)
        warnings = try c.decodeIfPresent([String].self, forKey: .warnings) ?? []
        nativeQuality = try c.decodeIfPresent(TextQualityAssessment.self, forKey: .nativeQuality)
        nativeDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .nativeDurationSeconds); ocrDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .ocrDurationSeconds)
        extractedAt = try c.decodeIfPresent(Date.self, forKey: .extractedAt); recognitionLanguages = try c.decodeIfPresent([String].self, forKey: .recognitionLanguages)
        meanRecognitionConfidence = try c.decodeIfPresent(Double.self, forKey: .meanRecognitionConfidence)
        renderWidth = try c.decodeIfPresent(Int.self, forKey: .renderWidth); renderHeight = try c.decodeIfPresent(Int.self, forKey: .renderHeight)
        appliedOCROrientation = try c.decodeIfPresent(String.self, forKey: .appliedOCROrientation)
        visualAssessment = try c.decodeIfPresent(PageVisualAssessment.self, forKey:.visualAssessment)
        suggestedPreviewRotation = try c.decodeIfPresent(Int.self, forKey:.suggestedPreviewRotation)
    }
}

public enum EvidenceMatch: String, Codable, Sendable { case exact, whitespaceNormalized, unverified, missing }
public enum EvidenceDisposition: String, Codable, Sendable { case explicit, inferred, missing, ambiguous }

public struct EvidenceValidation: Codable, Equatable, Sendable {
    public let match: EvidenceMatch
    public let matchingPages: [Int]
    public let warning: String?
    public var sourceMethods: [ExtractionMethod]? = nil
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
        let usablePages = pages.filter { $0.status == .completed }
        let exact = usablePages.filter { $0.text.contains(excerpt) }.map(\.number)
        let normalized = normalizeWhitespace(excerpt)
        let matches = exact.isEmpty ? usablePages.filter { normalizeWhitespace($0.text).contains(normalized) }.map(\.number) : exact
        if let claimedPage, !matches.contains(claimedPage) {
            return .init(match: .unverified, matchingPages: matches, warning: "The claimed page does not contain this excerpt. Verify the page and text.")
        }
        guard !matches.isEmpty else {
            return .init(match: .unverified, matchingPages: [], warning: "Excerpt is not source-matched. It may be paraphrased, incomplete or unsupported; compare with the PDF.")
        }
        var result = EvidenceValidation(match: exact.isEmpty ? .whitespaceNormalized : .exact, matchingPages: matches, warning: nil)
        result.sourceMethods = Array(Set(usablePages.filter { matches.contains($0.number) }.map { $0.method.rawValue })).sorted().compactMap(ExtractionMethod.init(rawValue:))
        return result
    }
}
