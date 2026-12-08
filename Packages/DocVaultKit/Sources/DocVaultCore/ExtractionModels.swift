import Foundation

public enum ExtractionMode: String, Codable, CaseIterable, Sendable {
    case automatic, existingTextOnly, forceOCR
    public var label: String {
        switch self { case .automatic: "Automatic"; case .existingTextOnly: "Existing text only"; case .forceOCR: "Force OCR" }
    }
}
public enum ExtractionMethod: String, Codable, Sendable { case nativeText, ocr, none }
public enum ExtractionPageStatus: String, Codable, Sendable { case pending, completed, blank, skipped, failed, cancelled }
public enum ExtractionStatus: String, Codable, Sendable { case processing, completed, partial, cancelled }

public struct ExtractionConfiguration: Codable, Equatable, Sendable {
    public var mode: ExtractionMode
    public var recognitionLanguages: [String]
    public var renderDPI: Int
    public var maximumPixelDimension: Int
    public let qualityHeuristicsVersion: Int
    public init(mode: ExtractionMode = .automatic, recognitionLanguages: [String] = ["en-US"], renderDPI: Int = 200, maximumPixelDimension: Int = 2400) {
        self.mode = mode; self.recognitionLanguages = recognitionLanguages; self.renderDPI = renderDPI
        self.maximumPixelDimension = maximumPixelDimension; qualityHeuristicsVersion = 2
    }
    public var isValid: Bool {
        (72...300).contains(renderDPI) && (600...3200).contains(maximumPixelDimension) &&
        !recognitionLanguages.isEmpty && recognitionLanguages.count <= 8 &&
        recognitionLanguages.allSatisfy { !$0.isEmpty && $0.count <= 32 }
    }
}

public struct TextQualityAssessment: Codable, Equatable, Sendable {
    public let isUsable: Bool
    public let meaningfulCharacters: Int
    public let reasons: [String]
    public static func assess(_ text: String) -> Self {
        let scalars = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
        let meaningful = scalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        guard !scalars.isEmpty else { return .init(isUsable: false, meaningfulCharacters: 0, reasons: ["No existing text."]) }
        var reasons: [String] = []
        if meaningful < 12 { reasons.append("Very little meaningful text.") }
        let invalid = scalars.filter { $0 == "\u{FFFD}" || CharacterSet.controlCharacters.contains($0) }.count
        if Double(invalid) / Double(scalars.count) > 0.02 { reasons.append("Replacement/control characters suggest a damaged text layer.") }
        if Double(meaningful) / Double(scalars.count) < 0.45 { reasons.append("Low proportion of letters and digits.") }
        let tokens = text.split(whereSeparator: { $0.isWhitespace })
        if tokens.count >= 12 && Double(tokens.filter { $0.count == 1 }.count) / Double(tokens.count) > 0.7 { reasons.append("Mostly isolated glyphs.") }
        if scalars.count >= 24 {
            let frequencies = Dictionary(grouping: scalars, by: { $0 }).values.map(\.count)
            if Double(frequencies.max() ?? 0) / Double(scalars.count) > 0.5 { reasons.append("Excessively repeated characters.") }
        }
        return .init(isUsable: reasons.isEmpty, meaningfulCharacters: meaningful, reasons: reasons)
    }
}

public struct ExtractionProgress: Sendable {
    public let pageNumber: Int
    public let totalPages: Int
    public let completedPages: Int
    public let stage: String
    public let nativePages: Int
    public let ocrPages: Int
    public let failedOrSkippedPages: Int
    public var fraction: Double { totalPages == 0 ? 0 : Double(completedPages) / Double(totalPages) }
    public init(pageNumber: Int, totalPages: Int, pages: [SourceTextPage], stage: String) {
        self.pageNumber = pageNumber; self.totalPages = totalPages; self.stage = stage
        completedPages = pages.filter { $0.status != .pending && $0.status != .cancelled }.count
        nativePages = pages.filter { $0.method == .nativeText && $0.status == .completed }.count
        ocrPages = pages.filter { $0.method == .ocr && $0.status == .completed }.count
        failedOrSkippedPages = pages.filter { $0.status == .failed || $0.status == .skipped }.count
    }
}

public struct ExtractionSummary: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let mode: ExtractionMode?
    public let status: ExtractionStatus
    public let pageCount: Int
    public let processedPages: Int
    public let nativePages: Int
    public let ocrPages: Int
    public let failedOrSkippedPages: Int
    public let durationSeconds: Double?
    public static func processing(configuration: ExtractionConfiguration) -> Self {
        .init(schemaVersion: 2, mode: configuration.mode, status: .processing, pageCount: 0, processedPages: 0,
            nativePages: 0, ocrPages: 0, failedOrSkippedPages: 0, durationSeconds: nil)
    }
    public func replacingStatus(_ status: ExtractionStatus) -> Self {
        .init(schemaVersion: schemaVersion, mode: mode, status: status, pageCount: pageCount, processedPages: processedPages,
            nativePages: nativePages, ocrPages: ocrPages, failedOrSkippedPages: failedOrSkippedPages, durationSeconds: durationSeconds)
    }
}

public enum ExtractionCodingError: Error { case unsupportedSchema(Int) }

