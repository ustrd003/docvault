import Foundation
import CryptoKit
import DocVaultCore
import DocVaultServices

@main
struct DiagnosticCommand {
    static func main() async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let args = CommandLine.arguments.dropFirst()
        if let path = args.first {
            let url = URL(fileURLWithPath: path)
            let before = SHA256.hash(data: try Data(contentsOf: url))
            let pdf = try await PDFTextExtractor.extract(from: url)
            guard pdf.pagesWithoutText.isEmpty else {
                print("PDF requires OCR; no AI request attempted. Original was not modified.")
                return
            }
            let report = await AppleLocalAIProvider().analyze(.init(text: pdf.text, allowedNotebooks: SyntheticBill.allowedNotebooks))
            let unchanged = before == SHA256.hash(data: try Data(contentsOf: url))
            let output = PDFDiagnosticOutput(pageCount: pdf.pages.count, textCharacters: pdf.text.count,
                originalUnchanged: unchanged, report: report)
            print(String(decoding: try encoder.encode(output), as: UTF8.self))
        } else {
            let report = await AppleLocalAIProvider().runSyntheticDiagnostic()
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
        }
    }
}

private struct PDFDiagnosticOutput: Encodable {
    let pageCount: Int
    let textCharacters: Int
    let originalUnchanged: Bool
    let report: DiagnosticReport
}
