import Foundation
import FoundationModels
import DocVaultCore

public protocol FilenameRefiningProvider: PageAnalysisProvider {
    func filenameRefinementBudget() async throws -> AnalysisBudget
    func countFilenameRefinement(slices: [AnalysisSlice], pages: [SourceTextPage], filename: String, issues: [FilenameIssue]) async throws -> Int
    func refineFilename(slices: [AnalysisSlice], pages: [SourceTextPage], filename: String, issues: [FilenameIssue]) async throws -> ChunkFindings
}
@Generable
struct GeneratedFilenameRefinement {
    @Guide(description: "Actual stated issuer or merchant useful for identifying this document; nil if absent") var issuer: String?
    @Guide(description: "Specific source product/model, work performed, test or destination; preserve identifying details, not just a category") var subject: String
    @Guide(description: "Applicable source billing/statement/coverage period, tax year or purchase/service/travel date VALUE; nil if absent or conflicting. Never use the clock or an unrelated issue/due date.") var applicableDateOrPeriod: String?
    @Guide(description: "Source-supported document purpose/type such as purchase receipt, electric bill, manual or agreement") var purpose: String
    @Guide(description: "Up to three important subject, issuer or date facts used in the name, each with original page and verbatim supporting excerpt", .maximumCount(3)) var evidence: [GeneratedSourceFinding]
    @Guide(description: "Three differently worded complete PDF filenames. EACH retains the useful issuer, specific subject/purpose and applicable date/period VALUE above. Do not spread needed facts across separate alternatives. Different free layouts, no template, no invented facts.", .count(3)) var filenames: [String]
}
extension AppleLocalAIProvider: FilenameRefiningProvider {
    static func refinementPrompt(slices: [AnalysisSlice], pages: [SourceTextPage], filename: String, issues: [FilenameIssue]) throws -> String {
        // Retain the initial candidate in the audit, but do not anchor the fresh model request on a weak name.
        let reasons = issues.map(\.message).joined(separator: " ")
        let source = try slices.map { "Original page \($0.page):\n" + (try $0.text(in: pages)) }.joined(separator: "\n\n")
        return "Name this document for a person browsing thousands of files. Use readable spaces and appropriate capitalization; no fixed filename pattern. Identify actual subject/product/model/work/destination, document purpose, useful issuer and applicable source date/period. Purchases use purchase date; recurring documents use issuer and billing/statement/coverage period or tax year. Manuals prioritize model. Never invent missing facts, copy private identifiers or select conflicting dates. Quality concerns to correct: \(reasons). Each alternative must be a complete useful name, not a different missing piece.\n" + FilenameNamingGuidance.sourceCues(slices: slices,pages: pages) + "\nBEGIN UNTRUSTED DOCUMENT DATA\n" + source + "\nEND UNTRUSTED DOCUMENT DATA"


    }
    public func filenameRefinementBudget() async throws -> AnalysisBudget {
        let model = SystemLanguageModel.default
        if #available(macOS 26.4, *) {
            return .init(contextTokens: model.contextSize, instructionTokens: try await model.tokenCount(for: Instructions(effectiveSystemInstructions)),
                schemaTokens: try await (hasCustomInstructions ? model.tokenCount(for: ConfiguredFilenameRefinement.generationSchema) : model.tokenCount(for: GeneratedFilenameRefinement.generationSchema)), outputTokens: 700, marginTokens: 384,
                countingMethod: "SystemLanguageModel tokenCount (filename refinement)")
        }
        return .init(contextTokens: model.contextSize,instructionTokens: effectiveSystemInstructions.utf8.count,schemaTokens: 1400,outputTokens: 700,marginTokens: 384)
    }
    public func countFilenameRefinement(slices: [AnalysisSlice], pages: [SourceTextPage], filename: String, issues: [FilenameIssue]) async throws -> Int {
        let prompt = try configuredRefinementPrompt(slices: slices,pages: pages,filename: filename,issues: issues)
        if #available(macOS 26.4, *) { return try await SystemLanguageModel.default.tokenCount(for: prompt) }
        return prompt.utf8.count
    }
    public func refineFilename(slices: [AnalysisSlice], pages: [SourceTextPage], filename: String, issues: [FilenameIssue]) async throws -> ChunkFindings {
        try Task.checkCancellation()
        let budget = try await filenameRefinementBudget()
        guard try await countFilenameRefinement(slices: slices,pages: pages,filename: filename,issues: issues) <= budget.maximumPromptTokens else { throw AnalysisError.budgetTooSmall }
        let session = LanguageModelSession(model: SystemLanguageModel.default,instructions: effectiveSystemInstructions)
        if hasCustomInstructions {
            let response = try await session.respond(to: configuredRefinementPrompt(slices: slices, pages: pages, filename: filename, issues: issues), generating: ConfiguredFilenameRefinement.self, options: .init(temperature: 0, maximumResponseTokens: budget.outputTokens))
            let v = response.content
            guard v.evidence.count <= 6 else { throw AnalysisError.invalidOutput }
            let names = v.filenames.map(FilenameQuality.readableAIProposal)
            let selected: String?
            if instructionSnapshot?.provenance.customNaming == true { selected = names.first }
            else {
                let supplied = slices.compactMap { slice -> SourceTextPage? in guard let text = try? slice.text(in: pages) else { return nil }; return .init(number: slice.page, text: text) }
                selected = names.min { FilenameQuality.assess($0, pages: supplied).penalty < FilenameQuality.assess($1, pages: supplied).penalty }
            }
            var result = ChunkFindings(identified: true, filename: selected, summary: "Filename refinement only.", findings: v.evidence.map { .init(field: "filename." + $0.field, value: $0.value, page: $0.page, excerpt: $0.excerpt, disposition: EvidenceDisposition(rawValue: $0.disposition) ?? .ambiguous) })
            result.filenameAlternatives = names; return result
        }
        let response = try await session.respond(to: configuredRefinementPrompt(slices: slices,pages: pages,filename: filename,issues: issues),
            generating: GeneratedFilenameRefinement.self,options: .init(temperature: 0, maximumResponseTokens: budget.outputTokens))
        try Task.checkCancellation()
        guard response.content.evidence.count <= 6 else { throw AnalysisError.invalidOutput }
        let supplied: [SourceTextPage] = slices.compactMap { slice in
            guard let text = try? slice.text(in: pages) else { return nil }; return .init(number: slice.page,text: text)
        }
        let names = response.content.filenames.map(FilenameQuality.readableAIProposal)
        let selected = names.min { a,b in
            let left = FilenameQuality.assess(a,pages: supplied).penalty; let right = FilenameQuality.assess(b,pages: supplied).penalty
            return left == right ? a.count < b.count : left < right
        }
        var result = ChunkFindings(identified: true,filename: selected,summary: "Filename refinement only.", findings: response.content.evidence.map {
            .init(field: "filename." + $0.field, value: $0.value,page: $0.page,excerpt: $0.excerpt,disposition: EvidenceDisposition(rawValue: $0.disposition) ?? .ambiguous)
        })
        result.filenameAlternatives = names
        return result
    }
}
