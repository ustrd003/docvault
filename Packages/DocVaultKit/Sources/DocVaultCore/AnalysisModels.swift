import Foundation

public enum AnalysisMode: String, Codable, CaseIterable, Sendable {
    case quick, deep
    public var label: String { self == .quick ? "Quick Analysis" : "Deep Analysis" }
}
public enum AnalysisCompletion: String, Codable, Sendable { case processing, completed, partial, cancelled, unavailable }
public struct AnalysisBudget: Codable, Equatable, Sendable {
    public let contextTokens: Int
    public let instructionTokens: Int
    public let schemaTokens: Int
    public let outputTokens: Int
    public let marginTokens: Int
    public let countingMethod: String
    public var maximumPromptTokens: Int { contextTokens - instructionTokens - schemaTokens - outputTokens - marginTokens }
    public init(contextTokens: Int = 4096, instructionTokens: Int = 500, schemaTokens: Int = 1000,
                outputTokens: Int = 900, marginTokens: Int = 256, countingMethod: String = "conservative UTF-8 estimate") {
        self.contextTokens = contextTokens; self.instructionTokens = instructionTokens; self.schemaTokens = schemaTokens
        self.outputTokens = outputTokens; self.marginTokens = marginTokens; self.countingMethod = countingMethod
    }
}
public struct AnalysisSlice: Codable, Equatable, Sendable {
    public let page: Int
    public let start: Int
    public let count: Int
    public init(page: Int, start: Int, count: Int) { self.page = page; self.start = start; self.count = count }
    public func text(in pages: [SourceTextPage]) throws -> String {
        guard let source = pages.first(where: { $0.number == page }), source.status == .completed,
              start >= 0, count > 0, start + count <= source.text.count else { throw AnalysisError.invalidSlice }
        return String(source.text.dropFirst(start).prefix(count))
    }
}
public enum AnalysisError: Error { case invalidSlice, budgetTooSmall, invalidCheckpoint, unsupportedSchema, invalidOutput }
public struct AnalysisFinding: Codable, Equatable, Sendable {
    public let field: String
    public let value: String
    public let page: Int
    public let excerpt: String?
    public let disposition: EvidenceDisposition
    public var validation: EvidenceValidation?
    public init(field: String, value: String, page: Int, excerpt: String?, disposition: EvidenceDisposition = .explicit) {
        self.field = field; self.value = value; self.page = page; self.excerpt = excerpt; self.disposition = disposition
    }
}
public struct AnalysisSection: Codable, Equatable, Sendable {
    public let title: String
    public let page: Int
    public let excerpt: String?
    public init(title: String, page: Int, excerpt: String?) { self.title = title; self.page = page; self.excerpt = excerpt }
}
public struct ChunkFindings: Codable, Equatable, Sendable {
    public let identified: Bool
    public let filename: String?
    public let title: String?
    public let documentType: String?
    public let notebook: String?
    public let tags: [String]
    public let summary: String
    public var filenameAlternatives: [String]?
    public var findings: [AnalysisFinding]
    public var sections: [AnalysisSection]
    public init(identified: Bool, filename: String?, title: String? = nil, documentType: String? = nil, notebook: String? = nil,
                tags: [String] = [], summary: String, findings: [AnalysisFinding] = [], sections: [AnalysisSection] = []) {
        self.identified = identified; self.filename = filename; self.title = title; self.documentType = documentType
        self.notebook = notebook; self.tags = tags; self.summary = summary; self.findings = findings; self.sections = sections
    }
}
public struct AnalysisChunk: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case pending, processing, completed, failed }
    public let index: Int
    public let slices: [AnalysisSlice]
    public let promptTokens: Int
    public var status: Status = .pending
    public var result: ChunkFindings?
    public var warning: String?
    public var durationSeconds: Double?
    public init(index: Int, slices: [AnalysisSlice], promptTokens: Int) { self.index = index; self.slices = slices; self.promptTokens = promptTokens }
}
public struct AnalysisConflict: Codable, Equatable, Sendable {
    public let field: String
    public let values: [String]
    public let pages: [Int]
}
public struct AnalysisCoverage: Codable, Equatable, Sendable {
    public let mode: AnalysisMode
    public let status: AnalysisCompletion
    public let totalPages: Int
    public let extractedPages: [Int]
    public let availableTextPages: [Int]
    public let submittedPages: [Int]
    public let analyzedPages: [Int]
    public let omittedPages: [Int]
    public let failedExtractionPages: [Int]
    public let unsuccessfulAnalysisPages: [Int]
    public let requestCount: Int
    public let durationSeconds: Double
    public var label: String { "\(mode.label) — \(analyzedPages.count) of \(totalPages) pages analyzed" }
    public var coversAllAvailableText: Bool { Set(analyzedPages) == Set(availableTextPages) }
}
public struct AnalysisRun: Codable, Equatable, Identifiable, Sendable {
    public var schemaVersion = 1
    public let id: UUID
    public let documentID: UUID
    public let mode: AnalysisMode
    public let sourceSHA256: String
    public let extractionArtifact: String
    public let extractionSHA256: String
    public let policyVersion: String
    public let provider: String
    public let budget: AnalysisBudget
    public let totalPages: Int
    public let extractedPages: [Int]
    public let availableTextPages: [Int]
    public var selectedPages: [Int]
    public var chunks: [AnalysisChunk]
    public var status: AnalysisCompletion = .processing
    public var durationSeconds: Double = 0
    public var requestCount = 0
    public var warnings: [String] = []
    public var conflicts: [AnalysisConflict] = []
    public var filing: FilingMetadata?
    public var filenameAssessment: FilenameAssessment?
    public var filenameReview: FilenameReview?
    public var filenameExpansionPages: [Int]?
    public var tagContext: AITagContext?
    public var aiInstructions: AIInstructionProvenance?
    public var notebookCatalog: [NotebookChoice]?
    public var notebookCatalogRevision: UUID?
    public var comprehensiveSummary: String = ""
    public var createdAt = Date()
    public var modifiedAt = Date()
    public init(id: UUID = UUID(), documentID: UUID, mode: AnalysisMode, sourceSHA256: String, extractionArtifact: String,
                extractionSHA256: String, policyVersion: String, provider: String, budget: AnalysisBudget, extraction: DocumentExtractionResult,
                selectedPages: [Int], chunks: [AnalysisChunk]) {
        self.id = id; self.documentID = documentID; self.mode = mode; self.sourceSHA256 = sourceSHA256
        self.extractionArtifact = extractionArtifact; self.extractionSHA256 = extractionSHA256; self.policyVersion = policyVersion
        self.provider = provider; self.budget = budget; totalPages = extraction.pages.count
        extractedPages = extraction.pages.filter { [.completed, .blank].contains($0.status) }.map(\.number)
        availableTextPages = extraction.pages.filter { $0.status == .completed && !$0.text.isEmpty }.map(\.number)
        self.selectedPages = selectedPages; self.chunks = chunks
    }
    public var coverage: AnalysisCoverage {
        let submitted = Set(chunks.filter { $0.status != .pending }.flatMap { $0.slices.map(\.page) })
        let analyzed = selectedPages.filter { page in
            let related = chunks.filter { $0.slices.contains { $0.page == page } }
            return !related.isEmpty && related.allSatisfy { $0.status == .completed }
        }.sorted()
        return .init(mode: mode, status: status, totalPages: totalPages, extractedPages: extractedPages,
            availableTextPages: availableTextPages, submittedPages: submitted.sorted(), analyzedPages: analyzed,
            omittedPages: (0..<totalPages).map { $0 + 1 }.filter { !submitted.contains($0) },
            failedExtractionPages: (0..<totalPages).map { $0 + 1 }.filter { !extractedPages.contains($0) },
            unsuccessfulAnalysisPages: submitted.filter { !analyzed.contains($0) }.sorted(), requestCount: requestCount, durationSeconds: durationSeconds)
    }
}

