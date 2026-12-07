// Compile with WorkspaceSupport.swift and the already built DocVaultCore library.
// This measures the actual metadata projection, not PDF loading or a complete library startup.
import SwiftUI
import DocVaultCore

@MainActor final class LibraryViewModel: ObservableObject {
    func thumbnailURL(_ id: UUID) async -> URL? { nil } // Unused row dependency in this standalone harness.
}

@main struct WorkspaceProjectionBenchmark {
    static func main() async {
        let records = (0..<5000).map { index -> DocumentMetadata in
            var record = DocumentMetadata(originalFilename: "Fictional scan \(index).pdf", sourceFormat: "pdf", fileSize: 100,
                sha256: String(repeating: "0", count: 64), importSource: "synthetic benchmark", now: Date(timeIntervalSince1970: Double(index)))
            let kind = index % 5 == 0 ? "power bill" : "purchase receipt"
            record.reviewDraft = .init(filename: "Fictional issuer \(index) \(kind) November 2026.pdf", title: "Fictional \(kind)", billingPeriod: "2026-11")
            record.status = index % 7 == 0 ? .cancelled : .awaitingReview
            return record
        }
        for (query, sort) in [("", "import"), ("", "name"), ("", "date"), ("power", "name")] {
            var timings: [Double] = []
            var count = 0
            for _ in 0..<9 {
                let start = Date()
                count = await Task.detached(priority: .userInitiated) {
                    DocumentListProjection.records(records, destination: "all", query: query, sort: sort).count
                }.value
                timings.append(Date().timeIntervalSince(start) * 1000)
            }
            timings.sort()
            print("5000 synthetic metadata records; query=\(query.isEmpty ? "<empty>" : query); sort=\(sort); results=\(count); median=\(String(format: "%.2f", timings[4])) ms; max=\(String(format: "%.2f", timings[8])) ms")
        }
    }
}
