import Foundation
import PDFKit
import AppKit

public struct InlinePDFSource:Sendable {
    public let url:URL?,data:Data?,sha256:String?
    let identity:String
    public init(url:URL,sha256:String?=nil) { self.url=url;data=nil;self.sha256=sha256;identity=url.path+(sha256 ?? "") }
    public init(data:Data,sha256:String?=nil) { self.data=data;url=nil;self.sha256=sha256;identity=sha256 ?? ProductionLibraryFiles.hash(data) }
    func document() -> PDFDocument? { data.flatMap(PDFDocument.init(data:)) ?? url.flatMap(PDFDocument.init(url:)) }
}
public struct InlinePDFPage:Sendable { public let source:InlinePDFSource; public let page:Int }
/// Each custom-scheme image request draws only its requested page, off the main actor.
public actor InlinePDFRenderer {
    public static let shared=InlinePDFRenderer()
    private let cache=NSCache<NSString,NSData>()
    private let documents=NSCache<NSString,PDFDocument>()
    public init() { cache.countLimit=12;cache.totalCostLimit=24*1024*1024;documents.countLimit=4;documents.totalCostLimit=80*1024*1024 }
    public func image(_ page:InlinePDFPage,key:String) -> Data? {
        if let value=cache.object(forKey:key as NSString) { return value as Data }
        guard !Task.isCancelled else { return nil }
        let source=page.source,document:PDFDocument
        if let existing=documents.object(forKey:source.identity as NSString) { document=existing }
        else {
            let bytes:Data
            if let data=source.data { bytes=data }
            else if let url=source.url,let handle=try? FileHandle(forReadingFrom:url) {
                defer { try? handle.close() }
                guard let data=try? handle.read(upToCount:50_000_001) else { return nil };bytes=data
            } else { return nil }
            guard bytes.count <= 50_000_000,source.sha256 == nil || ProductionLibraryFiles.hash(bytes) == source.sha256,
                  let loaded=PDFDocument(data:bytes) else { return nil }
            document=loaded;documents.setObject(loaded,forKey:source.identity as NSString,cost:bytes.count)
        }
        let data:Data?=autoreleasepool {
            guard let item=document.page(at:page.page) else { return nil }
            return withExtendedLifetime(document) {
                let image=item.thumbnail(of:NSSize(width:1400,height:1800),for:.cropBox)
                guard let tiff=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff) else { return nil }
                return bitmap.representation(using:.png,properties:[:])
            }
        }
        if let data { cache.setObject(data as NSData,forKey:key as NSString,cost:data.count) }; return data
    }
}
