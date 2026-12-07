import Foundation
import PDFKit

public struct ExtractedPDFPage: Sendable {
    public let number: Int
    public let text: String
}

public struct ExtractedPDF: Sendable {
    public let pages: [ExtractedPDFPage]
    public var text: String { pages.map { "Page \($0.number)\n\($0.text)" }.joined(separator: "\n\n") }
    public var pagesWithoutText: [Int] {
        pages.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.number)
    }
}

public enum PDFExtractionError: Error, LocalizedError {
    case oversized, unreadable, locked, tooManyPages, empty
    public var errorDescription: String? {
        switch self {
        case .oversized: "This diagnostic supports PDFs up to 50 MB."
        case .unreadable: "The PDF could not be read. Check that it is downloaded and valid."
        case .locked: "Unlock the PDF before testing it."
        case .tooManyPages: "This diagnostic supports up to 32 pages. No pages were silently skipped."
        case .empty: "The PDF has no pages."
        }
    }
}

public enum PDFTextExtractor {
    /// Read-only. Keep PDFKit objects confined to the worker; only value types leave it.
    public static func extract(from url: URL) async throws -> ExtractedPDF {
        try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else { throw PDFExtractionError.unreadable }
            guard let size = values.fileSize, size <= 50 * 1024 * 1024 else { throw PDFExtractionError.oversized }
            guard let pdf = PDFDocument(url: url) else { throw PDFExtractionError.unreadable }
            guard !pdf.isLocked else { throw PDFExtractionError.locked }
            guard pdf.pageCount > 0 else { throw PDFExtractionError.empty }
            guard pdf.pageCount <= 32 else { throw PDFExtractionError.tooManyPages }
            var pages: [ExtractedPDFPage] = []
            for index in 0..<pdf.pageCount {
                try Task.checkCancellation()
                guard let page = pdf.page(at: index) else { throw PDFExtractionError.unreadable }
                pages.append(.init(number: index + 1, text: page.string ?? ""))
            }
            return ExtractedPDF(pages: pages)
        }.value
    }
}