public struct AnalysisProgress: Sendable {
    public let isRefiningFilename: Bool
    public let mode: AnalysisMode
    public let completedChunks: Int
    public let plannedChunks: Int
    public let analyzedPages: Int
    public let totalPages: Int
    public init(mode: AnalysisMode, totalPages: Int) {
        isRefiningFilename = false; self.mode = mode; self.totalPages = totalPages; completedChunks = 0; plannedChunks = 0; analyzedPages = 0
    }
    public init(run: AnalysisRun) {
        isRefiningFilename = run.filenameReview?.status == .processing
        mode = run.mode; completedChunks = run.chunks.filter { $0.status == .completed }.count
        plannedChunks = run.chunks.count; analyzedPages = run.coverage.analyzedPages.count; totalPages = run.totalPages
    }
}

public enum AnalysisSelection {
    public static let policyVersion = "page-aware-v2-specific-naming"
    public static func prioritized(_ pages: [SourceTextPage]) -> [Int] {
        let available = pages.filter { $0.status == .completed && !$0.text.isEmpty }.sorted { $0.number < $1.number }
        guard let first = available.first else { return [] }
        let keywords = ["title", "policy number", "account", "amount due", "statement date", "billing period", "merchant", "insurance", "owner", "invoice", "identification", "effective date"]
        let ranked = available.sorted { a,b in
            func score(_ page: SourceTextPage) -> Int { FilenameQuality.identifyingPageScore(page) + keywords.filter { page.text.lowercased().contains($0) }.count }
            return score(a) == score(b) ? a.number < b.number : score(a) > score(b)
        }.map(\.number)
        var result: [Int] = []
        for number in [first.number, available.last!.number] + Array(available.dropFirst().prefix(1).map(\.number)) + ranked {
            if !result.contains(number) { result.append(number) }
        }
        return result
    }
    public static func initialPages(_ pages: [SourceTextPage], mode: AnalysisMode) -> [Int] {
        mode == .deep ? pages.filter { $0.status == .completed && !$0.text.isEmpty }.map(\.number).sorted() : Array(prioritized(pages).prefix(5)).sorted()
    }
}

