import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import CryptoKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import DocVaultCore

public struct RichNotePreview: Sendable {
    public let id = UUID()
    public let html:String
    public let images:[String:Data] // PNG bytes only, indexed by opaque tokens; never paths.
    public let warnings:[String]
    public var pdfPages:[String:InlinePDFPage] = [:]
    public var editingMedia:[String:String] = [:]
    public let attachments:[String:Int] // Opaque click tokens mapped to preserved resource indexes.
}
public enum SafeENMLRenderer {
    public static func render(_ enml:String,images:[String:Data] = [:],resources:[MigratedResource] = [],pdfs:[String:InlinePDFSource] = [:],editingSupport:Bool=false) throws -> RichNotePreview {
        guard enml.utf8.count <= 10_000_000, !enml.uppercased().contains("<!ENTITY") else { throw LibraryStorageError.invalid("Rich preview rejected oversized ENML or custom XML entities. Use Plain Text; originals remain retained.") }
        let delegate = HTMLMarkup(images:images,resources:resources,pdfs:pdfs,editingSupport:editingSupport), parser = XMLParser(data:Data(enml.drop(while:{ $0.isWhitespace || $0 == "\u{FEFF}" }).utf8))
        parser.shouldProcessNamespaces = true; parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = delegate
        guard parser.parse(), delegate.root else { throw LibraryStorageError.invalid("ENML cannot be safely rendered. Plain Text and original attachments remain available.") }
        let csp = "default-src 'none'; script-src 'none'; connect-src 'none'; img-src docvault-note:; style-src 'unsafe-inline'; font-src 'none'; media-src 'none'; object-src 'none'; frame-src 'none'; worker-src 'none'; base-uri 'none'; form-action 'none'"
        let html = "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta http-equiv=\"Content-Security-Policy\" content=\"\(csp)\"><style>html{color-scheme:light}body{margin:12px;font:15px -apple-system,BlinkMacSystemFont,sans-serif;color:#222;background:white;overflow-wrap:break-word}[data-docvault-root]:empty{min-height:1.5em}[data-docvault-root]:focus{outline:none}[data-docvault-todo]{display:inline-flex;align-items:center;justify-content:center;box-sizing:border-box;width:22px;height:22px;margin-right:8px;border:1.5px solid #777;border-radius:4px;vertical-align:middle;cursor:pointer;font-size:0;user-select:none}[data-docvault-todo='true']{background:#2563eb;border-color:#2563eb}[data-docvault-todo='true']::after{content:'✓';font:17px -apple-system,sans-serif;color:white}[data-docvault-todo]:focus-visible{outline:2px solid #2563eb;outline-offset:2px}img{max-width:100%;height:auto}ul,ol{padding-inline-start:1.75em;list-style-position:outside;margin-block:.5em}li{padding-inline-start:.15em}hr{max-width:100%;box-sizing:border-box}table{max-width:100%}p{margin:.45em 0}h1,h2,h3,h4,h5,h6{margin:.6em 0 .25em} .attachment-placeholder{display:inline-block;border:1px solid #888;padding:3px;color:#444}</style></head><body>" + delegate.output + "</body></html>"
        return .init(html:html,images:delegate.assets,warnings:delegate.warnings.sorted(),pdfPages:delegate.pdfPages,editingMedia:delegate.editingMedia,attachments:delegate.attachmentLinks)
    }
    static func escaped(_ value:String) -> String { value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"'",with:"&#39;") }
    static func safeStyle(_ source:String) -> String {
        guard source.count <= 8192 else { return "" }
        let allowed:Set<String> = ["font","font-family","font-size","font-weight","font-style","font-variant","line-height","letter-spacing","word-spacing","text-align","text-decoration","text-transform","text-indent","white-space","vertical-align","color","background-color","background","border","border-top","border-bottom","border-left","border-right","border-width","border-style","border-color","border-collapse","border-spacing","border-radius","padding","padding-top","padding-bottom","padding-left","padding-right","margin","margin-top","margin-bottom","margin-left","margin-right","width","height","min-width","max-width","min-height","max-height","table-layout","display","float","clear","column-count","column-width","column-gap","column-rule","columns","break-inside","box-sizing","overflow-wrap","word-break","list-style","list-style-type","list-style-position","padding-inline-start","padding-inline-end","padding-block-start","padding-block-end","margin-inline-start","margin-inline-end","margin-block-start","margin-block-end","border-top-width","border-bottom-width","border-left-width","border-right-width","border-top-style","border-bottom-style","border-left-style","border-right-style","border-top-color","border-bottom-color","border-left-color","border-right-color","border-top-left-radius","border-top-right-radius","border-bottom-left-radius","border-bottom-right-radius","box-shadow","opacity","flex","flex-direction","flex-wrap","justify-content","align-items","gap","grid-template-columns","grid-template-rows","grid-column","grid-row"]
        let functions = try! NSRegularExpression(pattern:"([A-Za-z-]+)\\s*\\(")
        return source.split(separator:";").compactMap { declaration -> String? in
            let parts = declaration.split(separator:":",maxSplits:1).map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            guard parts.count == 2 else { return nil }
            let aliases = ["-webkit-box-shadow":"box-shadow","-webkit-border-radius":"border-radius"]
            let property = aliases[parts[0].lowercased()] ?? parts[0].lowercased()
            let priority = parts[1].range(of:"\\s*!\\s*important\\s*$",options:[.regularExpression,.caseInsensitive])
            let value = priority.map { String(parts[1][..<($0.lowerBound)]).trimmingCharacters(in:.whitespacesAndNewlines) } ?? parts[1]
            guard allowed.contains(property), !value.isEmpty,
                  value.range(of:"^[A-Za-z0-9\\s#.,%()'\"/+:_-]+$",options:.regularExpression) != nil else { return nil }
            let ns = value as NSString
            guard functions.matches(in:value,range:NSRange(location:0,length:ns.length)).allSatisfy({ ["rgb","rgba","hsl","hsla","calc","min","max","clamp","repeat"].contains(ns.substring(with:$0.range(at:1)).lowercased()) }) else { return nil }
            return property+":"+value+(priority == nil ? "" : " !important")
        }.joined(separator:";")
    }
}
private final class HTMLMarkup:NSObject,XMLParserDelegate {
    var output = "", root = false, assets:[String:Data] = [:], warnings:Set<String> = []
    let images:[String:Data]
    private var stack:[String] = [], blocked = 0, nodes = 0, tokens:[String:String] = [:]
    private var decodedPixels = 0
    private var dimensions:[String:(Int,Int)] = [:]
    private let allowed:Set<String> = ["div","span","p","br","hr","h1","h2","h3","h4","h5","h6","b","strong","i","em","u","s","strike","del","ins","sub","sup","small","big","font","blockquote","pre","code","ul","ol","li","dl","dt","dd","table","thead","tbody","tfoot","tr","td","th","caption","colgroup","col","center","a"]
    private let dangerous:Set<String> = ["script","style","iframe","frame","frameset","object","embed","svg","math","form","input","button","select","textarea","link","meta","base","audio","video","source","canvas","applet","template","en-crypt"]
    let resources:[MigratedResource]
    var attachmentLinks:[String:Int] = [:]
    let pdfs:[String:InlinePDFSource]
    var pdfPages:[String:InlinePDFPage]=[:]
    var editingMedia:[String:String]=[:]
    let editingSupport:Bool
    init(images:[String:Data],resources:[MigratedResource],pdfs:[String:InlinePDFSource],editingSupport:Bool) { self.images=images; self.resources=resources; self.pdfs=pdfs;self.editingSupport=editingSupport }
    private func image(_ hash:String) -> String? {
        if let existing = tokens[hash] { return existing }
        guard assets.count < 128, let data = images[hash], data.count <= 25_000_000,
              Insecure.MD5.hash(data:data).map({String(format:"%02x",$0)}).joined() == hash,
              let source = CGImageSourceCreateWithData(data as CFData,nil), let type = CGImageSourceGetType(source),
              ["public.png","public.jpeg","public.tiff","com.compuserve.gif","com.microsoft.bmp","public.heic","public.heif","org.webmproject.webp"].contains(type as String),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:4096,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else { return nil }
        let pixels = image.width * image.height
        guard pixels + decodedPixels <= 40_000_000 else { return nil }
        decodedPixels += pixels
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png,UTType.png.identifier as CFString,1,nil) else { return nil }
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination), png.length <= 64_000_000 else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any] ?? [:]
        var width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? image.width
        var height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? image.height
        if let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue, [5,6,7,8].contains(orientation) { swap(&width,&height) }
        let token = UUID().uuidString.lowercased(); assets[token] = png as Data; tokens[hash] = token
        dimensions[token] = (max(1,width),max(1,height)); return token
    }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        nodes += 1; if nodes > 50_000 { parser.abortParsing(); return }
        let tag = name.lowercased()
        if blocked > 0 { blocked += 1; stack.append(""); return }
        if dangerous.contains(tag) {
            blocked = 1; stack.append(""); warnings.insert("Active content, custom stylesheets and encrypted content are not rendered.")
            if tag == "en-crypt" { output += "<span class=\"attachment-placeholder\">[Encrypted content retained]</span>" }; return
        }
        if tag == "en-note" { guard !root else { parser.abortParsing(); return }; root = true }
        guard root else { parser.abortParsing(); return }
        let mapped = tag == "en-note" ? "div" : tag
        var emitted = ""
        if tag == "en-media" || tag == "img" {
            let hash = (attributes["hash"] ?? "").lowercased()
            var editAttributes=""
            if editingSupport,tag == "en-media" {
                let key=UUID().uuidString.lowercased()
                editingMedia[key]="<en-media hash=\""+SafeENMLRenderer.escaped(hash)+"\" type=\""+SafeENMLRenderer.escaped(attributes["type"] ?? "application/octet-stream")+"\""+safeAttributes(attributes.filter { !["hash","type"].contains($0.key) },tag:"img")+"/>"
                editAttributes=" data-docvault-media=\"\(key)\" contenteditable=\"false\""
            }
            if tag == "en-media", let token = image(hash) {
                emitted = "img"; output += "<img"+editAttributes+" src=\"docvault-note://resource/\(token)\" alt=\"Embedded note image\"" + safeAttributes(imageLayout(attributes,token:token),tag:"img") + ">"
            } else if tag == "en-media", !hash.isEmpty, resources.filter({ $0.md5?.lowercased() == hash }).count == 1,
                      let index = resources.firstIndex(where:{ $0.md5?.lowercased() == hash }) {
                let resource = resources[index], token = UUID().uuidString.lowercased()
                attachmentLinks[token] = index
                let label = SafeENMLRenderer.escaped(NoteAttachmentPresentation.label(resource,index:index))
                let action = resource.file == nil ? "Missing archived attachment" : NoteAttachmentPresentation.supportsInline(resource.mime) ? "Preview attachment" : "Attachment · no safe inline preview"
                let firstPage=pdfPages.count
                let fallback="<a"+editAttributes+" class=\"attachment-placeholder\" href=\"docvault-attachment://preview/\(token)\">\(label) — \(action)</a>"
                if resource.mime.lowercased() == "application/pdf",let source=pdfs[hash],let document=source.document(),!document.isLocked {
                    let count=min(document.pageCount,200),available=max(0,400-pdfPages.count)
                    for page in 0..<min(count,available) {
                        let pageToken=UUID().uuidString.lowercased()
                        pdfPages[pageToken] = .init(source:source,page:page)
                        let bounds=document.page(at:page)?.bounds(for:.cropBox) ?? .init(x:0,y:0,width:612,height:792)
                        let width=max(1,min(1400,bounds.width)),height=max(1,width*bounds.height/max(1,bounds.width))
                        output += "<div"+editAttributes+(editingSupport && page > 0 ? " data-docvault-continuation=\"true\"" : "")+" style=\"margin:8px 0\"><img loading=\"lazy\" decoding=\"async\" width=\"\(Int(width))\" height=\"\(Int(height))\" style=\"display:block;width:100%;max-width:\(Int(width))px;height:auto;border:1px solid #ddd\" src=\"docvault-note://resource/\(pageToken)\" alt=\"\(label), page \(page+1)\"></div>"
                    }
                    if document.pageCount > min(count,available) { warnings.insert("Inline PDF preview is limited to 200 pages per attachment and 400 per note. Open the attachment for all pages.") }
                }
                if pdfPages.count == firstPage { output += fallback }
            } else { output += "<span"+editAttributes+" class=\"attachment-placeholder\">Unresolved attachment reference (\(SafeENMLRenderer.escaped(attributes["type"] ?? "unknown type"))) — see Original Attachments</span>"; warnings.insert("Unresolved or external media references are not fetched.") }
        } else if tag == "en-todo" {
            let checked=attributes["checked"] == "true"
            if editingSupport {
                output += "<span style=\"font-family:DocVaultCheckbox\" data-docvault-todo=\"\(checked)\" contenteditable=\"false\" role=\"checkbox\" aria-checked=\"\(checked)\" tabindex=\"0\">"+(checked ? "☑" : "☐")+"</span>"
            } else { output += checked ? "☑ " : "☐ " }
        }
        else if allowed.contains(mapped) { emitted = mapped; output += "<\(mapped)" + (editingSupport && tag == "en-note" ? " data-docvault-root=\"true\"" : "") + safeAttributes(attributes,tag:mapped) + ">" }
        else { warnings.insert("Unsupported ENML elements/attributes were omitted while retaining readable content.") }
        stack.append(["br","hr","col","img"].contains(emitted) ? "" : emitted)
    }
    /// ENML display dimensions are hints; fixed heights must not stretch a verified image
    /// when its width is reduced by the preview pane. No source bytes are changed.
    private func imageLayout(_ attributes:[String:String],token:String) -> [String:String] {
        var result = attributes
        guard let (width,height) = dimensions[token] else { return result }
        let style = SafeENMLRenderer.safeStyle(attributes["style"] ?? "")
        var declarations:[String:String] = [:]
        for item in style.split(separator:";") {
            let pair = item.split(separator:":",maxSplits:1)
            if pair.count == 2 { declarations[String(pair[0])] = String(pair[1]).replacingOccurrences(of:" !important",with:"") }
        }
        func length(_ value:String?) -> String? {
            guard let value, value.range(of:"^[0-9]+(?:[.][0-9]+)?(?:px|%|em|rem)?$",options:.regularExpression) != nil else { return nil }
            return Double(value) == nil ? value : value+"px"
        }
        var preferred = declarations["width"]
        if preferred == nil || preferred == "auto" {
            preferred = length(attributes["width"])
            if preferred == nil {
                let explicitHeight = declarations["height"] ?? attributes["height"] ?? ""
                let numeric = explicitHeight.replacingOccurrences(of:"px",with:"")
                if let requested = Double(numeric), requested > 0 { preferred = String(requested * Double(width) / Double(height))+"px" }
                else { preferred = "\(width)px" }
            }
        }
        let cap = length(declarations["max-width"]).map { "min(100%,\($0))" } ?? "100%"
        let rest = style.split(separator:";").filter { item in
            let key = String(item.split(separator:":",maxSplits:1)[0])
            return !["width","height","min-width","max-width","min-height","max-height"].contains(key)
        }.joined(separator:";")
        result["style"] = rest+";width:\(preferred!);max-width:\(cap) !important;min-width:0 !important;height:auto !important;min-height:0 !important;max-height:none !important"
        result["width"] = String(width); result["height"] = String(height)
        return result
    }
    private func safeAttributes(_ values:[String:String],tag:String) -> String {
        var result = ""
        if let style = values["style"] { let safe = SafeENMLRenderer.safeStyle(style); if !safe.isEmpty { result += " style=\"\(SafeENMLRenderer.escaped(safe))\"" }; if safe != style { warnings.insert("Only safe inline CSS is retained; external styles, positioning and unsupported declarations are omitted.") } }
        let numeric:Set<String> = ["colspan","rowspan","width","height","border","cellpadding","cellspacing","start","size","span"]
        for key in numeric.sorted() {
            if let value = values[key], value.count <= 7, value.range(of:"^[0-9]{1,5}%?$",options:.regularExpression) != nil { result += " \(key)=\"\(value)\"" }
        }
        if tag == "hr", values["noshade"] != nil { result += " noshade" }
        for key in ["align","valign","bgcolor","color","face","type"] {
            if let value = values[key], value.count <= 200, value.range(of:"^[A-Za-z0-9 #,.'_-]+$",options:.regularExpression) != nil { result += " \(key)=\"\(SafeENMLRenderer.escaped(value))\"" }
        }
        return result
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        guard let tag = stack.popLast() else { return }
        if blocked > 0 { blocked -= 1; return }
        if !tag.isEmpty { output += "</\(tag)>" }
    }
    func parser(_ parser:XMLParser,foundCharacters text:String) { if blocked == 0 { output += SafeENMLRenderer.escaped(text) } }
    func parser(_ parser:XMLParser,foundCDATA data:Data) { if blocked == 0 { output += SafeENMLRenderer.escaped(String(decoding:data,as:UTF8.self)) } }
    func parser(_ parser:XMLParser,foundInternalEntityDeclarationWithName name:String,value:String?) { parser.abortParsing() }
    func parser(_ parser:XMLParser,foundExternalEntityDeclarationWithName name:String,publicID:String?,systemID:String?) { parser.abortParsing() }
    func parser(_ parser:XMLParser,resolveExternalEntityName name:String,systemID:String?) -> Data? { nil }
}
