import Foundation

public enum ProcessingStatus: String, Codable, CaseIterable, Sendable {
    case pendingImport, readyForAnalysis, processing, awaitingReview, approved, failed, cancelled, trashed
    public var label: String {
        switch self {
        case .pendingImport: "Pending import"
        case .readyForAnalysis: "Ready for analysis"
        case .processing: "Processing"
        case .awaitingReview: "Awaiting review"
        case .approved: "Approved"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        case .trashed: "Trash"
        }
    }
}

public struct DocumentDate: Codable, Equatable, Sendable {
    public enum Precision: String, Codable, CaseIterable, Sendable { case year, month, day }
    public var value: String
    public var precision: Precision
    public init(value: String, precision: Precision) { self.value = value; self.precision = precision }
    public var isValid: Bool {
        let pattern: String
        switch precision {
        case .year: pattern = #"^[0-9]{4}$"#
        case .month: pattern = #"^[0-9]{4}-(0[1-9]|1[0-2])$"#
        case .day: pattern = #"^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$"#
        }
        guard value.range(of: pattern, options: .regularExpression) != nil else { return false }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard let year = parts.first, year > 0 else { return false }
        if precision != .day { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: year, month: parts[1], day: parts[2])
        guard let date = calendar.date(from: components) else { return false }
        return calendar.dateComponents([.year, .month, .day], from: date) == components
    }
}

public struct MonetaryAmount: Codable, Equatable, Sendable {
    /// Decimal string preserves precision independent of JSON floating-point implementations.
    public var value: String
    public var currency: String?
    public init(value: String, currency: String?) { self.value = value; self.currency = currency }
    public var isValid: Bool {
        value.range(of: #"^-?[0-9]{1,18}(\.[0-9]{1,6})?$"#, options: .regularExpression) != nil &&
        (currency == nil || currency!.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil)
    }
}

public struct FilingMetadata: Codable, Equatable, Sendable {
    public var filename: String
    public var title: String?
    public var documentType: String?
    public var documentDate: DocumentDate?
    public var billingPeriod: String?
    public var notebookID: UUID?
    public var tags: [String]
    public var tagIDs: [UUID?]?
    public var merchant: String?
    public var amount: MonetaryAmount?
    public var summary: String?
    public init(filename: String, title: String? = nil, documentType: String? = nil,
                documentDate: DocumentDate? = nil, billingPeriod: String? = nil, notebookID: UUID? = nil,
                tags: [String] = [], merchant: String? = nil, amount: MonetaryAmount? = nil, summary: String? = nil) {
        self.filename = filename; self.title = title; self.documentType = documentType
        self.documentDate = documentDate; self.billingPeriod = billingPeriod; self.notebookID = notebookID
        self.tags = tags; self.merchant = merchant; self.amount = amount; self.summary = summary
    }
    public var validationIssues: [String] {
        var issues: [String] = []
        if filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { issues.append("Enter a descriptive filename.") }
        if let documentDate, !documentDate.isValid { issues.append("Document date does not match its precision or is invalid.") }
        if let billingPeriod, !DocumentDate(value: billingPeriod, precision: .month).isValid { issues.append("Billing period must be YYYY-MM, or empty when unknown.") }
        if let amount, !amount.isValid { issues.append("Amount must be decimal text and currency, when known, a three-letter code.") }
        if tags.count > 100 || tags.contains(where: { $0.count > 100 }) { issues.append("Too many tags or a tag is too long.") }
        return issues
    }
}

public struct NotebookChoice: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let path: String?
    public var classificationName: String { path ?? name }
    public init(id: UUID, name: String, path: String? = nil) { self.id = id; self.name = name; self.path = path }
}

/// Explicitly a test-library vocabulary, never the user's migration hierarchy.
public enum DemoNotebooks {
    public static let choices: [NotebookChoice] = [
        .init(id: UUID(uuidString: "1D000000-0000-4000-8000-000000000001")!, name: "Bills 2026"),
        .init(id: UUID(uuidString: "1D000000-0000-4000-8000-000000000002")!, name: "Receipts"),
        .init(id: UUID(uuidString: "1D000000-0000-4000-8000-000000000003")!, name: "Owner's Manuals")
    ]
}

public struct AIProviderInformation: Codable, Equatable, Sendable {
    public let name: String
    public let onDevice: Bool
    public let generatedAt: Date?
    public let durationSeconds: Double?
    public init(name: String, onDevice: Bool, generatedAt: Date?, durationSeconds: Double?) {
        self.name = name; self.onDevice = onDevice; self.generatedAt = generatedAt; self.durationSeconds = durationSeconds
    }
}

public struct RevisionInformation: Codable, Equatable, Sendable {
    public var id: UUID
    public var parentID: UUID?
    public var number: Int
    public init(id: UUID = UUID(), parentID: UUID? = nil, number: Int = 1) {
        self.id = id; self.parentID = parentID; self.number = number
    }
}

