import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func tagRoot() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
private func seedTagged(_ root: URL) async throws -> (URL, [UUID]) {
    let pdf = try makePDF(["Fictional tag integrity fixture. No personal information."])
    let store = try await LocalLibraryStore.open(at: root)
    var ids: [UUID] = []
    for name in ["Fictional A.pdf", "Fictional B.pdf"] {
        let record = try await store.importPDF(from: pdf, retainDuplicate: true)
        let approved = try await store.approve(record.id, fields: .init(filename: name, title: "Keep title", tags: ["Work", "Keep"], summary: "Keep summary"), expectedRevision: record.revision.id)
        ids.append(approved.id)
    }
    await store.close(); return (pdf, ids)
}
@Test func advancedTagMigrationPreservesAmbiguousSpellingsAndAssociations() async throws {
    let root = tagRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let (pdf, ids) = try await seedTagged(root); defer { try? FileManager.default.removeItem(at: pdf) }
    try FileManager.default.removeItem(at: root.appendingPathComponent("tags.json"))
    let path = root.appendingPathComponent("documents/" + ids[0].uuidString + "/metadata.json")
    var legacy = try MetadataCodec.decode(Data(contentsOf: path))
    legacy.approved?.tags = ["Work", "work", " Work ", "café", "cafe\u{301}"]; legacy.approved?.tagIDs = nil
    try MetadataCodec.encode(legacy).write(to: path)
    let store = try await LocalLibraryStore.open(at: root), snapshot = try await store.snapshot()
    let migrated = try await store.document(ids[0])
    #expect(migrated.approved?.tags.map(TagCatalog.exact) == legacy.approved?.tags.map(TagCatalog.exact))
    #expect(Set(migrated.approved!.tagIDs!.compactMap { $0 }).count == 5)
    #expect(snapshot.tagCatalog.active.filter { TagCatalog.key($0.name) == "work" }.count == 3)
    #expect(snapshot.tagCatalog.resolve("WORK") == nil)
    await #expect(throws: TagManagementError.duplicateName) { try await store.performTagOperation(.create(" work ")) }
    #expect(try Data(contentsOf: await store.documentURL(ids[0])) == Data(contentsOf: pdf))
    await store.close()
}
@Test func advancedTagRenameMergeDeleteKeepUnrelatedMetadataAndFiles() async throws {
    let root = tagRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let (pdf, ids) = try await seedTagged(root); defer { try? FileManager.default.removeItem(at: pdf) }
    let store = try await LocalLibraryStore.open(at: root), before = try await store.document(ids[0])
    let initial = try await store.snapshot().tagCatalog, work = try #require(initial.resolve("Work")), keep = try #require(initial.resolve("Keep"))
    _ = try await store.performTagOperation(.rename(work, "Projects"))
    #expect(try await store.document(ids[0]).approved?.tags == ["Projects", "Keep"])
    #expect(try await store.snapshot().tagCatalog.resolve("Projects") == work)
    _ = try await store.performTagOperation(.merge(work, into: keep))
    #expect(try await store.document(ids[0]).approved?.tags == ["Keep"])
    _ = try await store.performTagOperation(.delete(keep))
    let after = try await store.document(ids[0])
    #expect(after.approved?.tags.isEmpty == true && after.approved?.title == before.approved?.title && after.approved?.summary == before.approved?.summary)
    #expect(after.originalFilename == before.originalFilename && after.storedFilePath == before.storedFilePath && after.sha256 == before.sha256)
    #expect(try Data(contentsOf: await store.documentURL(ids[0])) == Data(contentsOf: pdf))
    #expect(try await store.snapshot().documents.count == 2)
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("tag-history").path).count >= 3)
    await store.close()
}
@Test func advancedTagBulkRecoveryIsIdempotentAndReportsPartialFailures() async throws {
    let root = tagRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let (pdf, ids) = try await seedTagged(root); defer { try? FileManager.default.removeItem(at: pdf) }
    let store = try await LocalLibraryStore.open(at: root, fault: nil, tagFault: { stage in if stage == 1 { throw CocoaError(.fileWriteUnknown) } })
    let tag = try #require(await store.snapshot().tagCatalog.resolve("Work"))
    let report = try await store.performTagOperation(.remove(tag, documents: Set(ids)))
    #expect(report.pendingRecovery && report.completed == 1)
    await #expect(throws: TagManagementError.recoveryRequired) { try await store.performTagOperation(.create("Blocked until recovery")) }
    await store.close()
    let reopened = try await LocalLibraryStore.open(at: root)
    #expect(try await reopened.snapshot().tagRecoveryRequired == false)
    for id in ids {
        #expect(try await reopened.document(id).approved?.tags == ["Keep"])
        #expect(try Data(contentsOf: await reopened.documentURL(id)) == Data(contentsOf: pdf))
    }
    let partial = try await reopened.performTagOperation(.assign(tag, documents: [ids[0], UUID()]))
    #expect(partial.completed == 1 && partial.failed == 1 && !partial.pendingRecovery)
    let filters = try await reopened.snapshot()
    let tagged = try await reopened.document(ids[0])
    #expect(filters.tagCatalog.matches(tagged, selected: [tag], mode: .all))
    #expect(filters.tagCatalog.counts(filters.documents)[tag] == 1)
    await reopened.close()
}
@Test func advancedTagSuggestionsRemainProposalsAndVocabularyIsBounded() async throws {
    let root = tagRoot(), pdf = try makePDF(["Fictional tag proposal fixture with readable text."])
    defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: pdf) }
    let store = try await LocalLibraryStore.open(at: root), imported = try await store.importPDF(from: pdf)
    try await store.saveDraft(imported.id, draft: .init(filename: "Fictional.pdf", tags: ["Proposed"]))
    #expect(try await store.snapshot().tagCatalog.active.isEmpty)
    var catalog = TagCatalog()
    for index in 0..<80 { try catalog.create("Fictional tag \(index)") }
    let context = catalog.aiContext
    #expect(context.entries.count <= 64 && context.omittedCount > 0)
    let factory = try AIInstructionIdentity.factorySnapshot()
    let provider = AppleLocalAIProvider(instructions: factory, tags: context)
    let prompt = try provider.configuredPrompt(slices: [], pages: [], mode: .quick)
    #expect(prompt.contains("Prefer relevant existing tags") && prompt.contains(context.entries[0].name))
    let original = context; try catalog.rename(catalog.active[0].id, to: "Renamed")
    #expect(original != catalog.aiContext)
    let first = try catalog.create("AnyAll A"), second = try catalog.create("AnyAll B")
    var document = try await store.document(imported.id)
    var fields = FilingMetadata(filename: "Fictional.pdf", tags: ["AnyAll A"]); fields.tagIDs = [first]; document.reviewDraft = fields
    #expect(catalog.matches(document, selected: [first, second], mode: .any))
    #expect(!catalog.matches(document, selected: [first, second], mode: .all))
    await store.close()
}

