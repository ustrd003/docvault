import Foundation
import PDFKit

/// Durable local handoff. Source print files are never moved or modified.
public enum PrintCaptureQueue {
    public static func retain(_ source:URL,in directory:URL) throws -> URL {
        let access=source.startAccessingSecurityScopedResource();defer { if access { source.stopAccessingSecurityScopedResource() } }
        let data=try Data(contentsOf:source)
        guard let pdf=PDFDocument(data:data),pdf.pageCount > 0,!pdf.isLocked else { throw LibraryError.invalidState }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let target=directory.appendingPathComponent(ProductionLibraryFiles.hash(data)+".pdf")
        if FileManager.default.fileExists(atPath:target.path) {
            guard try Data(contentsOf:target) == data else { throw LibraryError.integrityFailure };return target
        }
        try data.write(to:target,options:.atomic)
        guard try Data(contentsOf:target) == data else { throw LibraryError.integrityFailure }
        return target
    }
}
