import Foundation
import DocVaultCore

private actor ExtractionCheckpointWriter {
    let store: LocalLibraryStore
    let id: UUID
    var token: UUID
    init(store: LocalLibraryStore, id: UUID, token: UUID) { self.store = store; self.id = id; self.token = token }
    func writeRun(_ run: AnalysisRun) async throws { token = try await store.saveAnalysisRun(id, run: run, token: token) }
    func note(_ diagnostic: ProcessingDiagnostic) async throws { token = try await store.saveProcessingDiagnostic(id,diagnostic:diagnostic,token:token) }
    func write(_ extraction: ExtractedPDF) async throws { token = try await store.saveExtraction(id, extraction: extraction, token: token) }
}

public struct InboxProcessor: Sendable {
    public let store: LocalLibraryStore
    public let provider: any LocalAIProvider
    public let configurationStore: AIConfigurationStore?
    private var suppliedExtraction: DocumentExtractionResult?
    public init(store: LocalLibraryStore, provider: any LocalAIProvider = AppleLocalAIProvider(), configurationStore: AIConfigurationStore? = nil) { self.store = store; self.provider = provider; self.configurationStore = configurationStore }

    init(store: LocalLibraryStore, provider: any LocalAIProvider, extraction: DocumentExtractionResult) { self.store = store; self.provider = provider; configurationStore = nil; suppliedExtraction = extraction }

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
            if let suppliedExtraction {
                guard suppliedExtraction.documentID == id, suppliedExtraction.sourceSHA256 == record.sha256, suppliedExtraction.configuration == configuration else { throw LibraryError.integrityFailure }
                text = suppliedExtraction; try await writer.write(text)
            } else if !extractOnly, let cached, cached.isReusable(documentID: id, sourceSHA256: record.sha256, configuration: configuration, engine: VisionOCRRecognizer.engineSignature) {
                text = cached
            } else {
                text = try await PDFTextExtractor.extract(from: url, configuration: configuration, documentID: id, cancellation: cancellation,
                    progress: progress, checkpoint: { try await writer.write($0) })
            }
            let stopReason: String?
            if extractOnly { stopReason = "AI suggestions were not requested; text extraction/OCR only." }
            else if text.status == .cancelled || cancellation.isCancelled { stopReason = "AI analysis was cancelled before suggestions; completed extraction was retained." }
            else if !text.hasUsableText { stopReason = "AI analysis skipped: no usable extracted text. Blank or image-only/unreadable pages are not represented as analyzed." }
            else if text.hasIncompletePages && !allowPartialAnalysis { stopReason = "AI analysis skipped: manual confirmation is required for partial extraction." }
            else { stopReason = nil }
            if let stopReason {
                try await writer.note(.init(state:cancellation.isCancelled ? "cancelled" : "skipped",reason:stopReason+" "+text.coverageDescription,extraction:text))
                try await store.finishExtractionOnly(id, token: writer.token); return
            }
            let readiness = await effectiveProvider.readiness()
            if !readiness.isAvailable {
                try await writer.note(.init(state:"unavailable",reason:"On-device model unavailable: \(readiness.message). "+text.coverageDescription,extraction:text))
                try await store.finishProcessing(id, report: DiagnosticReport(readiness: readiness, outcome: "Local AI unavailable"), token: writer.token)
                return
            }
            try await writer.note(.init(state:"analyzing",reason:"Analyzing only usable extracted text. "+text.coverageDescription,extraction:text))
            if let pageProvider = effectiveProvider as? any PageAnalysisProvider {
                let current = try await store.document(id)
                let previous = try? await store.analysisRun(id)
                let run = try await LongDocumentAnalyzer(provider: pageProvider).analyze(extraction: text, documentID: id,
                    sourceSHA256: current.sha256, extractionArtifact: current.extractedTextPath!, extractionSHA256: current.extractedTextSHA256!,
                    mode: analysisMode, resume: previous, notebooks: catalog.notebooks, notebookCatalogRevision: catalog.notebookCatalogRevision, instructions: pinnedInstructions, tags: catalog.tagCatalog.aiContext, cancellation: cancellation, progress: analysisProgress,
                    checkpoint: { try await writer.writeRun($0) })
                if run.status == .cancelled {
                    try await writer.note(.init(state:"cancelled",reason:"AI analysis cancelled; completed checkpoints retained. "+text.coverageDescription,extraction:text,analyzedPages:run.coverage.analyzedPages))
                    try await store.finishExtractionOnly(id, token: writer.token); return
                }
                try await writer.note(.init(state:run.filing == nil ? "failed" : run.status == .partial ? "partial" : "completed",reason:(run.filing == nil ? "AI did not return validated suggestions. Inspect analysis warnings for request/context/output failures. " : "AI suggestions generated from pages \(run.coverage.analyzedPages). ")+text.coverageDescription,extraction:text,analyzedPages:run.coverage.analyzedPages))
                let report = DiagnosticReport(readiness: await effectiveProvider.readiness(), issues: run.warnings + run.chunks.compactMap(\.warning),
                    durationSeconds: run.durationSeconds, outcome: run.coverage.label, filing: run.filing)
                try await store.finishProcessing(id, report: report, token: writer.token)
                return
            }
            let plan = PageAwareContextPlan(extraction: text)
            if !plan.fitsSingleRequest {
                try await writer.note(.init(state:"skipped",reason:"AI analysis skipped: input exceeds the existing context capacity; no truncation or bypass. "+text.coverageDescription,extraction:text))
                let report = DiagnosticReport(readiness: await effectiveProvider.readiness(), issues: [
                    "Document exceeds the bounded AI input. Page-aware plan: \(plan.pageGroups.count) groups; oversized pages: \(plan.oversizedPages). No pages were silently truncated. Multi-pass synthesis is deferred; file manually."
                ], outcome: "AI input too long")
                try await store.finishProcessing(id, report: report, token: writer.token)
                return
            }
            let report = await effectiveProvider.analyze(.init(text: text.text, allowedNotebooks: catalog.notebooks.map(\.classificationName)))
            try await writer.note(.init(state:report.filing != nil || report.suggestion != nil ? "completed" : "failed",reason:(report.filing != nil || report.suggestion != nil ? "AI suggestions returned; review source coverage. " : "AI did not return suggestions; inspect provider warnings. ")+text.coverageDescription,extraction:text,analyzedPages:text.pages.filter { $0.status == .completed }.map(\.number)))
            if cancellation.isCancelled { try await store.finishExtractionOnly(id, token: writer.token); return }
            try await store.finishProcessing(id, report: report, token: writer.token)
        } catch {
            let reason = error is AIConfigurationError ? "AI configuration or prompt capacity validation failed; safeguards were not bypassed." : error is AnalysisError ? "AI context planning or structured-output validation failed; inspect analysis diagnostics." : error is PDFExtractionError ? "PDF extraction could not complete; inspect page/configuration diagnostics." : "Processing failed during extraction or an on-device model request; original retained."
            try? await writer.note(.init(state:cancellation.isCancelled ? "cancelled" : "failed",reason:reason + " Error code: \((error as NSError).domain)/\((error as NSError).code).",extraction:try? await store.extractedText(id)))
            if cancellation.isCancelled { try? await store.finishExtractionOnly(id, token: writer.token) }
            else { try? await store.failProcessing(id, code: "processing-failed", token: writer.token) }
            throw error
        }
    }
}
