import Foundation
import PDFKit
import ImageIO
import DocVaultCore

public struct BackgroundTextStatus:Sendable,Equatable {
    public var paused=true,running=false
    public var completed=0,total=0,partial=0,failed=0,waiting=0
    public var page=0,totalPages=0,generation=0,indexPending=0
    public var stage="Background OCR paused",filename=""
    public init() {}
}
struct BackgroundTextArtifact:Codable,Sendable {
    var schemaVersion=1
    let key:String
    var revision=UUID().uuidString
    var totalPages=0
    var pages:[SourceTextPage]=[]
    var state="pending",warning=""
    var retryAfter:Date?
    var nativeText:String?
    var terminal:Bool { ["complete","partial","failed"].contains(state) }
    var text:String { pages.filter { $0.status == .completed }.map(\.text).joined(separator:"\n") }
}
struct BackgroundSource:Sendable {
    enum Location:Sendable { case original,imported(Int),rich(UUID) }
    let documentID:UUID,key:String,sha256:String,mime:String,name:String
    let location:Location
    let recognition:String?,md5:String?
}
public struct BackgroundPageInput:Sendable {
    public let data:Data,mime:String,key:String
}
public struct BackgroundPageOutput:Sendable {
    public let page:SourceTextPage,totalPages:Int
    public init(page:SourceTextPage,totalPages:Int) { self.page=page;self.totalPages=totalPages }
}
public protocol BackgroundTextExtracting:Sendable {
    func page(_ input:BackgroundPageInput,number:Int,cancellation:ExtractionCancellation,
              progress:@escaping @Sendable(ExtractionProgress)->Void) async throws -> BackgroundPageOutput
}
/// Separate actor keeps Vision/PDFKit off the store and main actor; only one page runs at a time.
public actor LocalBackgroundTextExtractor:BackgroundTextExtracting {
    private let recognizer:any PageOCRRecognizing
    private var pdfKey="",pdf:PDFDocument?
    public init() { recognizer=VisionOCRRecognizer() }
    init(recognizer:any PageOCRRecognizing) { self.recognizer=recognizer }
    public func page(_ input:BackgroundPageInput,number:Int,cancellation:ExtractionCancellation,
                     progress:@escaping @Sendable(ExtractionProgress)->Void) async throws -> BackgroundPageOutput {
        if cancellation.isCancelled || Task.isCancelled { throw CancellationError() }
        let configuration=ExtractionConfiguration(mode:.automatic)
        if input.mime == "application/pdf" {
            if pdfKey != input.key { pdf=PDFDocument(data:input.data);pdfKey=input.key }
            guard let pdf,!pdf.isLocked,pdf.pageCount > 0,pdf.pageCount <= 256,number > 0,number <= pdf.pageCount else { throw PDFExtractionError.unreadable }
            let count=pdf.pageCount
            let result=PDFTextExtractor.processPage(pdf.page(at:number-1),number:number,configuration:configuration,cancellation:cancellation,recognizer:recognizer) { stage in progress(.init(pageNumber:number,totalPages:count,pages:[],stage:stage)) }
            return .init(page:result,totalPages:count)
        }
        guard let source=CGImageSourceCreateWithData(input.data as CFData,nil),let kind=CGImageSourceGetType(source),
              ["public.png","public.jpeg","public.tiff","com.compuserve.gif","com.microsoft.bmp","public.heic","public.heif","org.webmproject.webp"].contains(kind as String),
              number > 0,number <= CGImageSourceGetCount(source),CGImageSourceGetCount(source) <= 256,
              let image=CGImageSourceCreateThumbnailAtIndex(source,number-1,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:configuration.maximumPixelDimension,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else { throw OCRRecognitionError.renderingFailed }
        let count=CGImageSourceGetCount(source)
        progress(.init(pageNumber:number,totalPages:count,pages:[],stage:"Recognizing image on this Mac"))
        let value=try recognizer.recognize(image,configuration:configuration,cancellation:cancellation,progress:{ _ in })
        if cancellation.isCancelled { throw CancellationError() }
        let blank=value.blankAssessment?.confidentlyBlank == true
        var result=SourceTextPage(number:number,text:value.text,method:.ocr,status:blank ? .blank : value.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? .failed : .completed,warnings:blank ? [] : value.text.isEmpty ? ["No text recognized; this is not a confirmed blank image."] : [])
        result.extractedAt=Date();result.visualAssessment=value.blankAssessment;result.meanRecognitionConfidence=value.meanConfidence
        return .init(page:result,totalPages:count)
    }
}

/// Bounded support for preserved recoIndex XML. It is source text, never executable instructions.
public enum EvernoteRecognitionText {
    public static func read(_ xml:String,resourceMD5:String?) -> String? {
        guard xml.utf8.count <= 2_000_000,!xml.uppercased().contains("<!ENTITY"),!xml.uppercased().contains("<!DOCTYPE") else { return nil }
        let reader=RecognitionReader(expected:resourceMD5)
        let parser=XMLParser(data:Data(xml.utf8));parser.shouldResolveExternalEntities=false;parser.externalEntityResolvingPolicy = .never;parser.delegate=reader
        guard parser.parse(),reader.valid else { return nil }
        let value=reader.words.joined(separator:" ")
        return value.isEmpty ? nil : value
    }
}
private final class RecognitionReader:NSObject,XMLParserDelegate {
    let expected:String?
    var valid=false,words:[String]=[]
    private var nodes=0,depth=0,text="",weight=0.0,best="",bestWeight = -Double.infinity,inToken=false
    init(expected:String?) { self.expected=expected }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        depth += 1;nodes += 1
        guard nodes <= 100_000,depth <= 12 else { parser.abortParsing();return }
        if depth == 1 {
            guard name == "recoIndex",attributes["objID"].map({ expected?.lowercased() == $0.lowercased() }) ?? true else { parser.abortParsing();return };valid=true
        }
        if name == "item" { best="";bestWeight = -Double.infinity }
        if name == "t" { text="";weight=Double(attributes["w"] ?? "0") ?? 0;inToken=true }
    }
    func parser(_ parser:XMLParser,foundCharacters string:String) { if inToken { text += string;if text.utf8.count > 10000 { parser.abortParsing() } } }
    func parser(_ parser:XMLParser,foundCDATA data:Data) { self.parser(parser,foundCharacters:String(decoding:data,as:UTF8.self)) }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        if name == "t" { if weight > bestWeight { best=text;bestWeight=weight };inToken=false }
        if name == "item",!best.isEmpty { words.append(best) }
        depth -= 1
    }
    func parser(_ parser:XMLParser,resolveExternalEntityName name:String,systemID:String?) -> Data? { parser.abortParsing();return nil }
}
