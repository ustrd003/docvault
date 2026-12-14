import Foundation
import DocVaultCore

/// Text around an immutable original PDF, carried by the existing versioned ENML body.
public struct PDFNoteText:Equatable,Sendable {
    public var before:String { didSet { beforeMarkup=nil } }
    public var after:String { didSet { afterMarkup=nil } }
    private var beforeMarkup:String?,afterMarkup:String?
    public var assets:[RichNoteAsset]=[]
    public init(before:String="",after:String="") { self.before=before;self.after=after }
    public var document:RichNoteDocument {
        .init(enml:"<en-note><div title=\"docvault-pdf-before\">"+(beforeMarkup ?? SafeENMLRenderer.escaped(before))+"</div><div title=\"docvault-pdf-after\">"+(afterMarkup ?? SafeENMLRenderer.escaped(after))+"</div></en-note>",text:[before,after].filter { !$0.isEmpty }.joined(separator:"\n"),assets:assets)
    }
    public func section(before isBefore:Bool) -> RichNoteDocument {
        .init(enml:"<en-note>"+(isBefore ? beforeMarkup ?? SafeENMLRenderer.escaped(before) : afterMarkup ?? SafeENMLRenderer.escaped(after))+"</en-note>",text:isBefore ? before : after)
    }
    public mutating func setSection(_ section:RichNoteDocument,before isBefore:Bool) throws {
        guard section.assets.isEmpty else { throw LibraryError.invalidState }
        let reader=PDFNoteTextReader(section:true)
        try Self.parse(section.enml,reader:reader)
        guard reader.values.count == 1 else { throw LibraryError.invalidState }
        if isBefore { before=section.text;beforeMarkup=reader.values[0] == SafeENMLRenderer.escaped(section.text) ? nil : reader.values[0] }
        else { after=section.text;afterMarkup=reader.values[0] == SafeENMLRenderer.escaped(section.text) ? nil : reader.values[0] }
    }
    public init(document:RichNoteDocument) throws {
        guard document.assets.allSatisfy({ $0.importedIndex == nil && $0.data != nil }) else { throw LibraryError.invalidState }
        assets=document.assets
        let reader=PDFNoteTextReader()
        try Self.parse(document.enml,reader:reader)
        guard reader.names == ["docvault-pdf-before","docvault-pdf-after"],reader.values.count == 2 else { throw LibraryError.invalidState }
        before=reader.text[0];after=reader.text[1]
        beforeMarkup=reader.values[0] == SafeENMLRenderer.escaped(before) ? nil : reader.values[0]
        afterMarkup=reader.values[1] == SafeENMLRenderer.escaped(after) ? nil : reader.values[1]
        if beforeMarkup == nil && afterMarkup == nil && self.document.text != document.text { throw LibraryError.integrityFailure }
    }
    private static func parse(_ enml:String,reader:PDFNoteTextReader) throws {
        guard enml.utf8.count <= 5_000_000,!enml.uppercased().contains("<!") else { throw LibraryError.invalidState }
        let preview=try SafeENMLRenderer.render(enml)
        guard preview.warnings.allSatisfy({ $0 == "Unresolved or external media references are not fetched." }) else { throw LibraryError.invalidState }
        let parser=XMLParser(data:Data(enml.utf8));parser.shouldResolveExternalEntities=false
        parser.externalEntityResolvingPolicy = .never;parser.delegate=reader
        guard parser.parse() else { throw LibraryError.invalidState }
    }
}
private final class PDFNoteTextReader:NSObject,XMLParserDelegate {
    var names:[String]=[],values:[String]=[],text:[String]=[],depth=0
    let section:Bool
    init(section:Bool=false) { self.section=section }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        depth += 1
        if depth == 1 {
            guard name == "en-note",attributes.isEmpty else { parser.abortParsing();return }
            if section { values=[""];text=[""] };return
        }
        if !section,depth == 2 {
            guard name == "div",attributes.count == 1,let title=attributes["title"] else { parser.abortParsing();return }
            names.append(title);values.append("");text.append("");return
        }
        guard !values.isEmpty else { parser.abortParsing();return }
        values[values.count-1] += "<"+name+attributes.keys.sorted().map { " "+$0+"=\""+SafeENMLRenderer.escaped(attributes[$0]!)+"\"" }.joined()+">"
        if name == "br" { text[text.count-1] += "\n" }
    }
    func parser(_ parser:XMLParser,foundCharacters value:String) {
        if !values.isEmpty,depth >= (section ? 1 : 3) || (!section && depth == 2) {
            values[values.count-1] += SafeENMLRenderer.escaped(value);text[text.count-1] += value
        } else if !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { parser.abortParsing() }
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        if depth > (section ? 1 : 2),!values.isEmpty {
            values[values.count-1] += "</"+name+">"
            if ["p","div","li"].contains(name) { text[text.count-1] += "\n" }
        }
        depth -= 1
    }
}
