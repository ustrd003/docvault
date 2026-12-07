import Foundation
import Darwin
import DocVaultCore
import DocVaultServices

private struct FixtureMeasurement: Encodable {
    let fixture: String
    let originalUnchanged: Bool
    let expectedTerms: [String]
    let recognizedExpectedTerms: [String]
    let extraction: DocumentExtractionResult
    let maximumResidentSetSizeBytes: Int64
}
private struct EndToEndMeasurement: Encodable {
    let durationSeconds: Double
    let inferenceDurationSeconds: Double?
    let generatedSuggestions: Bool
    let modelAvailable: Bool
    let originalUnchanged: Bool
    let savedCopyVerified: Bool
    let outcome: String
}
private struct BenchmarkReport: Encodable {
    let recordedAt: Date
    let engine: String
    let supportedEnglishAndFrench: Bool
    let memoryMetric: String
    let fixtures: [FixtureMeasurement]
    let endToEnd: EndToEndMeasurement?
}

enum OCRBenchmark {
    static func memoryHighWater() -> Int64 {
        var value = rusage()
        return getrusage(RUSAGE_SELF, &value) == 0 ? Int64(value.ru_maxrss) : -1
    }
    static func run(directory: URL, includeAI: Bool) async throws {
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(".docvault-synthetic-fixtures").path),
              let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("manifest.json"))) as? [String: Any],
              manifest["fictional"] as? Bool == true else { throw LibraryError.unsuitableRoot }
        let cases: [(String, ExtractionConfiguration, [String])] = [
            ("searchable-utility-bill", .init(), ["clearbrook", "water bill", "account", "000123", "june", "2026", "42.75"]),
            ("image-only-utility-bill", .init(), ["clearbrook", "water bill", "account", "000123", "june", "2026", "42.75"]),
            ("mixed-statement", .init(), ["clearbrook", "detail", "three"]),
            ("rotated-scan", .init(), ["clearbrook", "water", "june", "42.75"]),
            ("low-resolution-receipt", .init(), ["example", "market", "12.34"]),
            ("blank-page-document", .init(), ["clearbrook", "market"]),
            ("poor-text-layer", .init(), ["clearbrook", "water", "42.75"]),
            ("french-statement", .init(recognitionLanguages: ["fr-FR"]), ["facture", "electricite", "juin", "58,20"]),
            ("french-statement", .init(recognitionLanguages: ["en-US", "fr-FR"]), ["facture", "electricite", "juin", "58,20"]),
            ("french-statement", .init(recognitionLanguages: ["en-US"]), ["facture", "electricite", "juin", "58,20"]),
            ("large-mixed-document", .init(), ["clearbrook", "water", "synthetic page 24"]),
            ("misleading-fluent-layer", .init(), ["clearbrook", "water"]),
            ("misleading-fluent-layer", .init(mode: .forceOCR), ["clearbrook", "water"]),
            ("image-only-utility-bill", .init(mode: .forceOCR, renderDPI: 150), ["clearbrook", "water", "42.75"]),
            ("image-only-utility-bill", .init(mode: .forceOCR, renderDPI: 300), ["clearbrook", "water", "42.75"])
        ]
        var results: [FixtureMeasurement] = []
        for (name, configuration, expected) in cases {
            let url = directory.appendingPathComponent(name + ".pdf")
            let before = try LocalLibraryStore.checksum(of: url)
            let extraction = try await PDFTextExtractor.extract(from: url, configuration: configuration)
            let normalized = EvidenceValidator.normalizeWhitespace(extraction.text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            results.append(.init(fixture: name, originalUnchanged: before == (try LocalLibraryStore.checksum(of: url)),
                expectedTerms: expected, recognizedExpectedTerms: expected.filter(normalized.contains), extraction: extraction,
                maximumResidentSetSizeBytes: memoryHighWater()))
        }
        var endToEnd: EndToEndMeasurement?
        if includeAI {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-OCRBenchmark-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let source = directory.appendingPathComponent("image-only-utility-bill.pdf")
            let before = try LocalLibraryStore.checksum(of: source)
            let start = ContinuousClock.now
            let store = try await LocalLibraryStore.open(at: root)
            let imported = try await store.importPDF(from: source, importSource: "synthetic-benchmark")
            let provider = AppleLocalAIProvider()
            let available = await provider.readiness()
            try await InboxProcessor(store: store, provider: provider).process(imported.id)
            let review = try await store.document(imported.id)
            // This explicit scripted approval applies only to marked fictional benchmark fixtures.
            let saved = try await store.approve(imported.id, fields: review.editableFields, expectedRevision: review.revision.id)
            let verified = try LocalLibraryStore.checksum(of: await store.documentURL(saved.id)) == before
            await store.close()
            let reopened = try await LocalLibraryStore.open(at: root)
            let reopenedVerified = try LocalLibraryStore.checksum(of: await reopened.documentURL(saved.id)) == before
            await reopened.close()
            let elapsed = start.duration(to: ContinuousClock.now).components
            endToEnd = .init(durationSeconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
                inferenceDurationSeconds: review.aiProvider?.durationSeconds, generatedSuggestions: review.suggested != nil,
                modelAvailable: available.isAvailable, originalUnchanged: before == (try LocalLibraryStore.checksum(of: source)),
                savedCopyVerified: verified && reopenedVerified, outcome: review.reviewWarnings.joined(separator: " "))
        }
        let languages = try VisionOCRRecognizer.supportedLanguages()
        let report = BenchmarkReport(recordedAt: Date(), engine: VisionOCRRecognizer.engineSignature,
            supportedEnglishAndFrench: languages.contains("en-US") && languages.contains("fr-FR"),
            memoryMetric: "Darwin getrusage ru_maxrss: process lifetime resident high-water bytes, not per-page allocation or total GPU memory.",
            fixtures: results, endToEnd: endToEnd)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
    }
}
