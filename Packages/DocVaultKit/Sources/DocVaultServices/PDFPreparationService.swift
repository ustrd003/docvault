import Foundation
import PDFKit
import AppKit
import DocVaultCore

public struct PreparedPDF: Sendable {
    public let url: URL
    public let provenance: PDFPreparationProvenance
    public let sourceURLs: [UUID: URL]
}
/// Private source snapshots and editable page references; never mutates the library or source PDFs.
@MainActor public final class PDFPreparationSession {
    public let id = UUID()
    public let directory: URL
    public private(set) var sources: [PDFPreparationSource] = []
    public private(set) var pages: [PDFPreparationPage] = []
    private var documents: [UUID: PDFDocument] = [:]
    private var sourceURLs: [UUID: URL] = [:]
    public init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-Preparation-\(UUID())")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    }
    public func close() { try? FileManager.default.removeItem(at:directory) }
    public func add(_ url: URL, documentID: UUID? = nil) throws {
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size <= 50*1024*1024 else { throw PDFExtractionError.oversized }
        let hash = try LocalLibraryStore.checksum(of:url), sourceID = UUID()
        let snapshot = directory.appendingPathComponent(sourceID.uuidString)
        try FileManager.default.copyItem(at:url,to:snapshot)
        do {
            guard try LocalLibraryStore.checksum(of:snapshot) == hash, try LocalLibraryStore.checksum(of:url) == hash else { throw LibraryError.integrityFailure }
            let document: PDFDocument
            let file = try FileHandle(forReadingFrom:snapshot)
            let header = try file.read(upToCount:1024) ?? Data(); try file.close()
            if header.range(of:Data("%PDF-".utf8)) != nil {
                guard let pdf = PDFDocument(url:snapshot) else { throw PDFExtractionError.unreadable }
                guard !pdf.isLocked else { throw PDFExtractionError.locked }; document = pdf
            } else if let image = NSImage(contentsOf:snapshot), let page = PDFPage(image:image) { document = PDFDocument(); document.insert(page,at:0) }
            else { throw PDFExtractionError.unreadable }
            guard document.pageCount > 0, pages.count + document.pageCount <= 256 else { throw PDFExtractionError.tooManyPages }
            documents[sourceID] = document; sourceURLs[sourceID] = snapshot
            sources.append(.init(id:sourceID,documentID:documentID,originalFilename:url.lastPathComponent,sha256:hash,archivePath:"preparation-sources/\(sourceID.uuidString).bin"))
            pages += (1...document.pageCount).map { .init(sourceID:sourceID,page:$0) }
        } catch { try? FileManager.default.removeItem(at:snapshot); throw error }
    }
    public func page(_ reference: PDFPreparationPage) throws -> PDFPage {
        guard let original = documents[reference.sourceID]?.page(at:reference.page-1), let page = original.copy() as? PDFPage else { throw LibraryError.invalidState }
        page.rotation = (original.rotation + reference.rotation + 360) % 360; return page
    }
    public func rotate(_ selection: Set<UUID>, degrees: Int) throws {
        guard [90,180,270].contains(degrees) else { throw LibraryError.invalidState }
        for i in pages.indices where selection.contains(pages[i].id) { pages[i].rotation = (pages[i].rotation+degrees)%360 }
    }
    public func move(_ selection: Set<UUID>, offset: Int) {
        guard [-1,1].contains(offset) else { return }
        let indices = offset < 0 ? Array(pages.indices) : Array(pages.indices.reversed())
        for i in indices where selection.contains(pages[i].id) {
            let target = i+offset
            if pages.indices.contains(target), !selection.contains(pages[target].id) { pages.swapAt(i,target) }
        }
    }
    public func remove(_ selection: Set<UUID>) throws {
        guard pages.contains(where:{ !selection.contains($0.id) }) else { throw LibraryError.invalidMetadata(["Keep at least one page."]) }
        pages.removeAll { selection.contains($0.id) }
    }
    public func document(selection: Set<UUID>? = nil) throws -> PDFDocument {
        let chosen = selection.map { ids in pages.filter { ids.contains($0.id) } } ?? pages
        guard !chosen.isEmpty else { throw LibraryError.invalidState }
        let output = PDFDocument(); for reference in chosen { output.insert(try page(reference),at:output.pageCount) }; return output
    }
    public func prepare(selection: Set<UUID>? = nil, kind: String = "pdf-preparation") throws -> PreparedPDF {
        let chosen = selection.map { ids in pages.filter { ids.contains($0.id) } } ?? pages
        let output = try document(selection:selection)
        let url = directory.appendingPathComponent("Prepared-\(UUID()).pdf")
        guard let data = output.dataRepresentation(), data.count <= 50*1024*1024 else { throw PDFExtractionError.oversized }
        try data.write(to:url,options:.withoutOverwriting)
        guard let verified = PDFDocument(url:url), verified.pageCount == chosen.count else { throw LibraryError.integrityFailure }
        for source in sources { guard try LocalLibraryStore.checksum(of:sourceURLs[source.id]!) == source.sha256 else { throw LibraryError.integrityFailure } }
        return .init(url:url,provenance:.init(sessionID:id,kind:kind,sources:sources,pages:chosen),sourceURLs:sourceURLs)
    }
    /// No OCR: uncertain raster marks remain unclassified. Existing extraction can provide stronger indicators.
    public func blankIndicator(_ reference: PDFPreparationPage) throws -> Bool {
        let p = try page(reference)
        guard (p.string ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        let image = p.thumbnail(of:NSSize(width:600,height:800),for:.cropBox)
        guard let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return false }
        return PageVisualInspector.assess(cg).confidentlyBlank
    }
}
public enum NativeScanProfileStore {
    private struct Envelope: Codable { var schemaVersion = 1; let profiles: [NativeScanProfile] }
    public static func load(from url: URL) throws -> [NativeScanProfile] {
        guard FileManager.default.fileExists(atPath:url.path) else { return [] }
        let value = try JSONDecoder().decode(Envelope.self,from:Data(contentsOf:url))
        guard value.schemaVersion == 1 else { throw LibraryError.invalidState }; try validate(value.profiles); return value.profiles
    }
    public static func save(_ profiles:[NativeScanProfile],to url:URL) throws {
        try validate(profiles)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(Envelope(profiles:profiles)).write(to:url,options:.atomic)
    }
    private static func validate(_ values:[NativeScanProfile]) throws {
        guard values.count <= 100, Set(values.map(\.id)).count == values.count, values.allSatisfy({ !$0.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.name.count <= 100 && (50...1200).contains($0.resolution) && [0,1,2,3].contains($0.unit) && $0.pixelDataType <= 9 }) else { throw LibraryError.invalidState }
    }
}
