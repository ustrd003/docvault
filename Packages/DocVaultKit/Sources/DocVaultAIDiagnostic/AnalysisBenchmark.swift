import Foundation
import Darwin
import Vision
import PDFKit
import CoreText
import DocVaultCore
import DocVaultServices

enum AnalysisBenchmark {
    static func cancellationAndRecovery(directory: URL) async throws {
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(".docvault-synthetic-fixtures").path) else { throw LibraryError.unsuitableRoot }
        let url = directory.appendingPathComponent("owners-manual.pdf")
        let hash = try LocalLibraryStore.checksum(of: url)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-Synthetic-Analysis-" + UUID().uuidString)
        let store = try await LocalLibraryStore.open(at: root)
        let record = try await store.importPDF(from: url)
        let gate = ExtractionCancellation()
        let stream = AsyncStream<Bool>.makeStream()
        let task = Task {
            defer { stream.continuation.finish() }
            try await InboxProcessor(store: store).process(record.id, configuration: .init(mode: .existingTextOnly), analysisMode: .deep,
                analysisProgress: { value in if value.plannedChunks > 0 && value.completedChunks == 0 { stream.continuation.yield(true) } }, cancellation: gate)
        }
        var iterator = stream.stream.makeAsyncIterator()
        _ = await iterator.next()
        try await Task.sleep(for: .milliseconds(500))
        let began = Date(); gate.cancel(); task.cancel()
        try await task.value
        let cancellationSeconds = Date().timeIntervalSince(began)
        let cancelled = try await store.analysisRun(record.id)
        await store.close()
        let reopened = try await LocalLibraryStore.open(at: root)
        // Continue on-device after a real disk reopen, preserving immutable completed chunks.
        try await InboxProcessor(store: reopened).process(record.id, configuration: .init(mode: .existingTextOnly), analysisMode: .deep)
        let recovered = try await reopened.analysisRun(record.id)
        let savedURL = try await reopened.documentURL(record.id)
        let sourceUnchanged = hash == (try LocalLibraryStore.checksum(of: url))
        let copyUnchanged = hash == (try LocalLibraryStore.checksum(of: savedURL))
        let unchanged = sourceUnchanged && copyUnchanged
        await reopened.close()
        struct Result: Encodable { let cancellationSeconds: Double; let cancelled: AnalysisRun?; let recovered: AnalysisRun?; let originalUnchanged: Bool; let syntheticRoot: String }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        print(String(decoding: try encoder.encode(Result(cancellationSeconds: cancellationSeconds, cancelled: cancelled, recovered: recovered, originalUnchanged: unchanged, syntheticRoot: root.path)), as: UTF8.self))
        // Retain the owned synthetic root for inspection; the benchmark has no cleanup side effect.
    }
    static func run(directory: URL, names: [String]) async throws {
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(".docvault-synthetic-fixtures").path),
              let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("manifest.json"))) as? [String: Any],
              manifest["fictional"] as? Bool == true else { throw LibraryError.unsuitableRoot }
        let provider = AppleLocalAIProvider()
        let readiness = await provider.readiness()
        guard readiness.isAvailable else { print(readiness.message); return }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let fixtures = names.isEmpty ? ["short-utility-bill", "insurance-policy", "owners-manual", "metadata-near-end", "contradictory-values", "instruction-like-text"] : names
        for name in fixtures {
            guard !name.contains("/"), !name.contains(".."), (manifest["fixtures"] as? [String: Any])?[name] != nil else { throw LibraryError.unsafePath }
            let url = directory.appendingPathComponent(name + ".pdf")
            let hash = try LocalLibraryStore.checksum(of: url)
            let extraction = try await PDFTextExtractor.extract(from: url, configuration: .init(mode: .existingTextOnly))
            let extractionHash = "benchmark-in-memory"
            for mode in AnalysisMode.allCases {
                let run = try await LongDocumentAnalyzer(provider: provider).analyze(extraction: extraction, documentID: UUID(), sourceSHA256: hash,
                    extractionArtifact: name + ":in-memory", extractionSHA256: extractionHash, mode: mode,
                    progress: { progress in
                        let line = "\(name) \(mode.rawValue): \(progress.completedChunks)/\(progress.plannedChunks) chunks\n"
                        FileHandle.standardError.write(Data(line.utf8))
                    })
                struct Result: Encodable { let fixture: String; let originalUnchanged: Bool; let maximumResidentSetSizeBytes: Int64; let run: AnalysisRun }
                let result = Result(fixture: name, originalUnchanged: hash == (try LocalLibraryStore.checksum(of: url)), maximumResidentSetSizeBytes: OCRBenchmark.memoryHighWater(), run: run)
                print(String(decoding: try encoder.encode(result), as: UTF8.self)); fflush(stdout)
            }
        }
    }
}

enum OCRStartupProbe {
    static func run(directory: URL, prepare: Bool) throws {
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(".docvault-synthetic-fixtures").path) else { throw LibraryError.unsuitableRoot }
        var measurements: [String: Double] = [:]
        func measure<T>(_ label: String, _ work: () throws -> T) rethrows -> T {
            let start = Date(); defer { measurements[label] = Date().timeIntervalSince(start) }; return try work()
        }
        let languages = try measure("languageQuerySeconds") { try VisionOCRRecognizer.supportedLanguages() }
        guard languages.contains("en-US") else { throw OCRRecognitionError.unsupportedLanguages }
        let image: CGImage = try measure("pdfOpenAndRenderSeconds") {
            let pdf = try { () throws -> PDFDocument in
                guard let pdf = PDFDocument(url: directory.appendingPathComponent("image-only-utility-bill.pdf")), pdf.pageCount == 1 else { throw PDFExtractionError.unreadable }; return pdf
            }()
            let context = CGContext(data: nil, width: 1275, height: 1650, bitsPerComponent: 8, bytesPerRow: 1275 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0,y: 0,width: 1275,height: 1650)); context.scaleBy(x: 1275/612, y: 1650/792)
            pdf.page(at: 0)!.draw(with: .mediaBox, to: context); return context.makeImage()!
        }
        func perform(_ image: CGImage, label: String) throws {
            let request = measure(label + "RequestConfigurationSeconds") { let r = VNRecognizeTextRequest(); r.revision = VNRecognizeTextRequestRevision3; r.recognitionLevel = .accurate; r.recognitionLanguages = ["en-US"]; r.usesLanguageCorrection = true; return r }
            let handler = measure(label + "HandlerConstructionSeconds") { VNImageRequestHandler(cgImage: image, options: [:]) }
            try measure(label + "PerformSeconds") { try handler.perform([request]) }
            measurements[label + "RecognizedLines"] = Double(request.results?.count ?? 0)
        }
        if prepare {
            let context = CGContext(data: nil, width: 320, height: 100, bitsPerComponent: 8, bytesPerRow: 1280, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(gray: 1,alpha: 1)); context.fill(CGRect(x: 0,y: 0,width: 320,height: 100)); context.textPosition = CGPoint(x: 10,y: 40)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Fictional OCR preparation", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 16,nil)])),context)
            try perform(context.makeImage()!, label: "optionalPreparation")
        }
        try perform(image, label: "firstBill"); try perform(image, label: "secondBill"); try perform(image, label: "thirdBill")
        measurements["processMaximumRSSBytes"] = Double(OCRBenchmark.memoryHighWater())
        print(String(decoding: try JSONSerialization.data(withJSONObject: measurements, options: [.prettyPrinted,.sortedKeys]), as: UTF8.self))
    }
}
