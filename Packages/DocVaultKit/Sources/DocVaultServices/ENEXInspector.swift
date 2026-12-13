import Foundation
import CryptoKit
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct ENEXResource: Codable, Sendable {
    public var mime = "", filename = "", attributes: [String:String] = [:]
    public var decodedMD5: String?
    public var decodedBytes = 0
    public var warnings: [String] = []
}
public struct ENEXNote: Codable, Sendable, Identifiable {
    public var id: Int
    public var title = "", created = "", updated = "", enml = ""
    public var attributes: [String:String] = [:], tags: [String] = [], resources: [ENEXResource] = []
    public var classifications: [String] = [], warnings: [String] = []
}
public struct ENEXInspection: Sendable {
    public let sourceName: String, exportBytes: Int64, noteCount: Int
    public let attributes: [String:String], tags: [String:Int], warnings: [String]
    public let warningSummary: [String:Int]
    public let notesWithWarnings: Int
    public let directory: URL
    public func note(_ index: Int) throws -> ENEXNote {
        try JSONDecoder().decode(ENEXNote.self, from: Data(contentsOf: directory.appendingPathComponent("\(index).json")))
    }
    public func removeTemporaryResults() { try? FileManager.default.removeItem(at: directory) }
}
public enum ENEXInspectionError: Error, LocalizedError {
    case invalid(String)
    public var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}

