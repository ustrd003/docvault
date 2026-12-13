import Foundation
import DocVaultCore
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Metadata-only streaming scan: never decodes attachments or retains ENML.
public enum ENEXRecency {
    public struct Result:Codable,Sendable { public var notes=0, recentNotes=0, unknownDateNotes=0; public var newestDate:String? }
    public static func inspect(_ source:URL,year:Int,cancelled:@escaping @Sendable()->Bool = {false}) throws -> Result {
        guard let preflight=InputStream(url:source) else { throw LibraryError.invalidState }
        preflight.open();defer { preflight.close() }
        var buffer=[UInt8](repeating:0,count:65536),tail=Data()
        while true {
            if cancelled() { throw CancellationError() }
            let n=preflight.read(&buffer,maxLength:buffer.count)
            guard n >= 0 else { throw LibraryError.integrityFailure };if n == 0 { break }
            let bytes=Data(buffer.prefix(n));guard !bytes.contains(0) else { throw LibraryError.integrityFailure }
            tail.append(bytes);guard tail.range(of:Data("<!ENTITY".utf8)) == nil else { throw ENEXInspectionError.invalid("Custom entities are unsupported.") };tail=Data(tail.suffix(8))
        }
        guard let input=InputStream(url:source) else { throw LibraryError.invalidState }
        let delegate=Dates(year:year,cancelled:cancelled),parser=XMLParser(stream:input)
        parser.shouldResolveExternalEntities=false;parser.externalEntityResolvingPolicy = .never;parser.delegate=delegate
        guard parser.parse(),delegate.root,delegate.path.isEmpty,!cancelled() else { throw ENEXInspectionError.invalid("Date scan incomplete; source retained.") }
        return delegate.result
    }
    private final class Dates:NSObject,XMLParserDelegate {
        let year:Int,cancelled:@Sendable()->Bool
        var result=Result(),path:[String]=[],root=false,text="",validDates=0,recent=false
        init(year:Int,cancelled:@escaping @Sendable()->Bool) { self.year=year;self.cancelled=cancelled }
        func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
            if cancelled() || path.count > 128 { parser.abortParsing();return }
            if path.isEmpty { guard name == "en-export" else { parser.abortParsing();return };root=true }
            path.append(name);text=""
            if path == ["en-export","note"] { validDates=0;recent=false }
        }
        func parser(_ parser:XMLParser,foundCharacters string:String) {
            guard path.count == 3,path[1] == "note",["created","updated"].contains(path[2]) else { return }
            if text.utf8.count+string.utf8.count <= 128 { text += string } else { parser.abortParsing() }
        }
        func parser(_ parser:XMLParser,foundCDATA data:Data) { self.parser(parser,foundCharacters:String(decoding:data,as:UTF8.self)) }
        func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
            defer { path.removeLast();text="" }
            if path.count == 3,path[1] == "note",["created","updated"].contains(name),let date=OriginalNoteDates.parse(text) {
                validDates += 1
                var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:0)!
                if calendar.component(.year,from:date) == year { recent=true }
                if result.newestDate == nil || text > result.newestDate! { result.newestDate=text }
            }
            if path == ["en-export","note"] { result.notes += 1;if recent { result.recentNotes += 1 };if validDates < 2 { result.unknownDateNotes += 1 } }
        }
        func parser(_ parser:XMLParser,resolveExternalEntityName:String,systemID:String?)->Data? { parser.abortParsing();return nil }
    }
}
