import Foundation

public enum FilenameIssue: String, Codable, Sendable, CaseIterable {
    case genericHeading, missingSubject, missingPurpose, missingIssuer, missingPeriod, machineStyle, redundantWording, unsupportedDetails, wrongDateRole, conflictingDate, sensitiveIdentifier
    public var message: String {
        switch self {
        case .genericHeading: "Filename is a broad document heading rather than a distinguishing description."
        case .missingSubject: "Filename omits a stated product, model, service or subject."
        case .missingPurpose: "Filename omits the document purpose/type, such as purchase receipt, order or utility bill."
        case .missingIssuer: "Filename omits the stated issuer needed to distinguish recurring or tax documents."
        case .missingPeriod: "Filename omits the applicable stated date or period, or uses a different date role."
        case .machineStyle: "Prefer readable words with spaces rather than underscores."
        case .redundantWording: "Filename repeats descriptive words unnecessarily."
        case .unsupportedDetails: "Some filename details could not be grounded in the submitted source; review them."
        case .wrongDateRole: "Filename uses a different date role instead of the applicable period or transaction date."
        case .conflictingDate: "Source dates conflict; do not silently select one for the filename."
        case .sensitiveIdentifier: "Filename includes a source identifier that should remain out of the name."
        }
    }
}
public struct FilenameAssessment: Codable, Equatable, Sendable {
    public let issues: [FilenameIssue]
    public let unsupportedTerms: [String]
    public var needsRefinement: Bool { issues.contains { $0 != .machineStyle && $0 != .redundantWording } }
    public var isGrounded: Bool { !issues.contains(.unsupportedDetails) && !issues.contains(.wrongDateRole) && !issues.contains(.conflictingDate) && !issues.contains(.sensitiveIdentifier) }
    public var penalty: Int { issues.reduce(0) { $0 + ([.unsupportedDetails,.wrongDateRole,.conflictingDate,.sensitiveIdentifier].contains($1) ? 100 : $1 == .genericHeading ? 40 : $1 == .machineStyle ? 1 : 20) } }
}
public struct FilenameReview: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case processing, completed, failed, cancelled }
    public let initialFilename: String
    public let initialAssessment: FilenameAssessment
    public var status: Status
    public let slices: [AnalysisSlice]
    public let promptTokens: Int
    public let budget: AnalysisBudget?
    public var dateOmissionApplied: Bool?
    public var alternatives: [String]?
    public var proposedFilename: String?
    public var acceptedFilename: String?
    public var finalAssessment: FilenameAssessment?
    public var evidence: [AnalysisFinding] = []
    public var durationSeconds: Double?
    public init(initialFilename: String, initialAssessment: FilenameAssessment, slices: [AnalysisSlice], promptTokens: Int, budget: AnalysisBudget? = nil) {
        self.initialFilename = initialFilename; self.initialAssessment = initialAssessment
        self.slices = slices; self.promptTokens = promptTokens; self.budget = budget; status = .processing
    }
}

