import Foundation

public enum AnalysisConsolidation {
    public static func consolidate(_ run: inout AnalysisRun, pages: [SourceTextPage]) {
        func key(_ s: String) -> String { EvidenceValidator.normalizeWhitespace(s).lowercased() }
        var warnings = run.warnings.filter { !$0.hasPrefix("Conflicting") }
        var validated: [AnalysisFinding] = []
        for index in run.chunks.indices where run.chunks[index].status == .completed {
            guard var result = run.chunks[index].result else { continue }
            let submitted: [SourceTextPage] = run.chunks[index].slices.compactMap { slice in
                guard let text = try? slice.text(in: pages), let page = pages.first(where: { $0.number == slice.page }) else { return nil }
                return .init(number: slice.page, text: text, method: page.method)
            }
            for f in result.findings.indices {
                var claim = result.findings[f]
                claim.validation = EvidenceValidator.validate(excerpt: claim.excerpt, claimedPage: claim.page, pages: submitted)
                if claim.validation?.isSourceMatched == true { validated.append(claim) }
                else { warnings.append("Unsupported evidence for \(claim.field) on claimed page \(claim.page); not applied to filing metadata.") }
                result.findings[f] = claim
            }
            result.sections = result.sections.filter { section in
                let match = EvidenceValidator.validate(excerpt: section.excerpt, claimedPage: section.page, pages: submitted)
                if !match.isSourceMatched { warnings.append("Unsupported section reference on page \(section.page)."); return false }
                return true
            }
            run.chunks[index].result = result
        }
        let groups = Dictionary(grouping: validated, by: { key($0.field) })
        run.conflicts = groups.compactMap { field, findings in
            let values = Dictionary(grouping: findings, by: { key($0.value) }).values.compactMap { $0.first?.value }.sorted()
            guard values.count > 1 else { return nil }
            return .init(field: field, values: values, pages: Array(Set(findings.map(\.page))).sorted())
        }.sorted { $0.field < $1.field }
        for conflict in run.conflicts { warnings.append("Conflicting \(conflict.field) values on pages \(conflict.pages.map(String.init).joined(separator: ", ")); no value was silently selected.") }
        func singleExplicit(_ field: String) -> String? {
            guard !run.conflicts.contains(where: { $0.field == key(field) }) else { return nil }
            return groups[key(field)]?.first(where: { $0.disposition == .explicit })?.value
        }
        let results = run.chunks.compactMap { $0.status == .completed ? $0.result : nil }
        // Editorial names/titles are proposals: use the earliest identified chunk, never a naming template.
        let proposal = results.first { $0.identified && $0.filename?.isEmpty == false } ?? results.first
        if let proposal, let filename = proposal.filename, !filename.isEmpty {
            let types = Set(results.compactMap(\.documentType).filter { !$0.isEmpty }.map(key))
            let notebooks = Set(results.compactMap(\.notebook).filter { !$0.isEmpty })
            if types.count > 1 { warnings.append("Multiple document-type suggestions; choose a type during review.") }
            if notebooks.count > 1 { warnings.append("Multiple notebook suggestions; choose a notebook during review.") }
            var tags: [String] = []
            for tag in results.flatMap(\.tags) where !tags.contains(where: { key($0) == key(tag) }) { tags.append(tag) }
            let period = singleExplicit("billingPeriod")
            let date = singleExplicit("documentDate")
            let safeFilename = FilenamePolicy.sanitize(filename, fileExtension: "pdf")
            if safeFilename != filename { warnings.append("AI filename was normalized to a safe PDF basename; review before approval.") }
            var filing = FilingMetadata(filename: safeFilename, title: proposal.title,
                documentType: types.count <= 1 ? proposal.documentType : nil,
                documentDate: date.flatMap { DocumentDate(value: $0, precision: .day).isValid ? .init(value: $0, precision: .day) : nil },
                billingPeriod: period.flatMap { DocumentDate(value: $0, precision: .month).isValid ? $0 : nil },
                notebookID: notebooks.count == 1 ? DemoNotebooks.choices.first(where: { $0.name == notebooks.first! })?.id : nil,
                tags: tags, merchant: singleExplicit("merchant"), summary: proposal.summary + "\n" + run.coverage.label + (run.coverage.coversAllAvailableText ? "; all available text pages covered, not a factual-completeness guarantee." : "; selected-page coverage only."))
            if let amount = singleExplicit("amount") {
                let money = MonetaryAmount(value: amount, currency: singleExplicit("currency"))
                if money.isValid { filing.amount = money } else { warnings.append("Amount format needs manual review; not applied automatically.") }
            }
            run.filing = filing
        }
        run.comprehensiveSummary = run.chunks.compactMap { chunk in
            guard chunk.status == .completed, let result = chunk.result else { return nil }
            return "Pages \(Array(Set(chunk.slices.map(\.page))).sorted().map(String.init).joined(separator: ", ")): \(result.summary)"
        }.joined(separator: "\n\n")
        if !run.coverage.coversAllAvailableText { warnings.append("Selected-page AI analysis is not a comprehensive reading of the document.") }
        if !run.coverage.failedExtractionPages.isEmpty { warnings.append("Some document pages could not be extracted; analysis coverage is incomplete.") }
        run.warnings = Array(NSOrderedSet(array: warnings)) as? [String] ?? warnings
    }
}
