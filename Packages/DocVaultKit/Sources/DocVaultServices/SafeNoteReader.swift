import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import DocVaultCore

/// A formatting allowlist to native text runs, never an HTML/web renderer.
public enum SafeNoteReader {
    public static func readENML(_ text:String) -> SafeNoteContent {
        guard !text.uppercased().contains("<!ENTITY") else { return .init(runs:[.init("Custom XML entities are not rendered. Original ENML is retained.")],warnings:["Unsafe entity declaration rejected."]) }
        let unpadded = String(text.drop(while:{ $0.isWhitespace || $0 == "\u{FEFF}" }))
        let delegate = NoteMarkup(), parser = XMLParser(data:Data(unpadded.utf8))
        parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = delegate
        guard parser.parse(), delegate.root else {
            return .init(runs:[.init(text)],warnings:["Malformed ENML shown as literal source text; no active rendering."])
        }
        return .init(runs:delegate.runs,warnings:delegate.warnings)
    }
}
private final class NoteMarkup: NSObject, XMLParserDelegate {
    var root = false, runs:[NoteTextRun] = [], warnings:[String] = []
    private var elements:[String] = [], blocked = 0
    private let dangerous: Set<String> = ["script","style","iframe","object","embed","en-crypt"]
    func append(_ text:String) { runs.append(.init(text,bold:elements.contains { ["b","strong","h1","h2","h3"].contains($0) },italic:elements.contains { ["i","em"].contains($0) },underline:elements.contains("u"))) }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        let n = name.lowercased(); elements.append(n)
        if n == "en-note" { root = true }
        if dangerous.contains(n) {
            if blocked == 0 { append(n == "en-crypt" ? "[Encrypted content retained]\n" : "[Active content omitted]\n"); warnings.append("Encrypted or active embedded content is not rendered.") }
            blocked += 1
        }
        guard blocked == 0 else { return }
        if ["br","div","p","tr","h1","h2","h3"].contains(n) { append("\n") }
        if n == "li" { append("\n• ") }; if n == "td" { append("\t") }
        if n == "en-media" || n == "img" { append("[Attachment / image]\n") }
        if n == "en-todo" { append(attributes["checked"] == "true" ? "☑ " : "☐ ") }
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        if dangerous.contains(name.lowercased()) { blocked = max(0,blocked-1) }
        if blocked == 0, ["p","div","li","tr"].contains(name.lowercased()) { append("\n") }
        if !elements.isEmpty { elements.removeLast() }
    }
    func parser(_ parser:XMLParser,foundCharacters string:String) { if blocked == 0 { append(string) } }
    func parser(_ parser:XMLParser,foundCDATA data:Data) { if blocked == 0 { append(String(decoding:data,as:UTF8.self)) } }
    func parser(_ parser:XMLParser,foundInternalEntityDeclarationWithName name:String,value:String?) { parser.abortParsing() }
    func parser(_ parser:XMLParser,foundExternalEntityDeclarationWithName name:String,publicID:String?,systemID:String?) { parser.abortParsing() }
    func parser(_ parser:XMLParser,resolveExternalEntityName name:String,systemID:String?) -> Data? { nil }
}
