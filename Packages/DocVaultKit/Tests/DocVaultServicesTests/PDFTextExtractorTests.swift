import Foundation
import CoreGraphics
import CoreText
import Testing
import DocVaultCore
@testable import DocVaultServices

private func makePDF(_ texts: [String]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    for text in texts {
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 40, y: 700)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        ]
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)), context)
        context.endPDFPage()
    }
    context.closePDF()
    return url
}

@Test func extractionPreservesPagesAndSourceBytes() async throws {
    let url = try makePDF(["Fictional utility bill", "Service period: October to November 2026"])
    defer { try? FileManager.default.removeItem(at: url) }
    let before = try Data(contentsOf: url)
    let result = try await PDFTextExtractor.extract(from: url)
    #expect(result.pages.count == 2)
    #expect(result.pages[0].number == 1)
    #expect(result.pages[1].number == 2)
    #expect(result.text.contains("Fictional utility bill"))
    #expect(result.text.contains("October to November"))
    #expect(result.pagesWithoutText.isEmpty)
    #expect(try Data(contentsOf: url) == before)
}

@Test func blankPagesAreReportedForOCRInsteadOfSilentlySkipped() async throws {
    let url = try makePDF(["Text page", ""])
    defer { try? FileManager.default.removeItem(at: url) }
    let result = try await PDFTextExtractor.extract(from: url)
    #expect(result.pagesWithoutText == [2])
}

@Test func corruptPDFIsRejected() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("not a PDF".utf8).write(to: url)
    await #expect(throws: PDFExtractionError.self) { try await PDFTextExtractor.extract(from: url) }
}

@Test func excessivePagesAreRejected() async throws {
    let url = try makePDF(Array(repeating: "Synthetic page", count: 33))
    defer { try? FileManager.default.removeItem(at: url) }
    await #expect(throws: PDFExtractionError.self) { try await PDFTextExtractor.extract(from: url) }
}
