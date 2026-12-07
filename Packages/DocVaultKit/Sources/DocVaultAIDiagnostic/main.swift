import Foundation
import CryptoKit
import DocVaultCore
import DocVaultServices

@main
struct DiagnosticCommand {
    static func main() async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let args = CommandLine.arguments.dropFirst()
        if args.first == "--ocr-benchmark" {
            guard let directory = args.dropFirst().first else { throw PDFExtractionError.unreadable }
            try await OCRBenchmark.run(directory: URL(fileURLWithPath: directory), includeAI: args.contains("--include-ai"))
            return
        }
        if let path = args.first {
            let url = URL(fileURLWithPath: path)
            let before = SHA256.hash(data: try Data(contentsOf: url))
            let pdf = try await PDFTextExtractor.extract(from: url)
            guard !pdf.hasIncompletePages && pdf.hasUsableText else {
                print("Extraction is incomplete or has no usable text; no AI request attempted. Original was not modified.")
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
