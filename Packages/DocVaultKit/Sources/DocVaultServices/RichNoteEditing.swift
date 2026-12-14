import Foundation
import AppKit
import CryptoKit
import ImageIO
import DocVaultCore

@MainActor public final class RichAssetTextAttachment:NSTextAttachment {
    public let assetID:UUID
    public init(assetID:UUID) { self.assetID=assetID;super.init(data:nil,ofType:nil) }
    public required init?(coder:NSCoder) { nil }
}

/// Native editing imports only inert allowlisted markup, with every media URL
/// replaced by text tokens first. No source URL, file wrapper or script is imported.
@MainActor public enum RichNoteEditing {
    public static func decode(_ document:RichNoteDocument) throws -> NSAttributedString {
        guard document.enml.utf8.count <= 2_000_000 else { throw LibraryStorageError.invalid("This note is too large for native rich editing. Original viewing and attachments remain available.") }
        var enml=document.enml,markers:[String:RichNoteAsset]=[:]
        let media=try NSRegularExpression(pattern:"<en-media\\b[^>]*(?:/>|>\\s*</en-media>)",options:.caseInsensitive)
        let hash=try NSRegularExpression(pattern:"\\bhash\\s*=\\s*[\"']([a-fA-F0-9]{32})[\"']",options:.caseInsensitive)
        for match in media.matches(in:enml,range:NSRange(enml.startIndex...,in:enml)).reversed() {
            let tag=(enml as NSString).substring(with:match.range)
            guard let found=hash.firstMatch(in:tag,range:NSRange(location:0,length:(tag as NSString).length)) else { continue }
            let key=(tag as NSString).substring(with:found.range(at:1)).lowercased(),assets=document.assets.filter { $0.md5.lowercased() == key }
            guard assets.count == 1,let asset=assets.first else { throw LibraryStorageError.invalid("An attachment reference is missing or ambiguous. Original viewing remains available; editing was not started.") }
            let marker="DOCVAULTASSET"+UUID().uuidString.replacingOccurrences(of:"-",with:"")+"END"
            markers[marker]=asset
            enml=(enml as NSString).replacingCharacters(in:match.range,with:"<span>\(marker)</span>")
        }
        let preview=try SafeENMLRenderer.render(enml)
        guard let bytes=preview.html.data(using:.utf8) else { throw LibraryError.invalidState }
        let value=try NSMutableAttributedString(data:bytes,options:[.documentType:NSAttributedString.DocumentType.html,.characterEncoding:String.Encoding.utf8.rawValue],documentAttributes:nil)
        for (marker,asset) in markers {
            while true {
                let range=(value.string as NSString).range(of:marker)
                if range.location == NSNotFound { break }
                value.replaceCharacters(in:range,with:attachment(asset))
            }
        }
        return value
    }
    public static func attachment(_ asset:RichNoteAsset) -> NSAttributedString {
        let attachment=RichAssetTextAttachment(assetID:asset.id)
        attachment.fileType="local.docvault.rich-asset"; attachment.contents=Data(asset.id.uuidString.utf8)
        if ["image/png","image/jpeg","image/tiff","image/gif","image/bmp","image/heic","image/heif","image/webp"].contains(asset.mime),let data=asset.data,
           let source=CGImageSourceCreateWithData(data as CFData,nil),let bitmap=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:800,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) {
            let image=NSImage(cgImage:bitmap,size:.init(width:bitmap.width,height:bitmap.height))
            let ratio=min(1,480/image.size.width); attachment.image=image
            attachment.bounds=NSRect(x:0,y:0,width:image.size.width*ratio,height:image.size.height*ratio)
        } else {
            attachment.image=NSImage(systemSymbolName:asset.mime == "application/pdf" ? "doc.richtext" : "paperclip",accessibilityDescription:asset.name)
            attachment.bounds=NSRect(x:0,y:0,width:32,height:40)
        }
        let value=NSMutableAttributedString(attachment:attachment)
        value.addAttribute(.toolTip,value:asset.name,range:NSRange(location:0,length:value.length)); return value
    }
    public static func encode(_ value:NSAttributedString,assets:[RichNoteAsset]) throws -> RichNoteDocument {
        guard value.length <= 2_000_000 else { throw LibraryError.invalidState }
        var output="<en-note>",plain="",position=0,table:ObjectIdentifier?,cellKey="",row = -1
        func closeTable() { if table != nil { output += "</td></tr></table>"; table=nil;cellKey="";row = -1 } }
        while position < value.length {
            let range=(value.string as NSString).paragraphRange(for:NSRange(location:position,length:0))
            let style=value.attribute(.paragraphStyle,at:position,effectiveRange:nil) as? NSParagraphStyle
            let block=style?.textBlocks.compactMap { $0 as? NSTextTableBlock }.first
            if let block {
                let id=ObjectIdentifier(block.table),key="\(block.startingRow):\(block.startingColumn)"
                if table != id { closeTable();output += "<table style=\"border-collapse:collapse;width:100%\">";table=id }
                if cellKey != key {
                    if !cellKey.isEmpty { output += "</td>" }
                    if row != block.startingRow { if row >= 0 { output += "</tr>" };output += "<tr>";row=block.startingRow }
                    output += "<td colspan=\"\(max(1,block.columnSpan))\" rowspan=\"\(max(1,block.rowSpan))\" style=\"border:1px solid #aaa;padding:6px\">";cellKey=key
                }
            } else { closeTable() }
            let align=style?.alignment == .center ? "center" : style?.alignment == .right ? "right" : "left"
            output += "<p style=\"text-align:\(align)\">"
            var failure=false
            value.enumerateAttributes(in:range,options:[]) { attributes,subrange,_ in
                if let attachment=attributes[.attachment] as? NSTextAttachment {
                    guard let attachment=attachment as? RichAssetTextAttachment,let asset=assets.first(where:{ $0.id == attachment.assetID }) else { failure=true;return }
                    output += "<en-media hash=\"\(asset.md5)\" type=\"\(SafeENMLRenderer.escaped(asset.mime))\"/>";plain += "[Attachment: \(asset.name)]";return
                }
                let text=(value.string as NSString).substring(with:subrange)
                let font=attributes[.font] as? NSFont ?? .systemFont(ofSize:15),traits=font.fontDescriptor.symbolicTraits
                var css="font-size:\(min(144,max(6,font.pointSize)))px;font-family:'\(font.familyName ?? "Helvetica")'"
                if traits.contains(.bold) { css += ";font-weight:bold" }
                if traits.contains(.italic) { css += ";font-style:italic" }
                if (attributes[.underlineStyle] as? Int ?? 0) != 0 { css += ";text-decoration:underline" }
                if let color=(attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) { css += String(format:";color:#%02x%02x%02x",Int(color.redComponent*255),Int(color.greenComponent*255),Int(color.blueComponent*255)) }
                output += "<span style=\"\(SafeENMLRenderer.escaped(SafeENMLRenderer.safeStyle(css)))\">"+SafeENMLRenderer.escaped(text).replacingOccurrences(of:"\n",with:"<br/>")+"</span>";plain += text
            }
            guard !failure else { throw LibraryStorageError.invalid("Unsupported pasted attachment. Insert files with Add Attachment so their bytes can be verified.") }
            output += "</p>";position=NSMaxRange(range)
        }
        closeTable();output += "</en-note>"
        _ = try SafeENMLRenderer.render(output)
        return .init(enml:output,text:plain,assets:assets)
    }
    /// Append a file to an existing portable note without replacing its content.
    public static func adding(_ asset:RichNoteAsset,to document:RichNoteDocument,pdfCommentary:Bool=false) throws -> RichNoteDocument {
        var assets=document.assets
        if let same=assets.first(where:{ $0.md5 == asset.md5 }) {
            guard same.sha256 == asset.sha256 else { throw LibraryError.integrityFailure }
        } else { assets.append(asset) }
        let media="<p><en-media hash=\""+asset.md5+"\" type=\""+SafeENMLRenderer.escaped(asset.mime)+"\"/></p>"
        func appended(_ value:RichNoteDocument) throws -> RichNoteDocument {
            guard let end=value.enml.range(of:"</en-note>",options:[.backwards,.caseInsensitive]) else { throw LibraryError.invalidState }
            var enml=value.enml;enml.insert(contentsOf:media,at:end.lowerBound)
            return .init(enml:enml,text:value.text+(value.text.isEmpty ? "" : "\n")+asset.name,assets:assets)
        }
        if pdfCommentary {
            var fields=try PDFNoteText(document:document);fields.assets=assets
            let after=try appended(fields.section(before:false))
            try fields.setSection(.init(enml:after.enml,text:after.text),before:false)
            return fields.document
        }
        return try appended(document)
    }
    public static func newAsset(name:String,mime:String,data:Data) throws -> RichNoteAsset {
        guard data.count <= 25_000_000 else { throw LibraryStorageError.invalid("Choose an attachment up to 25 MB.") }
        return .init(name:name,mime:mime,sha256:ProductionLibraryFiles.hash(data),md5:Insecure.MD5.hash(data:data).map({String(format:"%02x",$0)}).joined(),data:data)
    }
}
