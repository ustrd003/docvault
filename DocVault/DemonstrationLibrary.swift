import AppKit
import CoreText
import DocVaultCore
import DocVaultServices

/// Fictional fixtures created only when a new dedicated demonstration root is first opened.
/// There is deliberately no reset or replacement operation.
enum DemonstrationLibrary {
    struct Sample {
        let issuer: String
        let title: String
        let filename: String
        let type: String
        let date: String
        let notebook: Int?
        let lines: [String]
        let saved: Bool
    }
    static let samples: [Sample] = [
        .init(issuer: "NORTHSTAR ENERGY", title: "Electricity statement", filename: "Northstar Energy electricity statement November 2026.pdf", type: "Utility bill", date: "2026-11", notebook: 0,
              lines: ["SERVICE PERIOD   November 1 – November 30, 2026", "FICTIONAL CUSTOMER   Avery Sample", "SERVICE ADDRESS   100 Example Lane, Sample City", "Electricity usage                    642 kWh", "Energy charges                       $82.40", "Service fee                          $12.00", "TOTAL DUE                            $94.40", "Payment due December 18, 2026"], saved: false),
        .init(issuer: "PAPER & PINE", title: "Desk lamp receipt", filename: "Paper and Pine brass desk lamp purchase December 2026.pdf", type: "Purchase receipt", date: "2026-12-02", notebook: 1,
              lines: ["PURCHASE RECEIPT   December 2, 2026", "Brass adjustable desk lamp           $68.00", "Sales tax                            $5.44", "TOTAL PAID                           $73.44", "Payment method   Fictional demonstration payment", "Thank you for shopping locally."], saved: true),
        .init(issuer: "HARBOR CREDIT UNION", title: "Monthly account statement", filename: "Harbor Credit Union monthly statement November 2026.pdf", type: "Financial statement", date: "2026-11", notebook: nil,
              lines: ["STATEMENT PERIOD   November 1 – November 30, 2026", "ACCOUNT HOLDER   Avery Sample · Fictional account", "Opening balance                      $2,400.00", "Deposits                             $1,800.00", "Withdrawals                          $1,125.00", "CLOSING BALANCE                       $3,075.00", "This is fictional demonstration data, not a financial record."], saved: true),
        .init(issuer: "CEDAR MUTUAL", title: "Home insurance coverage", filename: "Cedar Mutual home insurance coverage 2026–2027.pdf", type: "Insurance document", date: "2026-10-01", notebook: nil,
              lines: ["HOME INSURANCE   Coverage summary", "POLICYHOLDER   Avery Sample", "COVERAGE PERIOD   October 1, 2026 – September 30, 2027", "Dwelling coverage                    $280,000", "Personal property                    $80,000", "Annual premium                       $1,140.00", "Fictional demonstration only. No actual coverage is provided."], saved: false),
        .init(issuer: "LUMEN AUDIO", title: "LA-240 owner's manual", filename: "Lumen Audio LA-240 wireless speaker owner's manual.pdf", type: "Owner's manual", date: "2026", notebook: 2,
              lines: ["LA-240   WIRELESS SPEAKER", "OWNER'S MANUAL", "Getting started", "Connect the supplied power adapter. Press the power button.", "Pairing a device", "Hold the pairing button for three seconds, then select LA-240.", "Care and maintenance", "Clean with a soft dry cloth. Keep away from moisture.", "Fictional product for DocVault interface demonstration."], saved: true)
    ]
    static func seed(_ store: LocalLibraryStore) async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("DocVaultDemo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        for notebook in DemoNotebooks.choices { try await store.createNotebook(name: notebook.name, id: notebook.id) }
        for sample in samples {
            let url = scratch.appendingPathComponent(sample.filename)
            try makePDF(sample, at: url)
            let record = try await store.importPDF(from: url)
            let precision: DocumentDate.Precision = sample.date.count == 4 ? .year : sample.date.count == 7 ? .month : .day
            let fields = FilingMetadata(filename: sample.filename, title: sample.title, documentType: sample.type,
                documentDate: .init(value: sample.date, precision: precision), billingPeriod: sample.date.count == 7 ? sample.date : nil,
                notebookID: sample.notebook.map { DemoNotebooks.choices[$0].id }, tags: ["demonstration", sample.type.lowercased()], merchant: sample.issuer,
                summary: "Manually prepared fictional demonstration metadata. No AI analysis is implied.")
            try await store.saveDraft(record.id, draft: fields)
            if sample.saved {
                let current = try await store.document(record.id)
                _ = try await store.approve(record.id, fields: fields, expectedRevision: current.revision.id)
            } else {
                try await InboxProcessor(store: store).process(record.id, extractOnly: true)
            }
        }
    }
    private static func makePDF(_ sample: Sample, at url: URL) throws {
        var media = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &media, nil) else { throw CocoaError(.fileWriteUnknown) }
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(red: 0.13, green: 0.32, blue: 0.38, alpha: 1)); context.fill(CGRect(x: 0, y: 650, width: 612, height: 142))
        func text(_ text: String, x: Double = 48, y: Double, size: Double, color: CGColor = CGColor(gray: 0.18, alpha: 1), bold: Bool = false) {
            context.textPosition = CGPoint(x: x, y: y)
            let attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs)), context)
        }
        text(sample.issuer, y: 730, size: 23, color: CGColor(gray: 1, alpha: 1), bold: true)
        text(sample.title, y: 690, size: 16, color: CGColor(gray: 1, alpha: 1))
        for (index, line) in sample.lines.enumerated() { text(line, y: 600 - Double(index) * 38, size: 12) }
        context.setStrokeColor(CGColor(gray: 0.8, alpha: 1)); context.move(to: CGPoint(x: 48, y: 110)); context.addLine(to: CGPoint(x: 564, y: 110)); context.strokePath()
        text("DOCVAULT  /  FICTIONAL DEMONSTRATION  /  NO REAL PERSONAL DATA", y: 84, size: 9)
        text("1", x: 550, y: 55, size: 10)
        context.endPDFPage(); context.closePDF()
    }
}
