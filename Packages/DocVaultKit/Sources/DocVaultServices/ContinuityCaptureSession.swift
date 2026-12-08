import AppKit
import PDFKit
import Foundation

/// Receives only user-requested native Continuity Camera payloads; never reads the general clipboard.
@MainActor public final class ContinuityCaptureSession {
    public let directory: URL
    public private(set) var files: [URL] = []
    public static var acceptedTypes: [NSPasteboard.PasteboardType] {
        [NSPasteboard.PasteboardType.pdf] + NSImage.imageTypes.filter { $0 != NSPasteboard.PasteboardType.pdf.rawValue }.map { NSPasteboard.PasteboardType($0) }
    }
    public init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-Continuity-\(UUID())")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    }
    public func close() { try? FileManager.default.removeItem(at:directory) }
    @discardableResult public func receive(_ pasteboard: NSPasteboard) throws -> [URL] {
        guard let items = pasteboard.pasteboardItems, !items.isEmpty, items.count <= 256 else { throw PDFExtractionError.unreadable }
        var staged: [URL] = []
        do {
            for item in items {
                guard let type = Self.acceptedTypes.first(where:{ item.types.contains($0) }), let data = item.data(forType:type), !data.isEmpty, data.count <= 50*1024*1024 else { throw PDFExtractionError.unreadable }
                if type == .pdf {
                    guard let pdf = PDFDocument(data:data), !pdf.isLocked, (1...256).contains(pdf.pageCount) else { throw PDFExtractionError.unreadable }
                } else { guard NSImage(data:data) != nil else { throw PDFExtractionError.unreadable } }
                let target = directory.appendingPathComponent("Capture-\(UUID()).\(type == .pdf ? "pdf" : "image")")
                try data.write(to:target,options:.withoutOverwriting)
                guard try Data(contentsOf:target) == data else { throw LibraryError.integrityFailure }
                staged.append(target)
            }
            files += staged; return staged
        } catch { for file in staged { try? FileManager.default.removeItem(at:file) }; throw error }
    }
}
