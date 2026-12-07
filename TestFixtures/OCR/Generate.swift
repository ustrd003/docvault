// Native, dependency-free fixture generator. Fictional data only; never reads personal documents.
import Foundation
import CoreGraphics
import CoreText
import PDFKit

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "TestFixtures/OCR/Generated", isDirectory: true)
let marker = output.appendingPathComponent(".docvault-synthetic-fixtures")
if FileManager.default.fileExists(atPath: output.path) {
    let contents = try FileManager.default.contentsOfDirectory(atPath: output.path)
    guard contents.isEmpty || FileManager.default.fileExists(atPath: marker.path) else {
        fputs("Refusing to overwrite an unmarked nonempty directory. Use a dedicated synthetic fixture folder.\n", stderr)
        exit(1)
    }
}
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try Data("DocVault synthetic OCR fixtures only\n".utf8).write(to: marker)
let bill = ["SYNTHETIC DOCUMENT - FICTIONAL DATA ONLY", "Clearbrook Example Water Utility", "Water Bill", "Customer: Morgan Example", "Service: 123 Fictional Lane, Sampletown ZZ 00000", "Account: DEMO-000123", "Billing period: June 2026", "Statement date: July 2, 2026", "Amount due: USD 42.75", "Water usage: 3,000 gallons"]
let receipt = ["SYNTHETIC RECEIPT - FICTIONAL DATA", "Example Market", "Receipt 2026-06-15", "Bread 3.25", "Fruit 9.09", "Total USD 12.34", "Thank you"]
let french = ["DOCUMENT SYNTHETIQUE - DONNEES FICTIVES", "Services Exemple de Montréal", "Facture d’électricité", "Client: Camille Exemple", "Adresse: 123 rue Fictive", "Période: juin 2026", "Montant total: 58,20 CAD", "Merci pour votre paiement"]

func drawLines(_ lines: [String], context: CGContext, fontSize: CGFloat = 17) {
    let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
    let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
    for (index, line) in lines.enumerated() {
        context.textPosition = CGPoint(x: 40, y: 740 - CGFloat(index) * 27)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes)), context)
    }
}
func image(_ lines: [String], dpi: CGFloat = 150) -> CGImage {
    let w = Int(612 * dpi / 72), h = Int(792 * dpi / 72)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.scaleBy(x: dpi / 72, y: dpi / 72); c.setFillColor(CGColor(gray: 0, alpha: 1)); drawLines(lines, context: c)
    return c.makeImage()!
}
enum Page { case native([String]), scan([String], CGFloat), poor([String], [String]), blank }
func write(_ name: String, pages: [Page], rotation: Int? = nil, password: Bool = false) throws {
    let url = output.appendingPathComponent(name + ".pdf")
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = CGContext(url as CFURL, mediaBox: &box, nil)!
    for page in pages {
        autoreleasepool {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            switch page {
            case .native(let lines): drawLines(lines, context: context)
            case .scan(let lines, let dpi): context.draw(image(lines, dpi: dpi), in: box)
            case .poor(let lines, let hidden):
                context.saveGState(); context.setAlpha(0); drawLines(hidden, context: context); context.restoreGState()
                context.draw(image(lines), in: box)
            case .blank: break
            }
            context.endPDFPage()
        }
    }
    context.closePDF()
    if let rotation {
        let document = PDFDocument(url: url)!; document.page(at: 0)!.rotation = rotation
        guard document.write(to: url) else { fatalError("Could not write rotated fixture") }
    }
    if password {
        let document = PDFDocument(url: url)!
        guard document.write(to: url, withOptions: [.userPasswordOption: "synthetic-only", .ownerPasswordOption: "fixture-owner"]) else { fatalError("Could not write protected fixture") }
    }
}
try write("searchable-utility-bill", pages: [.native(bill)])
try write("image-only-utility-bill", pages: [.scan(bill, 150)])
try write("mixed-statement", pages: [.native(bill), .scan(bill + ["Statement detail page two"], 150), .native(["SYNTHETIC STATEMENT", "Final statement page three", "All figures are fictional"])])
try write("rotated-scan", pages: [.scan(bill, 150)], rotation: 90)
try write("rotated-scan-180", pages: [.scan(bill, 150)], rotation: 180)
try write("rotated-scan-270", pages: [.scan(bill, 150)], rotation: 270)
try write("low-resolution-receipt", pages: [.scan(receipt, 55)])
try write("blank-page-document", pages: [.native(bill), .blank, .scan(receipt, 150)])
try write("poor-text-layer", pages: [.poor(bill, [String(repeating: "Z", count: 100)])])
try write("misleading-fluent-layer", pages: [.poor(bill, ["Fictional administrative memorandum", "This invisible text layer does not describe the visible utility bill."])])
try write("french-statement", pages: [.scan(french, 150)])
try write("large-mixed-document", pages: (1...24).map {
    let lines = bill + ["Synthetic page \($0)", "Statement narrative: all figures on this page are fictional.", "Retain this statement for synthetic testing only."]
    return $0 % 6 == 0 ? .scan(lines, 150) : .native(lines)
})
try write("password-protected", pages: [.native(bill)], password: true)
var emptyPDF = "%PDF-1.4\n"
var offsets = [0]
for (index, object) in ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [] /Count 0 >>"].enumerated() {
    offsets.append(emptyPDF.utf8.count)
    emptyPDF += "\(index + 1) 0 obj\n\(object)\nendobj\n"
}
let xref = emptyPDF.utf8.count
emptyPDF += "xref\n0 3\n0000000000 65535 f \n"
for offset in offsets.dropFirst() { emptyPDF += String(format: "%010d 00000 n \n", offset) }
emptyPDF += "trailer\n<< /Size 3 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
try Data(emptyPDF.utf8).write(to: output.appendingPathComponent("empty.pdf"))
try Data("This is deliberately not a PDF".utf8).write(to: output.appendingPathComponent("corrupt.pdf"))
try Data("DocVault synthetic OCR fixtures only\n".utf8).write(to: output.appendingPathComponent(".docvault-synthetic-fixtures"))
let manifest: [String: Any] = ["schemaVersion":1, "purpose":"synthetic OCR regression fixtures", "fictional":true,
    "expectedEnglishTerms":["clearbrook","water","june","2026","42.75"],
    "expectedFrenchTerms":["services","exemple","facture","electricite","juin","2026"],
    "defaultRasterDPI":150, "lowResolutionDPI":55, "largeDocumentPages":24]
try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("manifest.json"))
print("Generated fictional OCR fixtures at \(output.path)")