public struct DocumentMetadata: Identifiable, Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2
    public var schemaVersion: Int = currentSchemaVersion
    public let id: UUID
    public let originalFilename: String
    public let sourceFormat: String
    public let fileSize: Int64
    public let sha256: String
    public let importSource: String
    public let importedAt: Date
    public let createdAt: Date
    public var modifiedAt: Date
    public var revision: RevisionInformation
    public var status: ProcessingStatus
    public var storedFilePath: String
    public var extractedTextPath: String?
    public var extractedTextSHA256: String?
    public var extractionSummary: ExtractionSummary?
    public var extractionConfiguration: ExtractionConfiguration?
    public var analysisPath: String?
    public var analysisSHA256: String?
    public var analysisCoverage: AnalysisCoverage?
    public var aiExtractionSHA256: String?
    public var suggested: FilingMetadata?
    public var reviewDraft: FilingMetadata?
    public var approved: FilingMetadata?
    public var aiProvider: AIProviderInformation?
    public var evidence: [SupportingEvidence]
    public var reviewWarnings: [String]
    public var failureCode: String?
    public var aiTagCatalogRevision: UUID?
    public var aiInstructions: AIInstructionProvenance?
    public var publication: DocumentPublicationReference?
    public var processingDeviceID: UUID?
    public var processingDiagnostic: ProcessingDiagnostic?
    public var note: NoteContentReference?
    public var preparation: PDFPreparationProvenance?
    public var migration: ENEXMigrationProvenance?
    public var notebookAssignmentHistory: [NotebookAssignmentChange]?

    public init(id: UUID = UUID(), originalFilename: String, sourceFormat: String, fileSize: Int64,
                sha256: String, importSource: String, now: Date = Date(), originalCreatedAt:Date? = nil, originalModifiedAt:Date? = nil) {
        self.id = id; self.originalFilename = originalFilename; self.sourceFormat = sourceFormat
        self.fileSize = fileSize; self.sha256 = sha256; self.importSource = importSource
        importedAt = now; createdAt = originalCreatedAt ?? now; modifiedAt = originalModifiedAt ?? now; revision = .init()
        status = .pendingImport; storedFilePath = "original.pdf"; evidence = []; reviewWarnings = []
    }
    public mutating func recordRevision(now: Date = Date(), preservingModifiedAt:Bool = false) {
        revision = .init(parentID: revision.id, number: revision.number + 1)
        if !preservingModifiedAt { modifiedAt = now }
    }
    public var displayTitle: String { approved?.title ?? reviewDraft?.title ?? suggested?.title ?? originalFilename }
    public var editableFields: FilingMetadata {
        reviewDraft ?? suggested ?? FilingMetadata(filename: FilenamePolicy.sanitize(originalFilename, fileExtension: sourceFormat),
            title: (originalFilename as NSString).deletingPathExtension)
    }
}

public enum MetadataCodingError: Error, Equatable { case unsupportedSchema(Int), invalidRecord }

public enum MetadataCodec {
    public static func encode(_ metadata: DocumentMetadata) throws -> Data {
        guard [1,2,3].contains(metadata.schemaVersion), metadata.publication == nil || [2,3].contains(metadata.schemaVersion) else { throw MetadataCodingError.unsupportedSchema(metadata.schemaVersion) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(metadata)
    }
    public static func decode(_ data: Data) throws -> DocumentMetadata {
        struct Header: Decodable { let schemaVersion: Int }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let version = try decoder.decode(Header.self, from: data).schemaVersion
        guard [1,2,3].contains(version) else { throw MetadataCodingError.unsupportedSchema(version) }
        let value = try decoder.decode(DocumentMetadata.self, from: data)
        guard value.fileSize >= 0, value.sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              value.revision.number > 0, value.revision.number < Int.max, (value.sourceFormat == "pdf" || (value.sourceFormat == "enml" && value.migration?.schemaVersion == 1) || (value.sourceFormat == "txt" && [1,2].contains(value.note?.schemaVersion ?? 0))) else { throw MetadataCodingError.invalidRecord }
        if value.note?.schemaVersion == 2, version != 3 { throw MetadataCodingError.invalidRecord }
        if version == 3, value.note == nil { throw MetadataCodingError.invalidRecord }
        if let hash = value.extractedTextSHA256, hash.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) == nil { throw MetadataCodingError.invalidRecord }
        return value
    }
}


public enum OriginalNoteDates {
    public static func parse(_ source:String) -> Date? {
        guard source.range(of:"^[0-9]{8}T[0-9]{6}Z$",options:.regularExpression) != nil else { return nil }
        let a=Array(source)
        let iso=String(a[0..<4])+"-"+String(a[4..<6])+"-"+String(a[6..<8])+"T"+String(a[9..<11])+":"+String(a[11..<13])+":"+String(a[13..<15])+"Z"
        guard let date=try? Date(iso,strategy:.iso8601) else { return nil }
        var calendar=Calendar(identifier:.gregorian); calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let c=calendar.dateComponents([.year,.month,.day,.hour,.minute,.second],from:date)
        guard c.year == Int(String(a[0..<4])), c.month == Int(String(a[4..<6])), c.day == Int(String(a[6..<8])), c.hour == Int(String(a[9..<11])), c.minute == Int(String(a[11..<13])), c.second == Int(String(a[13..<15])) else { return nil }
        return date
    }
}
public extension DocumentMetadata {
    /// Legacy migrations kept source timestamps portably even when typed dates used import time.
    var contentCreatedAt:Date { migration.flatMap { OriginalNoteDates.parse($0.sourceCreated) } ?? createdAt }
    var contentModifiedAt:Date { note == nil ? (migration.flatMap { OriginalNoteDates.parse($0.sourceUpdated) } ?? modifiedAt) : modifiedAt }
}
