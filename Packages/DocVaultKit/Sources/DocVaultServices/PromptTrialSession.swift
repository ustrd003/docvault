import Foundation
import DocVaultCore

public enum PromptTrialChoice: String, CaseIterable, Sendable, Identifiable {
    case factory = "Factory defaults", saved = "Saved instructions", draft = "Unsaved edits"
    public var id: String { rawValue }
    public func resolve(saved: AIInstructionSnapshot?, draft: AIInstructionConfiguration?) throws -> AIInstructionSnapshot {
        switch self {
        case .factory: return try AIInstructionIdentity.factorySnapshot()
        case .saved: guard let saved else { throw AIConfigurationError.invalidExisting }; return saved
        case .draft:
            guard var draft else { throw AIConfigurationError.invalidExisting }
            draft.revisionID = UUID(); draft.modifiedAt = Date(); draft.effectiveFingerprint = nil
            return try AIInstructionIdentity.snapshot(draft, factory: AIFactoryInstructions.load())
        }
    }
}

public enum PromptTrialError: Error, LocalizedError {
    case busy, incompleteExtraction, unavailable, sourceChanged
    public var errorDescription: String? {
        switch self {
        case .busy: "A test is already running. Cancel it or wait for completion."
        case .incompleteExtraction: "Extraction is incomplete or has no usable text. No analysis was submitted."
        case .unavailable: "The on-device model is unavailable. Existing results and instruction edits were retained."
        case .sourceChanged: "The PDF changed during testing. Select it again to start a new comparison."
        }
    }
}

public struct PromptTrialResult: Sendable {
    public let id: UUID
    public let label: String
    public let sourceName: String
    public let sourceSHA256: String
    public let instructions: AIInstructionProvenance
    public let notebooks: [NotebookChoice]
    public let mode: AnalysisMode
    public let run: AnalysisRun
    public let seconds: Double
    public let extractionSeconds: Double
    public var fields: [(String, String)] {
        let filing = run.filing
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let metadata = filing.flatMap { try? encoder.encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? "No filing metadata"
        let evidence = run.chunks.flatMap { $0.result?.findings ?? [] } + (run.filenameReview?.evidence ?? [])
        let excerpts = evidence.map { "\($0.field): \($0.value) · Page \($0.page) · \($0.disposition.rawValue)\n\($0.excerpt ?? "No excerpt")\nValidation: \($0.validation.map { String(describing: $0.match) } ?? "Not matched")" }.joined(separator: "\n\n")
        let warnings = run.warnings + run.chunks.compactMap(\.warning)
        return [
            ("Filename", filing?.filename ?? "No suggestion"),
            ("Notebook", notebooks.first { $0.id == filing?.notebookID }?.name ?? "Unassigned"),
            ("Tags", filing?.tags.joined(separator: ", ") ?? "None"),
            ("Summary", filing?.summary ?? "No summary"),
            ("Extracted metadata", metadata),
            ("Evidence", excerpts.isEmpty ? "No supported findings" : excerpts),
            ("Warnings", warnings.isEmpty ? "None recorded; review still required" : warnings.joined(separator: "\n")),
            ("Coverage", run.coverage.label + "\nAnalyzed pages: " + run.coverage.analyzedPages.map(String.init).joined(separator: ", ") + "\n" + run.status.rawValue),
            ("Processing", String(format: "%.2f seconds · %d AI requests\nExtraction %.2f seconds (shared)", seconds, run.requestCount, extractionSeconds))
        ]
    }
}

/// Read-only trial state: no library/store/checkpoint/configuration-writing capability. All derived data stays in memory.
public actor PromptTrialSession {
    private let url: URL
    private let notebooks: [NotebookChoice]
    private let catalogRevision: UUID?
    private let tags: AITagContext?
    private let configuration: ExtractionConfiguration
    private var extraction: ExtractedPDF?
    private var sourceHash: String?
    private var busy = false
    public init(url: URL, notebooks: [NotebookChoice], catalogRevision: UUID? = nil,
                cachedExtraction: ExtractedPDF? = nil, configuration: ExtractionConfiguration = .init(), tags: AITagContext? = nil) {
        self.url = url; self.notebooks = notebooks; self.catalogRevision = catalogRevision
        self.configuration = configuration; self.tags = tags; extraction = cachedExtraction
    }
    public func run(instructions: AIInstructionSnapshot, label: String, mode: AnalysisMode = .quick,
                    provider: any PageAnalysisProvider = AppleLocalAIProvider(), cancellation: ExtractionCancellation = .init(),
                    extractionProgress: (@Sendable (ExtractionProgress) -> Void)? = nil,
                    analysisProgress: (@Sendable (AnalysisProgress) -> Void)? = nil) async throws -> PromptTrialResult {
        guard !busy else { throw PromptTrialError.busy }
        busy = true; defer { busy = false }
        try Task.checkCancellation()
        guard !cancellation.isCancelled else { throw CancellationError() }
        try instructions.configuration.validate(factory: instructions.factory)
        guard await provider.readiness().isAvailable else { throw PromptTrialError.unavailable }
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attributes.isRegularFile == true else { throw PDFExtractionError.unreadable }
        guard (attributes.fileSize ?? Int.max) <= 50 * 1024 * 1024 else { throw PDFExtractionError.oversized }
        let hash = try LocalLibraryStore.checksum(of: url)
        if let sourceHash, sourceHash != hash { throw PromptTrialError.sourceChanged }
        sourceHash = hash
        let compatible = extraction.map { $0.sourceSHA256 == hash && $0.configuration == configuration && $0.engine == VisionOCRRecognizer.engineSignature && $0.status == .completed } ?? false
        if !compatible {
            extraction = try await PDFTextExtractor.extract(from: url, configuration: configuration, cancellation: cancellation, progress: extractionProgress)
        }
        guard let extraction else { throw PromptTrialError.incompleteExtraction }
        guard !cancellation.isCancelled, !Task.isCancelled else { throw CancellationError() }
        guard extraction.hasUsableText, !extraction.hasIncompletePages else { throw PromptTrialError.incompleteExtraction }
        let start = Date(), trialID = UUID()
        let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: extraction, documentID: trialID,
            sourceSHA256: hash, extractionArtifact: "in-memory prompt trial", extractionSHA256: hash,
            mode: mode, notebooks: notebooks, notebookCatalogRevision: catalogRevision, instructions: instructions, tags: tags,
            cancellation: cancellation, progress: analysisProgress)
        guard try LocalLibraryStore.checksum(of: url) == hash else { throw PromptTrialError.sourceChanged }
        guard !cancellation.isCancelled, !Task.isCancelled, run.status != .cancelled else { throw CancellationError() }
        return .init(id: trialID, label: label, sourceName: url.lastPathComponent, sourceSHA256: hash,
                     instructions: instructions.provenance, notebooks: notebooks, mode: mode, run: run,
                     seconds: Date().timeIntervalSince(start), extractionSeconds: extraction.durationSeconds ?? 0)
    }
    public func clear() { extraction = nil; sourceHash = nil }
}
