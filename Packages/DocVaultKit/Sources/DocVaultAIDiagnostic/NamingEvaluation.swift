import Foundation
import DocVaultCore
import DocVaultServices

enum NamingEvaluation {
    struct Suite: Decodable { let schemaVersion: Int; let fictional: Bool; let cases: [Fixture] }
    struct Fixture: Codable {
        let id: String; let category: String; let pages: [String]; let requiredGroups: [[String]]
        let expectedDate: String?; let comparisonGroup: String?
    }
    struct Measurement: Codable {
        let fixture: Fixture
        let elapsedSeconds: Double
        let run: AnalysisRun
    }
    /// Revalidate recorded actual results after a deterministic safeguard change, with generation disabled.
    static func replay(url: URL) async throws {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        for line in try String(contentsOf: url,encoding: .utf8).split(separator: "\n") {
            let recorded = try decoder.decode(Measurement.self,from: Data(line.utf8))
            guard !recorded.fixture.pages.isEmpty, recorded.fixture.pages.allSatisfy({ $0.hasPrefix("SYNTHETIC DOCUMENT") }) else { throw LibraryError.unsuitableRoot }
            let extraction = DocumentExtractionResult(pages: recorded.fixture.pages.enumerated().map { .init(number: $0.offset+1,text: $0.element) })
            let start = Date()
            let updated = try await LongDocumentAnalyzer(provider: RecordedNamingProvider(recorded: recorded.run)).analyze(extraction: extraction,
                documentID: recorded.run.documentID,sourceSHA256: recorded.run.sourceSHA256,extractionArtifact: recorded.run.extractionArtifact,
                extractionSHA256: recorded.run.extractionSHA256,mode: recorded.run.mode,resume: recorded.run)
            guard updated.requestCount == recorded.run.requestCount else { throw AnalysisError.invalidCheckpoint }
            let replaySeconds = Date().timeIntervalSince(start)
            struct Output: Encodable { let fixture: Fixture; let elapsedSeconds: Double; let sourceGenerationElapsedSeconds: Double; let revalidationSeconds: Double; let run: AnalysisRun }
            let output = Output(fixture: recorded.fixture,elapsedSeconds: recorded.elapsedSeconds + replaySeconds,
                sourceGenerationElapsedSeconds: recorded.elapsedSeconds,revalidationSeconds: replaySeconds,run: updated)
            print(String(decoding: try encoder.encode(output),as: UTF8.self)); fflush(stdout)
        }
    }
    static func run(url: URL) async throws {
        let suite = try JSONDecoder().decode(Suite.self, from: Data(contentsOf: url))
        guard suite.schemaVersion == 1, suite.fictional else { throw LibraryError.unsuitableRoot }
        let provider = AppleLocalAIProvider()
        guard await provider.readiness().isAvailable else { throw AnalysisError.invalidOutput }
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        for fixture in suite.cases {
            let extraction = DocumentExtractionResult(pages: fixture.pages.enumerated().map { .init(number: $0.offset+1,text: $0.element) })
            let began = Date()
            let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: extraction, documentID: UUID(), sourceSHA256: "fictional-evaluation",
                extractionArtifact: fixture.id, extractionSHA256: "in-memory", mode: .quick)
            let output = Measurement(fixture: fixture, elapsedSeconds: Date().timeIntervalSince(began), run: run)
            print(String(decoding: try encoder.encode(output),as: UTF8.self)); fflush(stdout)
            FileHandle.standardError.write(Data("Completed fictional naming case: \(fixture.id)\n".utf8))
        }
    }
}


private struct RecordedNamingProvider: FilenameRefiningProvider {
    let recorded: AnalysisRun
    var analysisProviderID: String { recorded.provider }
    func readiness() async -> ModelReadiness { .init(isAvailable: true,message: "Recorded synthetic on-device run; new generation disabled") }
    func analysisBudget() async throws -> AnalysisBudget { recorded.budget }
    func filenameRefinementBudget() async throws -> AnalysisBudget { throw AnalysisError.invalidCheckpoint }
    func countAnalysisPrompt(slices: [AnalysisSlice],pages: [SourceTextPage],mode: AnalysisMode) async throws -> Int { throw AnalysisError.invalidCheckpoint }
    func analyzeChunk(slices: [AnalysisSlice],pages: [SourceTextPage],mode: AnalysisMode) async throws -> ChunkFindings { throw AnalysisError.invalidCheckpoint }
    func countFilenameRefinement(slices: [AnalysisSlice],pages: [SourceTextPage],filename: String,issues: [FilenameIssue]) async throws -> Int { throw AnalysisError.invalidCheckpoint }
    func refineFilename(slices: [AnalysisSlice],pages: [SourceTextPage],filename: String,issues: [FilenameIssue]) async throws -> ChunkFindings { throw AnalysisError.invalidCheckpoint }
    func runSyntheticDiagnostic() async -> DiagnosticReport { .init(readiness: await readiness(),outcome: "Generation disabled") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport { await runSyntheticDiagnostic() }
}
