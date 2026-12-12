import Foundation
import DocVaultCore

/// Text around an immutable original PDF, carried by the existing versioned note body.
public struct PDFNoteText:Equatable,Sendable {
    public var before:String,after:String
    public init(before:String="",after:String="") { self.before=before;self.after=after }
    public var document:RichNoteDocument {
        .init(enml:"<en-note><div title=\"docvault-pdf-before\">"+SafeENMLRenderer.escaped(before)+"</div><div title=\"docvault-pdf-after\">"+SafeENMLRenderer.escaped(after)+"</div></en-note>",text:[before,after].filter { !$0.isEmpty }.joined(separator:"\n"))
    }
    public init(document:RichNoteDocument) throws {
        guard document.assets.isEmpty,document.enml.utf8.count <= 5_000_000,!document.enml.uppercased().contains("<!") else { throw LibraryError.invalidState }
        let reader=PDFNoteTextReader(),parser=XMLParser(data:Data(document.enml.utf8))
        parser.shouldResolveExternalEntities=false;parser.externalEntityResolvingPolicy = .never;parser.delegate=reader
        guard parser.parse(),reader.names == ["docvault-pdf-before","docvault-pdf-after"],reader.values.count == 2 else { throw LibraryError.invalidState }
        before=reader.values[0];after=reader.values[1]
        guard self.document.text == document.text else { throw LibraryError.integrityFailure }
    }
}
private final class PDFNoteTextReader:NSObject,XMLParserDelegate {
    var names:[String]=[],values:[String]=[],depth=0
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        depth += 1
        if depth == 1 { if name != "en-note" || !attributes.isEmpty { parser.abortParsing() };return }
        guard depth == 2,name == "div",attributes.count == 1,let title=attributes["title"] else { parser.abortParsing();return }
        names.append(title);values.append("")
    }
    func parser(_ parser:XMLParser,foundCharacters text:String) {
        if depth == 2,!values.isEmpty { values[values.count-1] += text }
        else if !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { parser.abortParsing() }
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) { depth -= 1 }
}