/// No library dependency, attachment materialization, HTML rendering or network access.
public enum ENEXInspector {
    public static func inspect(_ source: URL, cancelled: @escaping @Sendable () -> Bool = { false }) throws -> ENEXInspection {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("DocVault-ENEX-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            // Bounded preflight also catches declarations that Foundation silently skips under .never.
            guard let check = InputStream(url: source) else { throw ENEXInspectionError.invalid("Cannot read export.") }
            check.open(); defer { check.close() }
            var buffer = [UInt8](repeating: 0, count: 32768), tail = Data()
            while true {
                if cancelled() { throw ENEXInspectionError.invalid("Inspection cancelled.") }
                let length = check.read(&buffer, maxLength: buffer.count)
                if length < 0 { throw check.streamError ?? ENEXInspectionError.invalid("Export read failed.") }
                if length == 0 { break }
                let bytes = Data(buffer.prefix(length))
                if bytes.contains(0) { throw ENEXInspectionError.invalid("NUL bytes / UTF-16 or UTF-32 XML are unsupported; provide a UTF-8 ENEX export.") }
                tail.append(bytes)
                if tail.range(of: Data("<!ENTITY".utf8)) != nil { throw ENEXInspectionError.invalid("Custom XML entity declarations are unsupported for safe inspection.") }
                tail = Data(tail.suffix(8))
            }
            guard let stream = InputStream(url: source) else { throw ENEXInspectionError.invalid("Cannot read export.") }
            let delegate = ENEXDelegate(directory: directory, cancelled: cancelled)
            let parser = XMLParser(stream: stream)
            parser.shouldResolveExternalEntities = false
            parser.externalEntityResolvingPolicy = .never
            parser.delegate = delegate
            let parsed = parser.parse()
            if let error = delegate.failure { throw error }
            guard parsed, delegate.rootSeen else { throw ENEXInspectionError.invalid("Malformed ENEX at line \(parser.lineNumber): \(parser.parserError?.localizedDescription ?? "expected en-export root"). No complete inspection is available.") }
            // Foundation XMLParser cannot parse ENML reentrantly inside an outer-parser callback.
            var summary: [String:Int] = [:], notesWithWarnings = 0
            for warning in delegate.warnings { summary[warning, default: 0] += 1 }
            for index in 0..<delegate.count {
                if cancelled() { throw ENEXInspectionError.invalid("Inspection cancelled.") }
                let url = directory.appendingPathComponent("\(index).json")
                let note = try JSONDecoder().decode(ENEXNote.self, from: Data(contentsOf: url))
                let annotated = delegate.annotate(note)
                let allWarnings = annotated.warnings + annotated.resources.flatMap(\.warnings)
                if !allWarnings.isEmpty { notesWithWarnings += 1 }
                for warning in allWarnings { summary[warning, default: 0] += 1 }
                try JSONEncoder().encode(annotated).write(to: url, options: .atomic)
            }
            return ENEXInspection(sourceName: source.lastPathComponent, exportBytes: (try source.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0, noteCount: delegate.count, attributes: delegate.exportAttributes, tags: delegate.tags, warnings: delegate.warnings, warningSummary: summary, notesWithWarnings: notesWithWarnings, directory: directory)
        } catch { try? FileManager.default.removeItem(at: directory); throw error }
    }
}
private final class ENEXDelegate: NSObject, XMLParserDelegate {
    let directory: URL, cancelled: @Sendable () -> Bool
    var count = 0, rootSeen = false, exportAttributes: [String:String] = [:], tags: [String:Int] = [:], warnings: [String] = []
    var failure: Error?, path: [String] = [], text = "", textBytes = 0, textTruncated = false
    var noteTextBytes = 0, noteElements = 0
    var resourceMD5 = Insecure.MD5()
    var note: ENEXNote?, resource: ENEXResource?, encoded = Data(), paddingSeen = false, quartetHasPadding = false
    let textLimit = 2_097_152
    init(directory: URL, cancelled: @escaping @Sendable () -> Bool) { self.directory = directory; self.cancelled = cancelled }
    func stop(_ parser: XMLParser, _ message: String) { failure = ENEXInspectionError.invalid(message); parser.abortParsing() }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        if cancelled() { stop(parser, "Inspection cancelled."); return }
        if path.isEmpty { guard name == "en-export" else { stop(parser, "Expected an en-export root."); return }; rootSeen = true; exportAttributes = attributes }
        path.append(name); text = ""; textBytes = 0; textTruncated = false
        if path.count > 64 { stop(parser, "XML nesting exceeds the inspection limit."); return }
        if name == "note", path == ["en-export", "note"] { note = ENEXNote(id: count); noteTextBytes = 0; noteElements = 0 }
        if note != nil { noteElements += 1; if noteElements > 100000 { stop(parser, "Note exceeds the 100,000 XML element inspection limit."); return } }
        if name == "resource", path == ["en-export", "note", "resource"] {
            guard (note?.resources.count ?? 0) < 10000 else { stop(parser, "Too many resources in one note."); return }
            resource = ENEXResource()
        }
        if name == "data", resource != nil {
            encoded.removeAll(keepingCapacity:true); paddingSeen = false; quartetHasPadding=false; resourceMD5 = Insecure.MD5()
            if attributes["encoding"] != "base64" { resource?.warnings.append("Unsupported resource encoding; decoded size unavailable.") }
            for (key,value) in attributes { resource?.attributes["data.\(key)"] = value }
            resource?.attributes["data.encoding"] = attributes["encoding"] ?? "missing"
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if cancelled() { stop(parser, "Inspection cancelled."); return }
        if path.last == "data", resource != nil { decode(string, parser: parser); return }
        noteTextBytes += string.utf8.count
        if noteTextBytes > 8_388_608 { stop(parser, "Note text/metadata exceeds the 8 MiB inspection limit."); return }
        let room = textLimit - textBytes
        if string.utf8.count <= room { text += string; textBytes += string.utf8.count } else { text += String(decoding: string.utf8.prefix(max(0,room)), as: UTF8.self); textTruncated = true; textBytes = textLimit }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { self.parser(parser, foundCharacters: String(decoding: CDATABlock, as: UTF8.self)) }
    func decode(_ string: String, parser: XMLParser) {
        guard resource?.attributes["data.encoding"] == "base64" else { return }
        // Base64 is ASCII; preserve accepted Unicode whitespace without
        // allocating a String/Data object for every character or quartet.
        let normalized=string.utf8.contains(where: { $0 >= 128 }) ? String(string.filter { !$0.isWhitespace }) : string
        for c in normalized.utf8 {
            if c == 32 || (9...13).contains(c) { continue }
            if paddingSeen { malformedBase64(); continue }
            encoded.append(c)
            if c == 61 { quartetHasPadding=true }
            if encoded.count % 4 == 0, quartetHasPadding {
                flushBase64(); paddingSeen=true
            } else if encoded.count >= 65536, encoded.count % 4 == 0 {
                if cancelled() { stop(parser,"Inspection cancelled."); return }
                flushBase64()
            }
        }
    }
    private func malformedBase64() {
        if resource?.warnings.contains("Malformed base64 resource.") == false { resource?.warnings.append("Malformed base64 resource.") }
    }
    private func flushBase64() {
        guard !encoded.isEmpty else { return }
        if let bytes=Data(base64Encoded:encoded) {
            resource?.decodedBytes += bytes.count; resourceMD5.update(data:bytes)
        } else {
            // Retain previous diagnostic decoded-size behavior for malformed data.
            malformedBase64()
            for start in stride(from:0,to:encoded.count,by:4) where start+4 <= encoded.count {
                if let bytes=Data(base64Encoded:encoded.subdata(in:start..<start+4)) {
                    resource?.decodedBytes += bytes.count; resourceMD5.update(data:bytes)
                }
            }
        }
        encoded.removeAll(keepingCapacity:true); quartetHasPadding=false
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer { if !path.isEmpty { path.removeLast() }; text = ""; textBytes = 0; textTruncated = false }
        if textTruncated { note?.warnings.append("\(name) exceeds 2 MiB; inspection text is truncated. Source remains authoritative.") }
        if path == ["en-export", "note", "resource", "data"] {
            let complete=encoded.count - encoded.count % 4
            let remainder=Data(encoded.suffix(encoded.count % 4))
            if complete > 0 { encoded=Data(encoded.prefix(complete)); flushBase64() }
            if !remainder.isEmpty { resource?.warnings.append("Incomplete base64 resource.") }
            encoded.removeAll(keepingCapacity:true)
            if resource?.attributes["data.encoding"] == "base64", resource?.warnings.isEmpty == true {
                resource?.decodedMD5 = resourceMD5.finalize().map { String(format: "%02x", $0) }.joined()
            }
        } else if path == ["en-export", "note", "resource", "mime"] { resource?.mime = text }
        else if path.contains("resource-attributes"), name != "resource-attributes" {
            resource?.attributes[name] = text
            if name == "file-name" { resource?.filename = text }
        } else if path == ["en-export", "note", "resource"] {
            if var r = resource { if r.mime.isEmpty { r.warnings.append("Missing MIME type.") }; if r.decodedBytes == 0 { r.warnings.append("Empty, missing or undecodable resource data.") }; note?.resources.append(r) }; resource = nil
        } else if path == ["en-export", "note"] { finish(parser) }
        else if path == ["en-export", "note", name] {
            switch name {
            case "title": note?.title = text
            case "created": note?.created = text
            case "updated": note?.updated = text
            case "content": note?.enml = text
            case "tag":
                guard (note?.tags.count ?? 0) < 10000 else { stop(parser, "Too many tag associations in one note."); return }
                note?.tags.append(text)
                        case "note-attributes": break
            default: note?.warnings.append("Unsupported note element: \(name).")
            }
        } else if path.contains("note-attributes"), name != "note-attributes" { note?.attributes[name] = text }
        else if path.count == 4 && path.contains("resource") && name != "resource-attributes" { resource?.warnings.append("Unsupported resource element: \(name).") }
        else if path.count == 2 && name != "note" { if warnings.count < 100 { warnings.append("Unsupported export element: \(name).") } }
    }
    func finish(_ parser: XMLParser) {
        guard var n = note else { return }
        if n.title.isEmpty { n.warnings.append("Missing title.") }
        if n.enml.isEmpty { n.warnings.append("Missing ENML content.") }
        for (label,value) in [("created",n.created),("updated",n.updated)] {
            if value.count != 16 || value.last != "Z" || value.dropLast().contains(where: { !$0.isNumber && $0 != "T" }) { n.warnings.append("Missing or nonstandard \(label) timestamp: \(value).") }
        }
        for tag in Set(n.tags) {
            if tags[tag] != nil || tags.count < 10000 { tags[tag,default:0] += 1 }
            else if !warnings.contains("Unique-tag summary capped at 10,000; note records retain associations.") { warnings.append("Unique-tag summary capped at 10,000; note records retain associations.") }
        }
        do { try JSONEncoder().encode(n).write(to: directory.appendingPathComponent("\(count).json"), options: .atomic); count += 1 }
        catch { failure = error; parser.abortParsing() }
        note = nil
    }
    func annotate(_ input: ENEXNote) -> ENEXNote {
        var n = input
        let markup = ENMLDelegate()
        // Evernote may indent a complete XML document inside CDATA. Retain source verbatim;
        // remove only XML prolog padding from the transient parser input.
        let unpadded = String(String.UnicodeScalarView(n.enml.unicodeScalars.drop(while: { [0x20, 0x09, 0x0D, 0x0A, 0xFEFF].contains($0.value) })))
        let parseText = unpadded.hasPrefix("<?xml") ? String(unpadded) : n.enml
        let contentParser = XMLParser(data: Data(parseText.utf8))
        contentParser.shouldResolveExternalEntities = false; contentParser.externalEntityResolvingPolicy = .never; contentParser.delegate = markup
        let validENML = !n.enml.isEmpty && contentParser.parse() && markup.root
        if !n.enml.isEmpty && !validENML { n.warnings.append("Malformed or unsupported ENML.") }
        n.warnings += markup.warnings
        if markup.internalLinks { n.warnings.append("Internal Evernote note links require source-identity resolution.") }
        if markup.encrypted { n.warnings.append("Encrypted content requires user-led decryption; not inspected.") }
        if validENML {
            let hashes = Set(n.resources.compactMap(\.decodedMD5))
            var referenced: Set<String> = []
            for media in markup.media {
                let hash = (media["hash"] ?? "").lowercased()
                guard hash.count == 32, hash.allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
                    n.warnings.append("ENML media reference has a missing or invalid resource hash."); continue
                }
                referenced.insert(hash)
                if !hashes.contains(hash) { n.warnings.append("ENML media reference has no matching decoded resource hash.") }
                else if let mime = media["type"], !n.resources.contains(where: { $0.decodedMD5 == hash && $0.mime.lowercased() == mime.lowercased() }) {
                    n.warnings.append("ENML media MIME type differs from its matching resource.")
                }
            }
            if n.resources.contains(where: { $0.decodedMD5.map { !referenced.contains($0) } ?? true }) {
                n.warnings.append("Resource is unreferenced or cannot be verified against ENML media hashes.")
            }
        } else if !n.resources.isEmpty { n.warnings.append("Attachment references could not be fully checked because ENML parsing failed.") }
        if n.resources.contains(where: { $0.mime == "application/pdf" }) { n.classifications.append("PDF") }
        if n.resources.contains(where: { $0.mime.hasPrefix("image/") }) { n.classifications.append("Image") }
        if n.attributes["source-url"] != nil || n.attributes["source"]?.contains("web") == true { n.classifications.append("Web clip") }
        if markup.hasText { n.classifications.append("Rich text") }
        if n.classifications.count > 1 || n.resources.count > 1 { n.classifications.append("Mixed content") }
        for r in n.resources where r.mime != "application/pdf" && !r.mime.hasPrefix("image/") { n.warnings.append("Unsupported attachment type: \(r.mime). Retain original for future migration.") }
        return n
    }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { stop(parser, "Custom XML entities are unsupported for safe inspection.") }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { stop(parser, "External XML entities are unsupported for safe inspection.") }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { stop(parser, "External XML resolution is disabled."); return nil }
}
final class ENMLDelegate: NSObject, XMLParserDelegate {
    var root = false, hasText = false, internalLinks = false, encrypted = false, mediaCount = 0, warnings: [String] = [], media: [[String:String]] = []
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        if name == "en-note" { root = true }; if name == "en-crypt" { encrypted = true }; if name == "en-media" { mediaCount += 1; media.append(attributes) }
        if attributes.values.contains(where: { $0.lowercased().contains("evernote://") }) { internalLinks = true }
        if ["script","iframe","object","embed","form"].contains(name.lowercased()) || attributes.keys.contains(where: { $0.lowercased().hasPrefix("on") }) { if !warnings.contains("Active embedded content is unsupported and was not rendered.") { warnings.append("Active embedded content is unsupported and was not rendered.") } }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { hasText = true } }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { warnings.append("Custom ENML entities are unsupported."); parser.abortParsing() }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { warnings.append("External ENML entities are unsupported."); parser.abortParsing() }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { nil }
}

public enum ENEXPresentation {
    public static func timestamp(_ raw: String, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let source = DateFormatter(); source.locale = Locale(identifier: "en_US_POSIX"); source.calendar = Calendar(identifier: .gregorian); source.timeZone = TimeZone(secondsFromGMT: 0); source.dateFormat = "yyyyMMdd'T'HHmmss'Z'"; source.isLenient = false
        guard let date = source.date(from: raw), source.string(from: date) == raw else { return raw.isEmpty ? "Unknown" : raw }
        let display = DateFormatter(); display.locale = locale; display.timeZone = timeZone; display.dateStyle = .medium; display.timeStyle = .short
        return display.string(from: date)
    }
    public static func tags(_ tags: [String]) -> String { tags.isEmpty ? "No tags" : "Tags: " + tags.joined(separator: ", ") }
}
