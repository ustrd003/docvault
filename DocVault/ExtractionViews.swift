import SwiftUI
import DocVaultCore

struct ExtractionOptionsView: View {
    @Binding var configuration: ExtractionConfiguration
    var vertical = false
    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())
        layout {
            Picker("Extraction", selection: $configuration.mode) {
                ForEach(ExtractionMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }.accessibilityIdentifier("extractionMode")
            Picker("Language", selection: Binding(get: { configuration.recognitionLanguages.joined(separator: ",") }, set: { configuration.recognitionLanguages = $0.components(separatedBy: ",") })) {
                Text("English").tag("en-US")
                Text("French").tag("fr-FR")
                Text("English + French").tag("en-US,fr-FR")
            }.accessibilityIdentifier("ocrLanguage")
            Picker("OCR DPI", selection: $configuration.renderDPI) {
                ForEach([150, 200, 300], id: \.self) { Text(String($0)).tag($0) }
            }
        }.controlSize(.small)
    }
}

struct ExtractionResultView: View {
    let result: DocumentExtractionResult
    var isActive = false
    var showSummary = true
    var showDiagnostics = true
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let summary = result.summary
            if showSummary {
            Text("Extraction: \(result.status == .processing && !isActive ? "interrupted — rerun" : result.status.rawValue)").font(.caption.bold())
            Text("Processed \(summary.processedPages)/\(summary.pageCount) • Existing \(summary.nativePages) • OCR \(summary.ocrPages) • Failed/skipped \(summary.failedOrSkippedPages)")
                .font(.caption).accessibilityIdentifier("extractionSummary")
            if result.hasIncompletePages { Text("Incomplete extraction. Missing/failed pages are not silently included as usable AI text. Review the original PDF.").foregroundStyle(.orange).font(.caption) }
            ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warning in Text(warning).font(.caption).foregroundStyle(.orange) }
            }
            if showDiagnostics {
            DisclosureGroup("Page extraction diagnostics") {
                ForEach(result.pages, id: \.number) { page in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Page \(page.number): \(page.method.rawValue), \(page.status.rawValue)").font(.caption.bold())
                        ForEach(Array(page.warnings.enumerated()), id: \.offset) { _, warning in Text(warning).font(.caption).foregroundStyle(.orange) }
                        if let quality = page.nativeQuality, !quality.isUsable { Text("Existing text check: " + quality.reasons.joined(separator: " ")).font(.caption).foregroundStyle(.secondary) }
                        if let score = page.meanRecognitionConfidence {
                            Text("Vision candidate recognition confidence: \(score, specifier: "%.2f"). This is not factual accuracy.").font(.caption).foregroundStyle(.secondary)
                        }
                        if let duration = page.ocrDurationSeconds { Text("Render/OCR: \(duration, specifier: "%.3f") s; \(page.renderWidth ?? 0) × \(page.renderHeight ?? 0) pixels").font(.caption) }
                        DisclosureGroup("Page text") { Text(page.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
                }
            }
            }
        }
    }
}
