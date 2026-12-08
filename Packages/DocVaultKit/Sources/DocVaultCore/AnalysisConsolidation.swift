import Foundation

public enum AnalysisConsolidation {
    private static func explicitMonth(_ value: String) -> String? {
        if DocumentDate(value: value,precision: .month).isValid { return value }
        let dates = FilenameQuality.dateKeys(value).compactMap { key -> String? in
            guard let month = key.month else { return nil }; return key.year + String(format: "-%02d",month)
        }
        let unique = Set(dates)
        return unique.count == 1 ? unique.first : nil
    }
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
        // Compare editorial proposals against all submitted text, retaining source order for equal quality.
        let submittedPages = run.chunks.filter { $0.status == .completed }.flatMap { chunk in
            chunk.slices.compactMap { slice -> SourceTextPage? in
                guard let text = try? slice.text(in: pages) else { return nil }
                return .init(number: slice.page, text: text)
            }
        }
        let factoryProposal = results.filter { $0.filename?.isEmpty == false }.enumerated().min { a,b in
            let left = FilenameQuality.assess(FilenameQuality.readableAIProposal(a.element.filename!), pages: submittedPages).penalty
            let right = FilenameQuality.assess(FilenameQuality.readableAIProposal(b.element.filename!), pages: submittedPages).penalty
            return left == right ? a.offset < b.offset : left < right
        }?.element
        let proposal = run.aiInstructions?.isCustom(.filenameGeneration) == true ? results.first { $0.filename?.isEmpty == false } : factoryProposal
        if let proposal, let filename = proposal.filename, !filename.isEmpty {
            let types = Set(results.compactMap(\.documentType).filter { !$0.isEmpty }.map(key))
            let notebooks = Set(results.compactMap(\.notebook).filter { !$0.isEmpty })
            if types.count > 1 { warnings.append("Multiple document-type suggestions; choose a type during review.") }
            if let name = notebooks.first, notebooks.count == 1, NotebookCatalog(legacy: run.notebookCatalog ?? []).resolve(name) == nil { warnings.append("AI notebook suggestion is unavailable or ambiguous; choose an existing notebook manually.") }
            if notebooks.count > 1 { warnings.append("Multiple notebook suggestions; choose a notebook during review.") }
            var tags: [String] = []
            for tag in results.flatMap(\.tags) where !tags.contains(where: { key($0) == key(tag) }) { tags.append(tag) }
            let period = singleExplicit("billingPeriod").flatMap { value -> String? in
                let canonical = explicitMonth(value)
                guard let canonical else { return nil }
                let roleValues = FilenameQuality.sourceSignals(submittedPages).filter { $0.label == "billing period" }.map(\.value)
                let roleLines = submittedPages.flatMap { page -> [String] in
                    let lines = page.text.components(separatedBy: .newlines).map { FilenameQuality.fold($0).trimmingCharacters(in: .whitespaces) }
                    return lines.enumerated().compactMap { index,line -> String? in
                        for label in ["billing period","billing month","service period","periode de facturation"] where line.hasPrefix(label) {
                            let direct = String(line.dropFirst(label.count)).trimmingCharacters(in: CharacterSet(charactersIn: ": -"))
                            if !direct.isEmpty { return direct }
                            if index + 1 < lines.count {
                                let next = lines[index + 1]
                                let months = (FilenameQuality.monthNames + FilenameQuality.frenchMonths).joined(separator: "|")
                                if next.range(of: "^(?:" + months + #"|\d{4}[-/]|\d{1,2}[ /-])"#,options: .regularExpression) != nil { return next }
                            }
                            return nil
                        }
                        return nil
                    }
                }
                guard (roleValues + roleLines).contains(where: { explicitMonth($0) == canonical }) else {
                    warnings.append("Billing-period claim lacked a compatible explicit source period; omitted instead of deriving it from a point date.")
                    return nil
                }
                return canonical
            }
            let date = singleExplicit("documentDate")
            let safeFilename = FilenameQuality.readableAIProposal(filename)
            if safeFilename != filename { warnings.append("AI filename was normalized to a safe PDF basename; review before approval.") }
            var filing = FilingMetadata(filename: safeFilename, title: proposal.title,
                documentType: types.count <= 1 ? proposal.documentType : nil,
                documentDate: date.flatMap { DocumentDate(value: $0, precision: .day).isValid ? .init(value: $0, precision: .day) : nil },
                billingPeriod: period.flatMap { DocumentDate(value: $0, precision: .month).isValid ? $0 : nil },
                notebookID: notebooks.count == 1 ? NotebookCatalog(legacy: run.notebookCatalog ?? []).resolve(notebooks.first!) : nil,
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