private actor AdvancedTagRequests { var count = 0; func add() { count += 1 } }
private struct AdvancedTagProvider: PageAnalysisProvider {
    let calls: AdvancedTagRequests
    var analysisProviderID: String { "deterministic-tag-context" }
    func readiness() async -> ModelReadiness { .init(isAvailable: true, message: "Test") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { .init(readiness: await readiness(), outcome: "Test") }
    func analyze(_ input: DocumentAnalysisInput) async -> DiagnosticReport { await runSyntheticDiagnostic() }
    func analysisBudget() async throws -> AnalysisBudget { .init(contextTokens: 8192) }
    func countAnalysisPrompt(slices: [AnalysisSlice], pages: [SourceTextPage], mode: AnalysisMode) async throws -> Int { 100 }
    func analyzeChunk(slices: [AnalysisSlice], pages: [SourceTextPage], mode: AnalysisMode) async throws -> ChunkFindings {
        await calls.add(); return .init(identified: true, filename: "Fictional.pdf", summary: "Fictional source.")
    }
}
@Test func advancedTagContextInvalidatesIncompatibleCheckpoints() async throws {
    var catalog = TagCatalog(); let id = try catalog.create("Original tag")
    let pinned = catalog.aiContext, calls = AdvancedTagRequests(), documentID = UUID()
    let analyzer = LongDocumentAnalyzer(provider: AdvancedTagProvider(calls: calls))
    let extraction = DocumentExtractionResult(pages: [.init(number: 1, text: "Fictional source for deterministic checkpoint validation.")])
    let first = try await analyzer.analyze(extraction: extraction, documentID: documentID, sourceSHA256: "source", extractionArtifact: "memory", extractionSHA256: "text", tags: pinned)
    _ = try await analyzer.analyze(extraction: extraction, documentID: documentID, sourceSHA256: "source", extractionArtifact: "memory", extractionSHA256: "text", resume: first, tags: pinned)
    #expect(await calls.count == 1)
    try catalog.rename(id, to: "Changed tag")
    let second = try await analyzer.analyze(extraction: extraction, documentID: documentID, sourceSHA256: "source", extractionArtifact: "memory", extractionSHA256: "text", resume: first, tags: catalog.aiContext)
    #expect(await calls.count == 2 && first.tagContext == pinned && second.tagContext == catalog.aiContext)
}
