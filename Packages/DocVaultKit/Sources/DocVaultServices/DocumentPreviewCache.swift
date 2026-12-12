import Foundation
import AppKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import DocVaultCore

public struct DocumentPreviewSource:Sendable {
    public let key:String, excerpt:String
    public let url:URL?, mime:String?, cacheDirectory:URL
    public static func identity(libraryID:UUID,root:URL,record:DocVaultCore.DocumentMetadata) -> String { "preview-v2-"+libraryID.uuidString+root.path+record.id.uuidString+record.revision.id.uuidString+record.sha256 }
    public init(key:String,excerpt:String,url:URL?,mime:String?,cacheDirectory:URL) { self.key=key; self.excerpt=excerpt; self.url=url; self.mime=mime; self.cacheDirectory=cacheDirectory }
}
public struct DocumentPreview:Codable,Sendable {
    public let excerpt:String
    public let image:Data?
}
/// Bounded serial decoding off the main actor. PNG only; no HTML/AI/OCR or external fetch.
public actor DocumentPreviewCache {
    public static let shared=DocumentPreviewCache()
    private let memory=NSCache<NSString,NSData>()
    private var writes=0
    public init() { memory.totalCostLimit=24*1024*1024; memory.countLimit=200 }
    public func cached(key sourceKey:String,directory:URL) -> DocumentPreview? {
        let key=ProductionLibraryFiles.hash(Data(sourceKey.utf8))
        if let data=memory.object(forKey:key as NSString) as Data?, let value=try? JSONDecoder().decode(DocumentPreview.self,from:data) { return value }
        let path=directory.appendingPathComponent(key+".json")
        if let data=try? Data(contentsOf:path), data.count <= 2_000_000,
           let envelope=try? JSONDecoder().decode(Envelope.self,from:data), envelope.key == key,
           ProductionLibraryFiles.hash(envelope.payload) == envelope.sha256,
           let value=try? JSONDecoder().decode(DocumentPreview.self,from:envelope.payload) {
            memory.setObject(envelope.payload as NSData,forKey:key as NSString,cost:envelope.payload.count); return value
        }
        return nil
    }
    public func preview(_ source:DocumentPreviewSource) -> DocumentPreview {
        if let cached=cached(key:source.key,directory:source.cacheDirectory) { return cached }
        let key=ProductionLibraryFiles.hash(Data(source.key.utf8))
        let path=source.cacheDirectory.appendingPathComponent(key+".json")
        guard !Task.isCancelled else { return .init(excerpt:source.excerpt,image:nil) }
        var png:Data?
        if let url=source.url, let mime=source.mime {
            png=autoreleasepool {
                if mime.lowercased() == "application/pdf" {
                    guard let document=PDFDocument(url:url),let page=document.page(at:0) else { return nil }
                    return withExtendedLifetime(document) {
                        guard let tiff=page.thumbnail(of:NSSize(width:240,height:180),for:.cropBox).tiffRepresentation,
                              let image=CGImageSourceCreateWithData(tiff as CFData,nil) else { return nil }
                        return Self.png(image)
                    }
                }
                guard let image=CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
                return Self.png(image)
            }
        }
        let value=DocumentPreview(excerpt:source.excerpt,image:png)
        if source.url != nil || source.mime == nil, let data=try? JSONEncoder().encode(value) {
            memory.setObject(data as NSData,forKey:key as NSString,cost:data.count)
            // Missing/download-pending assets should retry rather than caching absence forever.
            if source.url != nil || source.mime == nil {
                try? FileManager.default.createDirectory(at:source.cacheDirectory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                let envelope=Envelope(key:key,payload:data,sha256:ProductionLibraryFiles.hash(data))
                if let bytes=try? JSONEncoder().encode(envelope) { try? bytes.write(to:path,options:.atomic) }
                writes += 1
                if writes % 32 == 0, let urls=try? FileManager.default.contentsOfDirectory(at:source.cacheDirectory,includingPropertiesForKeys:[.contentModificationDateKey]), urls.count > 500 {
                    let ordered=urls.filter { $0.pathExtension == "json" }.sorted { ((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
                    for old in ordered.prefix(max(0,ordered.count-500)) { try? FileManager.default.removeItem(at:old) }
                }
            }
        }
        return value
    }
    private struct Envelope:Codable { let key:String, payload:Data, sha256:String }
    private static func png(_ source:CGImageSource) -> Data? {
        guard let type=CGImageSourceGetType(source), ["public.png","public.jpeg","public.tiff","com.compuserve.gif","com.microsoft.bmp","public.heic","public.heif","org.webmproject.webp"].contains(type as String),
              let thumbnail=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:320,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else { return nil }
        let data=NSMutableData()
        guard let destination=CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else { return nil }
        CGImageDestinationAddImage(destination,thumbnail,nil)
        guard CGImageDestinationFinalize(destination) else { return nil }; return data as Data
    }
}