/// A conservative semantic lint, not a naming template or a proof of factual correctness.
public enum FilenameQuality {
    public static func readableAIProposal(_ filename: String) -> String {
        FilenamePolicy.sanitize(filename.replacingOccurrences(of: "_", with: " "), fileExtension: "pdf")
    }
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive,.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    static func words(_ text: String) -> [String] { fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    static let generic: Set<String> = Set("order summary invoice statement bill receipt document confirmation purchase report correspondence form record monthly annual payment copy untitled synthetic fictional example demo transaction transactions appendix reference references of the and a an for from to in on at with by pdf".split(separator: " ").map(String.init))
    static let editorial: Set<String> = generic.union(Set("electric electricity water gas utility credit card bank investment retirement financial account tax wage income insurance home health medical laboratory lab blood count complete cbc vehicle maintenance service oil change repair owners owner user manual guide warranty limited coverage policy software license licence agreement contract reservation travel train rail flight journey trip booking retail shopping opening guidelines notice letter community purchase purchased goods services revised renewal effective results test benefits product instructions installation refrigerator mower robot printer receipt statement employer w w2 k 401k pro edition garden general terms conditions dates disputed conflicting undated unknown date not stated".split(separator: " ").map(String.init)))
    static let monthNames = ["january","february","march","april","may","june","july","august","september","october","november","december"]
    static let frenchMonths = ["janvier","fevrier","mars","avril","mai","juin","juillet","aout","septembre","octobre","novembre","decembre"]
    public static func sourceSignals(_ pages: [SourceTextPage]) -> [(label: String,value: String,page: Int)] {
        let labels = Set(["product","item","model","manufacturer","merchant","issuer","provider","subject","service","vehicle","billing period","statement period","coverage period","tax year","purchase date","transaction date","service date","specimen date","travel date","effective date","document date","invoice date","statement date","account number","policy number","license key","patient identifier","reservation"])
        return pages.filter { $0.status == .completed }.flatMap { page in page.text.components(separatedBy: .newlines).compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let label = fold(String(line[..<colon])).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard labels.contains(label), !value.isEmpty else { return nil }
            return (label,value,page.number)
        } }
    }
    /// Do not let an issue-date fallback overrule a period whose value was split onto another OCR line.
    public static func hasApplicablePeriodReference(_ pages: [SourceTextPage]) -> Bool {
        pages.contains { page in page.text.components(separatedBy: .newlines).contains { line in
            let value = fold(line).trimmingCharacters(in: .whitespaces)
            guard !value.hasPrefix("no "), !value.contains("not stated"), !value.contains("not provided"), !value.contains("unknown"), !value.contains("unavailable") else { return false }
            return value.range(of: #"\b(?:billing|statement|coverage|service)\s+period\b|\btax\s+year\b|periode de facturation"#,options: .regularExpression) != nil
        } }
    }
    /// Local ranking only: inspecting these pages does not credit them as AI-analyzed.
    public static func identifyingPageScore(_ page: SourceTextPage) -> Int {
        let signals = sourceSignals([page])
        return signals.reduce(0) { $0 + (["product","model","subject","billing period","statement period","purchase date","tax year"].contains($1.label) ? 5 : 1) }
    }
    static func dateKeys(_ value: String) -> [(year: String,month: Int?)] {
        let text = fold(value)
        let ns = text as NSString
        var result: [(String,Int?)] = []
        let iso = try! NSRegularExpression(pattern: #"\b(\d{4})-(0[1-9]|1[0-2])(?:-\d{2})?\b"#)
        for match in iso.matches(in: text,range: NSRange(location: 0,length: ns.length)) {
            result.append((ns.substring(with: match.range(at: 1)),Int(ns.substring(with: match.range(at: 2)))))
        }
        // Only unambiguous slash dates establish a month automatically; never infer a century.
        let numeric = try! NSRegularExpression(pattern: #"\b(\d{1,2})/(\d{1,2})/((?:19|20|21)\d{2})\b"#)
        for match in numeric.matches(in: text,range: NSRange(location: 0,length: ns.length)) {
            let first = Int(ns.substring(with: match.range(at: 1)))!; let second = Int(ns.substring(with: match.range(at: 2)))!
            let year = ns.substring(with: match.range(at: 3))
            if (1...12).contains(first) && second > 12 && second <= 31 { result.append((year,first)) }
            if (1...12).contains(second) && first > 12 && first <= 31 { result.append((year,second)) }
        }
        let years = try! NSRegularExpression(pattern: #"\b(?:19|20|21)\d{2}\b"#)
        let ys = years.matches(in: text,range: NSRange(location: 0,length: ns.length)).map { ns.substring(with: $0.range) }
        let monthWords = Set(words(text))
        let allMonths = monthNames + frenchMonths
        let named = try! NSRegularExpression(pattern: "\\b(" + allMonths.joined(separator: "|") + #")\s+(?:[0-3]?\d(?:st|nd|rd|th)?[,\s]+)?((?:19|20|21)\d{2})\b"#)
        var pairedMonths: Set<Int> = []
        for match in named.matches(in: text,range: NSRange(location: 0,length: ns.length)) {
            let monthText = ns.substring(with: match.range(at: 1))
            if let index = allMonths.firstIndex(of: monthText) {
                let month = index % 12 + 1; pairedMonths.insert(month)
                result.append((ns.substring(with: match.range(at: 2)),month))
            }
        }
        // A shared year can qualify a range such as June to July 2026, never cross-pair different years.
        if Set(ys).count == 1, let year = ys.first {
            for (index,month) in monthNames.enumerated() where !pairedMonths.contains(index+1) && (monthWords.contains(month) || monthWords.contains(frenchMonths[index])) {
                result.append((year,index+1))
            }
        }
        if result.isEmpty { result = ys.map { ($0,nil) } }
        return result
    }
    static func dateMatches(_ value: String, name: String) -> Bool {
        let required = dateKeys(value); let actual = dateKeys(name)
        guard !required.isEmpty else { return true } // Unknown formats cannot be assessed automatically.
        return required.allSatisfy { key in actual.contains { $0.year == key.year && (key.month == nil || $0.month == key.month) } }
    }
    /// Subtractive factual safeguard only: retain the AI's wording, omit a disputed recognizable date.
    public static func omittingDisputedDate(_ filename: String,pages: [SourceTextPage]) -> String? {
        guard assess(filename,pages: pages).issues.contains(.conflictingDate) else { return nil }
        var stem = (filename as NSString).deletingPathExtension
        let months = (monthNames + frenchMonths + ["février","août","décembre"]).joined(separator: "|")
        let patterns = [
            "\\b(?:(?:on|dated)\\s+)?(?:" + months + #")\s+(?:\d{1,2}(?:st|nd|rd|th)?[,\s]+)?\d{4}\b"#,
            #"\b\d{1,2}\s+(?:"# + months + #")\s+\d{4}\b"#,
            #"\b\d{4}-(?:0[1-9]|1[0-2])(?:-[0-3]\d)?\b"#,
            #"\b\d{1,2}/\d{1,2}/\d{4}\b"#
        ]
        for pattern in patterns { stem = stem.replacingOccurrences(of: pattern,with: "",options: [.regularExpression,.caseInsensitive]) }
        stem = stem.replacingOccurrences(of: #"\s*[-–—]+\s*[-–—]+\s*"#,with: " - ",options: .regularExpression)
        stem = stem.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—,;")))
        let candidate = readableAIProposal(stem + ".pdf")
        let after = assess(candidate,pages: pages)
        guard candidate != filename, after.isGrounded,
              !after.issues.contains(where: { [.genericHeading,.missingSubject,.missingPurpose].contains($0) }) else { return nil }
        return candidate
    }
    public static func assess(_ filename: String, pages: [SourceTextPage]) -> FilenameAssessment {
        let stem = (filename as NSString).deletingPathExtension
        let name = fold(stem); let tokens = words(stem)
        let source = fold(pages.filter { $0.status == .completed }.map(\.text).joined(separator: "\n"))
        let sourceWords = Set(words(source)); let signals = sourceSignals(pages)
        var issues: [FilenameIssue] = []
        if filename.contains("_") { issues.append(.machineStyle) }
        let meaningful = tokens.filter { !generic.contains($0) && !monthNames.contains($0) && !$0.allSatisfy(\.isNumber) }
        if meaningful.isEmpty { issues.append(.genericHeading) }
        let headings = pages.filter { $0.status == .completed }.flatMap { page in
            page.text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !fold($0).hasPrefix("synthetic") }.prefix(2)
        }.map(fold).joined(separator: "\n")
        let purchaseDocument = ["order summary","purchase receipt","retail receipt","order confirmation"].contains { headings.contains($0) }
        let utilityDocument = ["utility bill","electric bill","invoice summary"].contains { headings.contains($0) }
        if purchaseDocument && !tokens.contains(where: { ["purchase","receipt","order","shopping"].contains($0) }) { issues.append(.missingPurpose) }
        if utilityDocument && !tokens.contains(where: { ["bill","invoice","statement","billing"].contains($0) }) { issues.append(.missingPurpose) }
        let purposeChecks: [(String,[String])] = [("manual",["manual","guide"]),("warranty",["warranty"]),("software license",["license","licence"]),("reservation confirmation",["reservation","confirmation","ticket","booking"])]
        if purposeChecks.contains(where: { heading,aliases in headings.contains(heading) && !tokens.contains(where: aliases.contains) }) { issues.append(.missingPurpose) }
        let important = signals.filter { ["product","model","subject","service","vehicle"].contains($0.label) }
        let items = signals.filter { $0.label == "item" }
        if !important.isEmpty {
            let subjects = important.filter { $0.label != "model" }
            let subjectGroups = Dictionary(grouping: subjects,by: \.label)
            let broad: Set<String> = ["train","journey","city","complete","count","agreement","contract","insurance"]
            let subjectsMissing = subjectGroups.values.contains { alternatives in !alternatives.contains { signal in
                let all = words(signal.value).filter { !generic.contains($0) }
                let specific = all.filter { !broad.contains($0) }
                let needed = specific.isEmpty ? all : specific
                if tokens.contains("cbc") && ["complete","blood","count"].allSatisfy(all.contains) { return true }
                return needed.contains { tokens.contains($0) || ($0 == "electricity" && tokens.contains("electric")) }
            } }

            let models = important.filter { $0.label == "model" }
            let modelMissing = !models.isEmpty && !models.contains { fold(stem).contains(fold($0.value)) }
            if subjectsMissing || modelMissing { issues.append(.missingSubject) }
        } else if items.count > 1, let merchant = signals.first(where: { $0.label == "merchant" }), !words(merchant.value).contains(where: { tokens.contains($0) && !generic.contains($0) && $0 != "example" }) {
            issues.append(.missingSubject)
        }
        let periods = signals.filter { ["billing period","statement period","coverage period","tax year"].contains($0.label) }
        let recurring = !periods.isEmpty
        if recurring, let issuer = signals.first(where: { $0.label == "issuer" }) {
            let names = words(issuer.value).filter { !generic.contains($0) && !["energy","utility","services","software","laboratory","diagnostic","insurance","investments","association"].contains($0) }
            let keys = names.isEmpty ? words(issuer.value).filter { !generic.contains($0) } : names
            if !keys.isEmpty && !keys.contains(where: tokens.contains) { issues.append(.missingIssuer) }
        }
        let manual = name.contains("manual") || name.contains("guide")
        let dates = signals.filter { ["purchase date","transaction date","service date","specimen date","travel date","effective date","document date"].contains($0.label) }
        let invoiceDates = signals.filter { $0.label == "invoice date" }
        let possibleFallback = invoiceDates.isEmpty ? signals.filter { $0.label == "statement date" } : invoiceDates
        let fallbackDates = hasApplicablePeriodReference(pages) ? [] : possibleFallback
        let relevantDates = recurring ? periods : manual ? [] : dates.isEmpty ? fallbackDates : dates
        let groups = Dictionary(grouping: relevantDates, by: \.label)
        for values in groups.values {
            let unique = Set(values.map { fold($0.value) })
            if unique.count > 1 {
                let dated = !dateKeys(name).isEmpty
                if dated && !unique.allSatisfy({ dateMatches($0,name: name) }) { issues.append(.conflictingDate) }
            } else if let signal = values.first, !dateMatches(signal.value,name: name) {
                let value = signal.value
                let requiredYears = Set(dateKeys(value).map(\.year))
                let actualDates = dateKeys(name)
                let supportedCoverageYears = signal.label == "coverage period" && requiredYears.count > 1 && actualDates.allSatisfy { $0.month == nil } && requiredYears.isSubset(of: Set(actualDates.map(\.year)))
                if supportedCoverageYears { continue }
                issues.append(.missingPeriod)
                let required = dateKeys(value)
                if dateKeys(name).contains(where: { actual in !required.contains { $0.year == actual.year && (actual.month == nil || $0.month == actual.month) } }) { issues.append(.wrongDateRole) }
            }
        }
        let sensitive = signals.filter { ["account number","policy number","license key","patient identifier","reservation"].contains($0.label) }
        if sensitive.contains(where: { name.contains(fold($0.value)) }) { issues.append(.sensitiveIdentifier) }
        var supported = sourceWords
        if periods.isEmpty && dates.isEmpty && !fallbackDates.isEmpty {
            supported.formUnion(["issued","dated"])
        }
        for key in dateKeys(source) { if let month = key.month { supported.insert(monthNames[month-1]); supported.insert(frenchMonths[month-1]) } }
        let compactSource = source.filter { $0.isLetter || $0.isNumber }
        let unsupported = Set(tokens.filter { !supported.contains($0) && !compactSource.contains($0) && !editorial.contains($0) && !["s"].contains($0) }).sorted()
        if !unsupported.isEmpty { issues.append(.unsupportedDetails) }
        let descriptive = tokens.filter { !generic.contains($0) && !monthNames.contains($0) && !frenchMonths.contains($0) && !$0.allSatisfy(\.isNumber) }
        if Set(descriptive).count < descriptive.count { issues.append(.redundantWording) }
        return .init(issues: Array(Set(issues)).sorted { $0.rawValue < $1.rawValue }, unsupportedTerms: unsupported)
    }
}
