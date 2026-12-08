import Foundation
import DocVaultCore

extension LongDocumentAnalyzer {
    static func submittedText(_ run: AnalysisRun,pages: [SourceTextPage]) -> [SourceTextPage] {
        run.chunks.filter { $0.status == .completed }.flatMap { chunk in
            chunk.slices.compactMap { slice in
                guard let text = try? slice.text(in: pages) else { return nil }
                return .init(number: slice.page,text: text,method: pages.first { $0.number == slice.page }?.method ?? .none)
            }
        }
    }
    func refineName(_ run: inout AnalysisRun,pages: [SourceTextPage],provider: any FilenameRefiningProvider,
                    cancellation: ExtractionCancellation,checkpoint: @Sendable (AnalysisRun) async throws -> Void) async throws {
        guard let initial = run.filing?.filename else { return }
        run.warnings.removeAll { $0.hasPrefix("Filename review:") || $0.hasPrefix("Unverified factual filename details were excluded.") }
        let submitted = Self.submittedText(run,pages: pages)
        let assessment = FilenameQuality.assess(initial,pages: submitted)
        run.filenameAssessment = assessment
        // A completed compatible refinement is reusable; never call the model just for underscore replacement.
        if let review = run.filenameReview, review.initialFilename == initial, review.status == .completed {
            if let accepted = review.acceptedFilename { run.filing?.filename = accepted; run.filenameAssessment = review.finalAssessment }
            finishNamingReview(&run,pages: submitted)
            return
        }
        if run.aiInstructions?.isCustom(.filenameGeneration) == true && assessment.isGrounded {
            finishNamingReview(&run, pages: submitted); return
        }
        guard assessment.needsRefinement else { finishNamingReview(&run,pages: submitted); return }
        // One additional request maximum per execution, using only one previously analyzed source chunk.
        let candidates = run.chunks.filter { $0.status == .completed && $0.result?.filename != nil }
        let candidate = candidates.min {
            FilenameQuality.assess(FilenameQuality.readableAIProposal($0.result!.filename!),pages: submitted).penalty < FilenameQuality.assess(FilenameQuality.readableAIProposal($1.result!.filename!),pages: submitted).penalty
        }
        guard let candidate else { finishNamingReview(&run,pages: submitted); return }
        do {
            let budget = try await provider.filenameRefinementBudget()
            let count = try await provider.countFilenameRefinement(slices: candidate.slices,pages: pages,filename: initial,issues: assessment.issues)
            guard count <= budget.maximumPromptTokens else {
                run.warnings.append("Filename refinement did not fit its context budget; no source was truncated. Review the name manually.")
                finishNamingReview(&run,pages: submitted); return
            }
            if cancellation.isCancelled || Task.isCancelled { run.status = .cancelled; return }
            run.filenameReview = .init(initialFilename: initial,initialAssessment: assessment,slices: candidate.slices,promptTokens: count,budget: budget)
            run.requestCount += 1; run.modifiedAt = Date(); try await checkpoint(run)
            let began = Date()
            do {
                var result = try await provider.refineFilename(slices: candidate.slices,pages: pages,filename: initial,issues: assessment.issues)
                if cancellation.isCancelled || Task.isCancelled { throw CancellationError() }
                let actual = candidate.slices.compactMap { slice -> SourceTextPage? in
                    guard let text = try? slice.text(in: pages) else { return nil }
                    return .init(number: slice.page,text: text,method: pages.first { $0.number == slice.page }?.method ?? .none)
                }
                for i in result.findings.indices {
                    result.findings[i].validation = EvidenceValidator.validate(excerpt: result.findings[i].excerpt,claimedPage: result.findings[i].page,pages: actual)
                }
                let proposed = result.filename.map(FilenameQuality.readableAIProposal) ?? ""
                let after = FilenameQuality.assess(proposed,pages: actual)
                run.filenameReview?.alternatives = result.filenameAlternatives
                run.filenameReview?.proposedFilename = proposed; run.filenameReview?.finalAssessment = after
                run.filenameReview?.evidence = result.findings; run.filenameReview?.status = .completed
                let supportedEvidence = !result.findings.isEmpty && result.findings.allSatisfy { $0.validation?.isSourceMatched == true && $0.disposition == .explicit }
                if !proposed.isEmpty && after.isGrounded && (run.aiInstructions?.isCustom(.filenameRefinement) == true || after.penalty < assessment.penalty) && supportedEvidence {
                    run.filenameReview?.acceptedFilename = proposed; run.filenameAssessment = after; run.filing?.filename = proposed
                } else { run.warnings.append("Filename refinement did not provide a better source-matched proposal; review the retained name manually.") }
            } catch {
                if cancellation.isCancelled || Task.isCancelled || error is CancellationError {
                    run.filenameReview?.status = .cancelled; run.status = .cancelled
                } else {
                    run.filenameReview?.status = .failed
                    run.warnings.append("Optional on-device filename refinement failed. Existing metadata and review edits were retained.")
                }
            }
            run.filenameReview?.durationSeconds = Date().timeIntervalSince(began)
        } catch {
            if cancellation.isCancelled || Task.isCancelled || error is CancellationError { run.status = .cancelled }
            else { run.warnings.append("Filename refinement could not be prepared; review the name manually.") }
        }
        finishNamingReview(&run,pages: submitted)
        run.modifiedAt = Date(); try await checkpoint(run)
    }
    private func finishNamingReview(_ run: inout AnalysisRun,pages: [SourceTextPage]) {
        if let name = run.filing?.filename, let safer = FilenameQuality.omittingDisputedDate(name,pages: pages) {
            run.filing?.filename = safer; run.filenameAssessment = FilenameQuality.assess(safer,pages: pages)
            run.filenameReview?.dateOmissionApplied = true
            run.filenameReview?.acceptedFilename = safer; run.filenameReview?.finalAssessment = run.filenameAssessment
            let note = "A disputed date was omitted from the AI-proposed filename; its remaining source-supported wording was preserved. Review the conflicting source dates."
            if !run.warnings.contains(note) { run.warnings.append(note) }
        }
        for issue in run.filenameAssessment?.issues ?? [] {
            let warning = "Filename review: " + issue.message
            if !run.warnings.contains(warning) { run.warnings.append(warning) }
        }
        if run.filenameAssessment?.isGrounded == false {
            run.filing?.filename = "Document for Review.pdf"
            let warning = "Unverified factual filename details were excluded. The raw proposal remains in analysis diagnostics; choose a supported name during review."
            if !run.warnings.contains(warning) { run.warnings.append(warning) }
        }
    }
}
