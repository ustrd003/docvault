import Foundation
import CryptoKit
import DocVaultCore
#if canImport(FoundationXML)
import FoundationXML
#endif

struct MigrationParsedNote: Codable {
    var ordinal: Int, title = "", created = "", updated = ""
    var tags: [String] = [], attributes: [String:String] = [:], resources: [MigratedResource] = []
    var warnings: [String] = [], files: [MigratedFile] = [], invalid = false, hasText = false
}
/// A fresh full-source parse, deliberately independent of capped inspection records.
final class ENEXMigrationParser: NSObject, XMLParserDelegate {
    let directory: URL, cancelled: @Sendable () -> Bool
    var notes: [MigrationParsedNote] = [], exportAttributes: [String:String] = [:], failure: Error?
    private var path: [String] = [], note: MigrationParsedNote?, resource: MigratedResource?
    private var xml: FileHandle?, enml: FileHandle?, attachment: FileHandle?
    private var text = "", quantum = "", md5 = Insecure.MD5(), padded = false
    private var ordinal = 0, resourceIndex = 0, seenData = false
    private var decodedBuffer=Data()
    private(set) var attachmentWriteCount=0
    private func flushDecodedAttachment() throws {
        guard !decodedBuffer.isEmpty else { return }
        try attachment?.write(contentsOf:decodedBuffer)
        md5.update(data:decodedBuffer); attachmentWriteCount += 1
        decodedBuffer.removeAll(keepingCapacity:true)
    }
    init(directory: URL, cancelled: @escaping @Sendable () -> Bool) { self.directory = directory; self.cancelled = cancelled }
    deinit { try? xml?.close(); try? enml?.close(); try? attachment?.close() }
    static func parse(_ source: URL, into directory: URL, cancelled: @escaping @Sendable () -> Bool) throws -> ENEXMigrationParser {
        // Same security preflight as inspection; no DTD/entity fetching or expansion.
        guard let stream = InputStream(url: source) else { throw LibraryError.invalidState }
        stream.open(); defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 32768), tail = Data()
        while true {
            if cancelled() { throw CancellationError() }
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { throw LibraryError.integrityFailure }; if count == 0 { break }
            let bytes = Data(buffer.prefix(count)); if bytes.contains(0) { throw ENEXInspectionError.invalid("Migration requires UTF-8 ENEX without NUL bytes.") }
            tail.append(bytes); if tail.range(of: Data("<!ENTITY".utf8)) != nil { throw ENEXInspectionError.invalid("Custom XML entities are unsupported for safe migration.") }; tail = Data(tail.suffix(8))
        }
        guard let input = InputStream(url: source) else { throw LibraryError.invalidState }
        let delegate = ENEXMigrationParser(directory: directory, cancelled: cancelled)
        let parser = XMLParser(stream: input); parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = delegate
        let success = parser.parse()
        if let failure = delegate.failure { throw failure }
        guard success, delegate.path.isEmpty else { throw ENEXInspectionError.invalid("Malformed ENEX; no notes published. Verified archive retained.") }
        return delegate
    }
    private var noteDirectory: URL { directory.appendingPathComponent(String(ordinal)) }
    private func handle(_ url: URL) throws -> FileHandle {
        guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw LibraryError.invalidState }
        return try FileHandle(forWritingTo: url)
    }
    private func write(_ string: String, to handle: FileHandle?) throws { try handle?.write(contentsOf: Data(string.utf8)) }
    private func escaped(_ value: String, attribute: Bool = false) -> String {
        var s = value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        if attribute { s = s.replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "\r", with: "&#13;").replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\t", with: "&#9;") }; return s
    }
    private func run(_ parser: XMLParser, _ body: () throws -> Void) { do { if cancelled() { throw CancellationError() }; try body() } catch { failure = error; parser.abortParsing() } }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        run(parser) {
            if path.isEmpty { guard name == "en-export" else { throw LibraryError.invalidState }; exportAttributes = attributes }
            path.append(name); text = ""
            guard path.count <= 128 else { throw ENEXInspectionError.invalid("XML nesting exceeds safe migration limit; archive preserved.") }
            if path == ["en-export","note"] {
                ordinal += 1; resourceIndex = 0; note = MigrationParsedNote(ordinal: ordinal)
                try FileManager.default.createDirectory(at: noteDirectory.appendingPathComponent("resources"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                xml = try handle(noteDirectory.appendingPathComponent("source-note.xml")); enml = try handle(noteDirectory.appendingPathComponent("content.enml"))
                for (key,value) in attributes { note?.attributes["note.@\(key)"] = value }
            }
            if note != nil {
                let attrs = attributes.sorted { $0.key < $1.key }.map { " \($0.key)=\"\(escaped($0.value, attribute: true))\"" }.joined()
                try write("<\(name)\(attrs)>", to: xml)
            }
            if path == ["en-export","note","resource"] { resource = .init(file: nil, mime: "", originalFilename: "", md5: nil, attributes: [:]); seenData = false; resourceIndex += 1 }
            if path == ["en-export","note","resource","data"] {
                seenData = true; quantum = ""; padded = false; md5 = Insecure.MD5()
                for (key,value) in attributes { resource?.attributes["data.\(key)"] = value }
                if attributes["encoding"] == "base64" { attachment = try handle(noteDirectory.appendingPathComponent("resources/\(resourceIndex).bin")) }
                else { note?.invalid = true; note?.warnings.append("Unsupported resource encoding retained in source-note.xml and archive; decoded attachment unavailable.") }
            }
            if path.count == 3, !["title","created","updated","tag","note-attributes","resource","content"].contains(name) { note?.warnings.append("Unknown note metadata retained in source-note.xml.") }
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        run(parser) {
            guard note != nil else { return }
            try write(escaped(string), to: xml)
            if path == ["en-export","note","content"] { try write(string, to: enml); return }
            if path == ["en-export","note","resource","data"] {
                guard attachment != nil else { return }
                for c in string where !c.isWhitespace {
                    if padded { note?.invalid = true; continue }; quantum.append(c)
                    if quantum.count == 4 {
                        if let bytes = Data(base64Encoded: quantum) { decodedBuffer.append(bytes); if decodedBuffer.count >= 65536 { try flushDecodedAttachment() } }
                        else { note?.invalid = true }
                        if quantum.contains("=") { padded = true }; quantum = ""
                    }
                }; return
            }
            // Never truncate migration summaries: stop safely if a metadata field is excessive.
            if text.utf8.count + string.utf8.count > 8_388_608 { throw ENEXInspectionError.invalid("Metadata field exceeds migration limit; complete archive preserved, no truncated notes published.") }
            text += string
        }
    }
    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        guard let string = String(data: block, encoding: .utf8) else { failure = LibraryError.invalidMetadata(["Invalid UTF-8 CDATA; archive retained."]); parser.abortParsing(); return }
        self.parser(parser, foundCharacters: string)
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        run(parser) {
            if note != nil { try write("</\(name)>", to: xml) }
            if path == ["en-export","note","resource","data"] {
                if !quantum.isEmpty { note?.invalid = true }
                if let attachment {
                    try flushDecodedAttachment()
                    try attachment.synchronize(); try attachment.close(); self.attachment = nil
                    let file = noteDirectory.appendingPathComponent("resources/\(resourceIndex).bin")
                    resource?.file = try Self.file(file, relative: "resources/\(resourceIndex).bin")
                    resource?.md5 = md5.finalize().map { String(format:"%02x",$0) }.joined()
                    if let declared = resource?.attributes["data.hash"], declared.lowercased() != resource?.md5 { note?.invalid = true; note?.warnings.append("Declared resource hash does not match decoded bytes.") }
                }
            } else if path == ["en-export","note","resource","mime"] { resource?.mime = text }
            else if path.count >= 4 && path.contains("resource") && name != "resource" && name != "resource-attributes" {
                resource?.attributes[path.dropFirst(3).joined(separator: "/")] = text
                if name == "file-name" { resource?.originalFilename = text }
                if !["file-name","width","height","duration"].contains(name) && !path.contains("resource-attributes") { note?.warnings.append("Additional resource metadata retained in source-note.xml.") }
            } else if path == ["en-export","note","resource"] {
                if let resource { note?.resources.append(resource) }
                if !seenData { note?.invalid = true }; resource = nil
            } else if path == ["en-export","note","title"] { note?.title = text }
            else if path == ["en-export","note","created"] { note?.created = text }
            else if path == ["en-export","note","updated"] { note?.updated = text }
            else if path == ["en-export","note","tag"] { note?.tags.append(text) }
            else if path.contains("note-attributes"), name != "note-attributes" { note?.attributes[path.dropFirst(2).joined(separator: "/")] = text }
            else if path == ["en-export","note"] {
                try xml?.synchronize(); try xml?.close(); xml = nil; try enml?.synchronize(); try enml?.close(); enml = nil
                let attachments = note?.resources.compactMap(\.file) ?? []
                let sourceFiles = try [Self.file(noteDirectory.appendingPathComponent("content.enml"), relative: "content.enml"), Self.file(noteDirectory.appendingPathComponent("source-note.xml"), relative: "source-note.xml")]
                note?.files = sourceFiles + attachments
                if let note { notes.append(note) }; note = nil
            }
            path.removeLast(); text = ""
        }
    }
    static func file(_ url: URL, relative: String) throws -> MigratedFile { .init(path: relative, sha256: try LocalLibraryStore.checksum(of: url), bytes: Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)) }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { failure = LibraryError.invalidState; parser.abortParsing() }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { failure = LibraryError.invalidState; parser.abortParsing() }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { failure = LibraryError.invalidState; parser.abortParsing(); return nil }
}
