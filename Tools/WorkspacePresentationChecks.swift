// Compile alongside the actual app presentation sources and DocVaultCore; no application/library writes.
import SwiftUI
import DocVaultCore

@MainActor final class LibraryViewModel: ObservableObject {
    func thumbnailURL(_ id: UUID) async -> URL? { nil }
}

@main struct WorkspacePresentationChecks {
    static func main() {
        let english = Locale(identifier: "en_US")
        let french = Locale(identifier: "fr_FR")
        let month = DocumentDate(value: "2026-11", precision: .month)
        let day = DocumentDate(value: "2026-12-02", precision: .day)
        let year = DocumentDate(value: "2026", precision: .year)
        precondition(WorkspacePresentation.date(month, locale: english) == "November 2026")
        precondition(WorkspacePresentation.date(day, locale: english) == "Dec 2, 2026")
        precondition(WorkspacePresentation.date(year, locale: english) == "2026")
        precondition(WorkspacePresentation.date(month, locale: french) == "novembre 2026")
        precondition(WorkspacePresentation.date(day, locale: french) == "2 déc. 2026")
        precondition(WorkspacePresentation.date(.init(value: "2026-99", precision: .month), locale: english) == "2026-99")
        precondition(month.value == "2026-11" && month.precision == .month)
        let name = "A descriptive bill.PDF"
        precondition(WorkspacePresentation.filename(name, hidePDFExtension: true) == "A descriptive bill")
        precondition(WorkspacePresentation.filename(name, hidePDFExtension: false) == name)
        precondition(WorkspacePresentation.filename("scan.pdf.backup", hidePDFExtension: true) == "scan.pdf.backup")
        precondition(name == "A descriptive bill.PDF")
        precondition(WorkspacePresentation.secondaryTitle("Electricity statement", filename: "Northstar electricity statement November 2026.pdf") == nil)
        precondition(WorkspacePresentation.secondaryTitle("Account adjustment", filename: "Northstar electricity statement November 2026.pdf") == "Account adjustment")
        print("13 presentation checks passed: partial dates, locale, invalid fallback, immutable values, filename display and informative titles")
    }
}