public enum AnalysisChunkPlanner {
    public static func plan(pages: [SourceTextPage], selected: [Int], budget: AnalysisBudget, startingIndex: Int = 0,
                            countPrompt: @Sendable ([AnalysisSlice]) async throws -> Int) async throws -> [AnalysisChunk] {
        guard budget.maximumPromptTokens >= 128 else { throw AnalysisError.budgetTooSmall }
        var pieces: [AnalysisSlice] = []
        for number in selected.sorted() {
            guard let page = pages.first(where: { $0.number == number }), page.status == .completed else { throw AnalysisError.invalidSlice }
            var pending = [AnalysisSlice(page: number, start: 0, count: page.text.count)]
            while !pending.isEmpty {
                try Task.checkCancellation()
                let slice = pending.removeFirst()
                if try await countPrompt([slice]) <= budget.maximumPromptTokens { pieces.append(slice); continue }
                guard slice.count > 1 else { throw AnalysisError.budgetTooSmall }
                let text = try slice.text(in: pages)
                let midpoint = slice.count / 2
                let near = Array(text).enumerated().filter { abs($0.offset - midpoint) < max(1,slice.count / 8) && $0.element.isWhitespace }.min { abs($0.offset-midpoint) < abs($1.offset-midpoint) }?.offset
                let split = max(1, min(slice.count-1, (near ?? midpoint) + (near == nil ? 0 : 1)))
                pending.insert(contentsOf: [.init(page: number, start: slice.start, count: split), .init(page: number, start: slice.start + split, count: slice.count - split)], at: 0)
            }
        }
        var chunks: [AnalysisChunk] = []; var current: [AnalysisSlice] = []
        for piece in pieces {
            if !current.isEmpty, try await countPrompt(current + [piece]) > budget.maximumPromptTokens {
                chunks.append(.init(index: startingIndex + chunks.count, slices: current, promptTokens: try await countPrompt(current))); current = []
            }
            current.append(piece)
        }
        if !current.isEmpty { chunks.append(.init(index: startingIndex + chunks.count, slices: current, promptTokens: try await countPrompt(current))) }
        return chunks
    }
}