/// Separate portable derived artifact; metadata contains only its path, hash and compact summary.
public struct DocumentExtractionResult: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var documentID: UUID?
    public var sourceSHA256: String?
    public var configuration: ExtractionConfiguration?
    public var engine: String?
    public var startedAt: Date?
    public var finishedAt: Date?
    public var durationSeconds: Double?
    public var nativeDurationSeconds: Double?
    public var ocrDurationSeconds: Double?
    public var status: ExtractionStatus
    public var warnings: [String]
    public let pages: [SourceTextPage]
    public init(pages: [SourceTextPage]) {
        schemaVersion = 1; status = pages.contains { $0.status != .completed && $0.status != .blank } ? .partial : .completed
        warnings = []; self.pages = pages
    }
    public init(documentID: UUID?, sourceSHA256: String, configuration: ExtractionConfiguration, engine: String,
                pages: [SourceTextPage], startedAt: Date, durationSeconds: Double, status: ExtractionStatus, warnings: [String]) {
        schemaVersion = 2; self.documentID = documentID; self.sourceSHA256 = sourceSHA256
        self.configuration = configuration; self.engine = engine; self.pages = pages; self.startedAt = startedAt
        finishedAt = status == .processing ? nil : Date(); self.durationSeconds = durationSeconds; self.status = status; self.warnings = warnings
        nativeDurationSeconds = pages.compactMap(\.nativeDurationSeconds).reduce(0, +)
        ocrDurationSeconds = pages.compactMap(\.ocrDurationSeconds).reduce(0, +)
    }
    public var text: String {
        pages.map { page in
            let usable = page.status == .completed || page.status == .blank
            return "Page \(page.number) [\(page.method.rawValue); \(page.status.rawValue)]\n" + (usable ? page.text : "[No usable extraction for this page]")
        }.joined(separator: "\n\n")
    }
    public var pagesWithoutText: [Int] { pages.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.number) }
    public var hasIncompletePages: Bool { pages.contains { ![.completed, .blank].contains($0.status) } }
    public var hasUsableText: Bool { pages.contains { $0.status == .completed && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    public var summary: ExtractionSummary {
        let progress = ExtractionProgress(pageNumber: pages.count, totalPages: pages.count, pages: pages, stage: "")
        return .init(schemaVersion: schemaVersion, mode: configuration?.mode, status: status, pageCount: pages.count,
            processedPages: progress.completedPages, nativePages: progress.nativePages, ocrPages: progress.ocrPages,
            failedOrSkippedPages: progress.failedOrSkippedPages, durationSeconds: durationSeconds)
    }
    public func isReusable(documentID: UUID, sourceSHA256: String, configuration: ExtractionConfiguration, engine: String) -> Bool {
        schemaVersion == 2 && self.documentID == documentID && self.sourceSHA256 == sourceSHA256 &&
        self.configuration == configuration && self.engine == engine && status == .completed && !hasIncompletePages
    }
    enum CodingKeys: String, CodingKey { case schemaVersion, documentID, sourceSHA256, configuration, engine, startedAt, finishedAt, durationSeconds, nativeDurationSeconds, ocrDurationSeconds, status, warnings, pages }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        guard (1...2).contains(schemaVersion) else { throw ExtractionCodingError.unsupportedSchema(schemaVersion) }
        pages = try c.decode([SourceTextPage].self, forKey: .pages)
        documentID = try c.decodeIfPresent(UUID.self, forKey: .documentID); sourceSHA256 = try c.decodeIfPresent(String.self, forKey: .sourceSHA256)
        configuration = try c.decodeIfPresent(ExtractionConfiguration.self, forKey: .configuration); engine = try c.decodeIfPresent(String.self, forKey: .engine)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt); finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        nativeDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .nativeDurationSeconds); ocrDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .ocrDurationSeconds)
        status = try c.decodeIfPresent(ExtractionStatus.self, forKey: .status) ?? (pages.contains { ![.completed, .blank].contains($0.status) } ? .partial : .completed)
        warnings = try c.decodeIfPresent([String].self, forKey: .warnings) ?? ["Legacy native-text artifact. Rerun extraction to add OCR diagnostics."]
    }
}

/// A bounded plan, not a silent subset or an automatic multi-pass summary.
public struct PageAwareContextPlan: Sendable {
    public let pageGroups: [[Int]]
    public let oversizedPages: [Int]
    public let fitsSingleRequest: Bool
    public init(extraction: DocumentExtractionResult, characterLimit: Int = DocumentAnalysisInput.maximumCharacters) {
        var groups: [[Int]] = []; var current: [Int] = []; var size = 0; var oversized: [Int] = []
        for page in extraction.pages where page.status == .completed {
            let count = page.text.count + 80
            if count > characterLimit { oversized.append(page.number); continue }
            if size + count > characterLimit { if !current.isEmpty { groups.append(current) }; current = []; size = 0 }
            current.append(page.number); size += count
        }
        if !current.isEmpty { groups.append(current) }
        pageGroups = groups; oversizedPages = oversized; fitsSingleRequest = extraction.text.count <= characterLimit
    }
}

public enum ExtractionCodec {
    public static func encode(_ result: DocumentExtractionResult) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(result)
    }
    public static func decode(_ data: Data) throws -> DocumentExtractionResult {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DocumentExtractionResult.self, from: data)
    }
}
