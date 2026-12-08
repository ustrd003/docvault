import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private actor TrialCalls {
    var revisions: [UUID] = []
    func add(_ id: UUID) { revisions.append(id) }
    func count() -> Int { revisions.count }
}
private struct TrialProvider: InstructionConfigurablePageProvider {
    let calls: TrialCalls
    var instructions: AIInstructionSnapshot?
    var available = true
    var analysisProviderID: String { "prompt-trial-test" }
    func configured(notebooks: [NotebookChoice], instructions: AIInstructionSnapshot) -> any PageAnalysisProvider {
        TrialProvider(calls: calls, instructions: instructions, available: available)
    }
    func readiness() async -> ModelReadiness { .init(isAvailable: available, message: "Test") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { .init(readiness: await readiness(), outcome: "Test") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport { await runSyntheticDiagnostic() }
    func analysisBudget() async throws -> AnalysisBudget { .init(contextTokens: 8192, instructionTokens: 0, schemaTokens: 0, outputTokens: 0, marginTokens: 0, countingMethod: "test") }
    func countAnalysisPrompt(slices: [AnalysisSlice], pages: [SourceTextPage], mode: AnalysisMode) async throws -> Int { 100 }
    func analyzeChunk(slices: [AnalysisSlice], pages: [SourceTextPage], mode: AnalysisMode) async throws -> ChunkFindings {
        await calls.add(instructions!.configuration.revisionID)
        return .init(identified: true, filename: "Fictional receipt.pdf", notebook: "Create a new notebook", summary: instructions!.text(.summary), findings: [.init(field: "amount", value: "999.00", page: 1, excerpt: "Invented evidence")])
    }
}
@Test func promptTrialChoicesPinFactorySavedAndUnsavedWithoutSaving() throws {
    let saved = try AIInstructionIdentity.factorySnapshot()
    var draft = saved.configuration; draft.customInstructions["summary"] = "Unsaved preference"
    let factory = try PromptTrialChoice.factory.resolve(saved: nil, draft: nil)
    let selected = try PromptTrialChoice.saved.resolve(saved: saved, draft: draft)
    let unsaved = try PromptTrialChoice.draft.resolve(saved: saved, draft: draft)
    #expect(factory.isFactory && selected.provenance == saved.provenance)
    #expect(unsaved.text(.summary) == "Unsaved preference")
    #expect(unsaved.provenance.revisionID != saved.provenance.revisionID)
    #expect(saved.configuration.customInstructions.isEmpty)
    #expect(throws: AIConfigurationError.invalidExisting) { try PromptTrialChoice.saved.resolve(saved: nil, draft: draft) }
}
@Test func promptTrialsReuseExtractionAndNeverChangeLibraryOrConfiguration() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let configRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let pdf = try makePDF(["Fictional receipt for a desk lamp. Purchased June 4, 2026 for USD 42.00."])
    defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: configRoot); try? FileManager.default.removeItem(at: pdf) }
    let library = try await LocalLibraryStore.open(at: root)
    let imported = try await library.importPDF(from: pdf)
    let draft = FilingMetadata(filename: "Human reviewed receipt.pdf", tags: ["Keep"])
    let approved = try await library.approve(imported.id, fields: draft, expectedRevision: imported.revision.id)
    let store = AIConfigurationStore(root: configRoot, validate: { _ in })
    let factory = try await store.snapshot()
    var config = factory.configuration; config.customInstructions["summary"] = "Unpublished draft"
    let custom = try PromptTrialChoice.draft.resolve(saved: factory, draft: config)
    let url = try await library.documentURL(imported.id), original = try Data(contentsOf: url)
    func files() throws -> [String: Data] {
        var values: [String: Data] = [:]
        for case let file as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])! where (try file.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true { values[file.path] = try Data(contentsOf: file) }
        return values
    }
    let before = try files(), calls = TrialCalls(), session = PromptTrialSession(url: url, notebooks: [], configuration: .init(mode: .existingTextOnly))
    let left = try await session.run(instructions: factory, label: "Factory", provider: TrialProvider(calls: calls))
    let right = try await session.run(instructions: custom, label: "Unsaved", provider: TrialProvider(calls: calls))
    #expect(left.sourceSHA256 == right.sourceSHA256 && left.extractionSeconds == right.extractionSeconds)
    #expect(left.run.documentID != imported.id && right.run.documentID != left.run.documentID)
    #expect(right.run.filing?.summary?.hasPrefix("Unpublished draft") == true)
    #expect(right.run.filing?.amount == nil && right.run.filing?.notebookID == nil)
    #expect(await calls.count() == 2)
    let rerun = try await session.run(instructions: custom, label: "Rerun right only", mode: .deep, provider: TrialProvider(calls: calls))
    #expect(await calls.count() == 3 && rerun.mode == .deep)
    #expect(left.label == "Factory" && left.instructions == factory.provenance)
    #expect(try files() == before && Data(contentsOf: url) == original)
    #expect(try await library.document(imported.id).approved == approved.approved)
    #expect(try await library.analysisRun(imported.id)?.documentID == nil)
    #expect(!FileManager.default.fileExists(atPath: configRoot.appendingPathComponent("active.json").path))
    let cancelled = ExtractionCancellation(); cancelled.cancel()
    await #expect(throws: CancellationError.self) { try await session.run(instructions: factory, label: "Cancelled", provider: TrialProvider(calls: calls), cancellation: cancelled) }
    await #expect(throws: PromptTrialError.self) { try await session.run(instructions: factory, label: "Unavailable", provider: TrialProvider(calls: calls, available: false)) }
    #expect(await calls.count() == 3)
    await session.clear(); await library.close()
}
@Test func promptTrialRejectsChangedSourceInsteadOfUsingStaleExtraction() async throws {
    let pdf = try makePDF(["Fictional receipt. No private information."])
    defer { try? FileManager.default.removeItem(at: pdf) }
    let factory = try AIInstructionIdentity.factorySnapshot(), calls = TrialCalls()
    let session = PromptTrialSession(url: pdf, notebooks: [], configuration: .init(mode: .existingTextOnly))
    _ = try await session.run(instructions: factory, label: "Original", provider: TrialProvider(calls: calls))
    try Data("Changed externally".utf8).write(to: pdf)
    await #expect(throws: PromptTrialError.self) { try await session.run(instructions: factory, label: "Changed", provider: TrialProvider(calls: calls)) }
    #expect(await calls.count() == 1)
}
