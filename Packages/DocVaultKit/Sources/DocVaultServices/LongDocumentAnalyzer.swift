import Foundation
import DocVaultCore

/// Fresh bounded sessions; checkpoints are published before and after every request.
public struct LongDocumentAnalyzer: Sendable {
    public let provider: any PageAnalysisProvider
    public init(provider: any PageAnalysisProvider = AppleLocalAIProvider()) { self.provider = provider }
    public func analyze(extraction: DocumentExtractionResult, documentID: UUID, sourceSHA256: String,
                        extractionArtifact: String, extractionSHA256: String, mode: AnalysisMode = .quick,
                        resume: AnalysisRun? = nil, notebooks: [NotebookChoice] = [], notebookCatalogRevision: UUID? = nil, cancellation: ExtractionCancellation = .init(),
                        progress: (@Sendable (AnalysisProgress) -> Void)? = nil,
                        checkpoint: @Sendable (AnalysisRun) async throws -> Void = { _ in }) async throws -> AnalysisRun {
        // The same immutable catalog drives prompt counting, generation and name-to-UUID resolution.
        let provider: any PageAnalysisProvider = self.provider is AppleLocalAIProvider ? AppleLocalAIProvider(notebooks: notebooks) : self.provider
        let began = Date()
        progress?(.init(mode: mode, totalPages: extraction.pages.count))
        let budget = try await provider.analysisBudget()
        let pages = extraction.pages
        let count: @Sendable ([AnalysisSlice]) async throws -> Int = {
            if cancellation.isCancelled { throw CancellationError() }
            try Task.checkCancellation()
            return try await provider.countAnalysisPrompt(slices: $0, pages: pages, mode: mode)
        }
        let selected = AnalysisSelection.initialPages(pages, mode: mode)
        var run: AnalysisRun
        if let previous = resume, previous.schemaVersion == 1, previous.documentID == documentID,
           previous.mode == mode, previous.sourceSHA256 == sourceSHA256, previous.extractionArtifact == extractionArtifact,
           previous.extractionSHA256 == extractionSHA256, previous.provider == provider.analysisProviderID,
           previous.policyVersion == AnalysisSelection.policyVersion, previous.budget == budget,
           previous.notebookCatalog == notebooks, previous.notebookCatalogRevision == notebookCatalogRevision {
            // Completed slices are immutable. Interrupted and failed requests alone are retried.
            run = previous
            for i in run.chunks.indices where run.chunks[i].status != .completed { run.chunks[i].status = .pending }
        } else {
            let chunks = try await AnalysisChunkPlanner.plan(pages: pages, selected: selected, budget: budget, countPrompt: count)
            run = .init(documentID: documentID, mode: mode, sourceSHA256: sourceSHA256, extractionArtifact: extractionArtifact,
                extractionSHA256: extractionSHA256, policyVersion: AnalysisSelection.policyVersion, provider: provider.analysisProviderID,
                budget: budget, extraction: extraction, selectedPages: selected, chunks: chunks)
        }
        run.notebookCatalog = notebooks; run.notebookCatalogRevision = notebookCatalogRevision
        run.status = .processing
        let previousDuration = run.durationSeconds
        func stamp(_ run: inout AnalysisRun) { run.modifiedAt = Date(); run.durationSeconds = previousDuration + Date().timeIntervalSince(began) }
        try await checkpoint(run)
        while true {
            for i in run.chunks.indices where run.chunks[i].status == .pending {
                if cancellation.isCancelled || Task.isCancelled { break }
                run.chunks[i].status = .processing; run.chunks[i].warning = nil; run.requestCount += 1
                stamp(&run); try await checkpoint(run); progress?(.init(run: run))
                let start = Date()
                do {
                    let result = try await provider.analyzeChunk(slices: run.chunks[i].slices, pages: pages, mode: mode)
                    if cancellation.isCancelled || Task.isCancelled { run.chunks[i].status = .pending; break }
                    run.chunks[i].result = result; run.chunks[i].status = .completed
                } catch {
                    if cancellation.isCancelled || Task.isCancelled || error is CancellationError { run.chunks[i].status = .pending; break }
                    // Do not persist raw framework errors, which may contain source text.
                    run.chunks[i].status = .failed; run.chunks[i].warning = "Bounded on-device request failed; retry this analysis or file manually."
                }
                run.chunks[i].durationSeconds = Date().timeIntervalSince(start)
                stamp(&run); try await checkpoint(run); progress?(.init(run: run))
            }
            if cancellation.isCancelled || Task.isCancelled { run.status = .cancelled; break }
            let identified = run.chunks.contains { chunk in
                guard chunk.status == .completed, let result = chunk.result else { return false }
                // A complete editorial identification proposal also suffices; no factual completeness is implied.
                return result.identified || (result.filename?.isEmpty == false && result.title?.isEmpty == false && result.documentType?.isEmpty == false)
            }
            let more = AnalysisSelection.prioritized(pages).filter { !run.selectedPages.contains($0) }
            var namingExpansion: [Int] = []
            if provider is any FilenameRefiningProvider, mode == .quick, run.filenameExpansionPages == nil {
                AnalysisConsolidation.consolidate(&run,pages: pages)
                if let name = run.filing?.filename, FilenameQuality.assess(name,pages: Self.submittedText(run,pages: pages)).needsRefinement {
                    namingExpansion = Array(more.filter { number in pages.contains { $0.number == number && FilenameQuality.identifyingPageScore($0) > 0 } }.prefix(5)).sorted()
                }
            }
            if mode == .quick && ((!identified && !more.isEmpty) || !namingExpansion.isEmpty) {
                let extra = namingExpansion.isEmpty ? Array(more.prefix(5)).sorted() : namingExpansion
                if !namingExpansion.isEmpty { run.filenameExpansionPages = namingExpansion }
                let chunks = try await AnalysisChunkPlanner.plan(pages: pages, selected: extra, budget: budget, startingIndex: run.chunks.count, countPrompt: count)
                run.selectedPages.append(contentsOf: extra); run.selectedPages.sort(); run.chunks.append(contentsOf: chunks)
                stamp(&run); try await checkpoint(run)
                continue
            }
            run.status = run.chunks.isEmpty || run.chunks.contains { $0.status != .completed } || extraction.hasIncompletePages ? .partial : .completed
            break
        }
        AnalysisConsolidation.consolidate(&run, pages: pages)
        if run.status != .cancelled, let namingProvider = provider as? any FilenameRefiningProvider {
            try await refineName(&run,pages: pages,provider: namingProvider,cancellation: cancellation,checkpoint: { value in
                try await checkpoint(value); progress?(.init(run: value))
            })
        }
        stamp(&run); try await checkpoint(run); progress?(.init(run: run))
        return run
    }
}
