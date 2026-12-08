// Compiles the actual app projection with DocVaultCore. Synthetic metadata only; no PDF/file reads.
import SwiftUI
import DocVaultCore

@MainActor final class LibraryViewModel: ObservableObject {
    func thumbnailURL(_ id: UUID) async -> URL? { nil }
}
@main struct NotebookNavigationBenchmark {
    static func main() async throws {
        var catalog = NotebookCatalog()
        for index in 0..<100 { try catalog.create(name: String(format: "Fictional Notebook %03d", index)) }
        let choices = catalog.choices
        let documents = (0..<5000).map { index -> DocumentMetadata in
            var value = DocumentMetadata(originalFilename: "Fictional \(index).pdf", sourceFormat: "pdf", fileSize: 100, sha256: String(repeating: "a", count: 64), importSource: "synthetic benchmark", now: Date(timeIntervalSince1970: Double(index)))
            value.reviewDraft = .init(filename: "Fictional household statement \(index).pdf", notebookID: choices[index % 100].id)
            value.status = index % 10 == 0 ? .cancelled : index % 3 == 0 ? .approved : .awaitingReview
            if value.status == .approved { value.approved = value.reviewDraft }
            return value
        }
        var countTimes: [Double] = [], navigationTimes: [Double] = [], filteredTimes: [Double] = []
        for _ in 0..<15 {
            let measures = await Task.detached {
                var start = Date()
                let counts = NotebookCatalog.documentCounts(documents)
                precondition(counts.values.reduce(0,+) == 4500)
                let countMS = Date().timeIntervalSince(start) * 1000
                start = Date()
                var displayed = 0
                for notebook in choices {
                    displayed += DocumentListProjection.records(documents, destination: notebook.id.uuidString, query: "", sort: "name").count
                }
                precondition(displayed == 4500)
                let navigationMS = Date().timeIntervalSince(start) * 1000
                start = Date()
                _ = DocumentListProjection.records(documents, destination: choices[1].id.uuidString, query: "statement", sort: "name")
                return (countMS, navigationMS, Date().timeIntervalSince(start) * 1000)
            }.value
            countTimes.append(measures.0); navigationTimes.append(measures.1); filteredTimes.append(measures.2)
        }
        func report(_ label: String, _ times: [Double]) {
            let sorted = times.sorted()
            print("\(label): median \(String(format: "%.3f", sorted[7])) ms; maximum \(String(format: "%.3f", sorted.last!)) ms (15 measured iterations)")
        }
        print("5000 synthetic documents, 100 notebooks, 4500 active assignments, 10 empty notebooks. Actual Core counts + app metadata projection; no PDFs, disk startup, thumbnails or full SwiftUI rendering measured.")
        report("One-pass counts", countTimes); report("Visit all 100 notebooks, name sorting", navigationTimes); report("One notebook plus filename/title filter", filteredTimes)
    }
}
