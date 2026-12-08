import Foundation
import DocVaultCore

private actor ExtractionCheckpointWriter {
    let store: LocalLibraryStore
    let id: UUID
    var token: UUID
    init(store: LocalLibraryStore, id: UUID, token: UUID) { self.store = store; self.id = id; self.token = token }
    func writeRun(_ run: AnalysisRun) async throws { token = try await store.saveAnalysisRun(id, run: run, token: token) }
    func write(_ extraction: ExtractedPDF) async throws { token = try await store.saveExtraction(id, extraction: extraction, token: token) }
}

public struct InboxProcessor: Sendable {
    public let store: LocalLibraryStore
    public let provider: any LocalAIProvider
    public let configurationStore: AIConfigurationStore?
    public init(store: LocalLibraryStore, provider: any LocalAIProvider = AppleLocalAIProvider(), configurationStore: AIConfigurationStore? = nil) { self.store = store; self.provider = provider; self.configurationStore = configurationStore }

    public func process(_ id: UUID, configuration: ExtractionConfiguration = .init(), extractOnly: Bool = false,
                        allowPartialAnalysis: Bool = false, analysisMode: AnalysisMode = .quick,
                        analysisProgress: (@Sendable (AnalysisProgress) -> Void)? = nil, cancellation: ExtractionCancellation = .init(),
                        progress: (@Sendable (ExtractionProgress) -> Void)? = nil) async throws {
        let pinnedInstructions = extractOnly ? nil : try await configurationStore?.snapshot() ?? AIInstructionIdentity.factorySnapshot()
        let catalog = try await store.snapshot()
        let effectiveProvider: any LocalAIProvider = provider is AppleLocalAIProvider ? AppleLocalAIProvider(notebooks: catalog.notebooks, instructions: pinnedInstructions, tags: catalog.tagCatalog.aiContext) : provider
        let token = try await store.beginProcessing(id, configuration: configuration, extractingSavedDocument: extractOnly)
        let writer = ExtractionCheckpointWriter(store: store, id: id, token: token)
        do {
            let record = try await store.document(id)
            let url = try await store.documentURL(id)
            let cached = try? await store.extractedText(id)
            let text: ExtractedPDF
            if !extractOnly, let cached, cached.isReusable(documentID: id, sourceSHA256: record.sha256, configuration: configuration, engine: VisionOCRRecognizer.engineSignature) {
                text = cached
            } else {
                text = try await PDFTextExtractor.extract(from: url, configuration: configuration, documentID: id, cancellation: cancellation,
                    progress: progress, checkpoint: { try await writer.write($0) })
            }
            if extractOnly || text.status == .cancelled || cancellation.isCancelled || (text.hasIncompletePages && !allowPartialAnalysis) || !text.hasUsableText {
                try await store.finishExtractionOnly(id, token: writer.token)
                return
            }
            let readiness = await effectiveProvider.readiness()
            if !readiness.isAvailable {
                try await store.finishProcessing(id, report: DiagnosticReport(readiness: readiness, outcome: "Local AI unavailable"), token: writer.token)
                return
            }
            if let pageProvider = effectiveProvider as? any PageAnalysisProvider {
                let current = try await store.document(id)
                let previous = try? await store.analysisRun(id)
                let run = try await LongDocumentAnalyzer(provider: pageProvider).analyze(extraction: text, documentID: id,
                    sourceSHA256: current.sha256, extractionArtifact: current.extractedTextPath!, extractionSHA256: current.extractedTextSHA256!,
                    mode: analysisMode, resume: previous, notebooks: catalog.notebooks, notebookCatalogRevision: catalog.notebookCatalogRevision, instructions: pinnedInstructions, tags: catalog.tagCatalog.aiContext, cancellation: cancellation, progress: analysisProgress,
                    checkpoint: { try await writer.writeRun($0) })
                if run.status == .cancelled { try await store.finishExtractionOnly(id, token: writer.token); return }
                let report = DiagnosticReport(readiness: await effectiveProvider.readiness(), issues: run.warnings + run.chunks.compactMap(\.warning),
                    durationSeconds: run.durationSeconds, outcome: run.coverage.label, filing: run.filing)
                try await store.finishProcessing(id, report: report, token: writer.token)
                return
            }
            let plan = PageAwareContextPlan(extraction: text)
            if !plan.fitsSingleRequest {
                let report = DiagnosticReport(readiness: await effectiveProvider.readiness(), issues: [
                    "Document exceeds the bounded AI input. Page-aware plan: \(plan.pageGroups.count) groups; oversized pages: \(plan.oversizedPages). No pages were silently truncated. Multi-pass synthesis is deferred; file manually."
                ], outcome: "AI input too long")
                try await store.finishProcessing(id, report: report, token: writer.token)
                return
            }
            let report = await effectiveProvider.analyze(.init(text: text.text, allowedNotebooks: catalog.notebooks.map(\.classificationName)))
            if cancellation.isCancelled { try await store.finishExtractionOnly(id, token: writer.token); return }
            try await store.finishProcessing(id, report: report, token: writer.token)
        } catch {
            if cancellation.isCancelled { try? await store.finishExtractionOnly(id, token: writer.token) }
            else { try? await store.failProcessing(id, code: "processing-failed", token: writer.token) }
            throw error
        }
    }
}
