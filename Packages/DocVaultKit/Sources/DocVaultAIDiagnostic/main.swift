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
        if args.first == "--instruction-evaluation" {
            guard let path = args.dropFirst().first else { throw LibraryError.unsuitableRoot }
            try await InstructionEvaluation.run(output: URL(fileURLWithPath: path))
            return
        }
        if args.first == "--naming-replay" {
            guard let path = args.dropFirst().first else { throw LibraryError.unsuitableRoot }
            try await NamingEvaluation.replay(url: URL(fileURLWithPath: path))
            return
        }
        if args.first == "--naming-evaluation" {
            guard let path = args.dropFirst().first else { throw LibraryError.unsuitableRoot }
            try await NamingEvaluation.run(url: URL(fileURLWithPath: path))
            return
        }
        if args.first == "--analysis-recovery-benchmark" {
            guard let directory = args.dropFirst().first else { throw PDFExtractionError.unreadable }
            try await AnalysisBenchmark.cancellationAndRecovery(directory: URL(fileURLWithPath: directory))
            return
        }
        if args.first == "--analysis-benchmark" {
            guard let directory = args.dropFirst().first else { throw PDFExtractionError.unreadable }
            try await AnalysisBenchmark.run(directory: URL(fileURLWithPath: directory), names: Array(args.dropFirst(2)))
            return
        }
        if args.first == "--ocr-startup-probe" {
            guard let directory = args.dropFirst().first else { throw PDFExtractionError.unreadable }
            try OCRStartupProbe.run(directory: URL(fileURLWithPath: directory), prepare: args.contains("--prepare"))
            return
        }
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
            let hash = try LocalLibraryStore.checksum(of: url)
            let run = try await LongDocumentAnalyzer().analyze(extraction: pdf, documentID: UUID(), sourceSHA256: hash,
                extractionArtifact: "read-only CLI extraction", extractionSHA256: "in-memory")
            let report = DiagnosticReport(readiness: await AppleLocalAIProvider().readiness(), issues: run.warnings,
                durationSeconds: run.durationSeconds, outcome: run.coverage.label, filing: run.filing)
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
