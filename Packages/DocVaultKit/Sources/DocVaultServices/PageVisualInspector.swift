import Foundation
import CoreGraphics
import DocVaultCore

/// Conservative full-raster checks; OCR silence alone never proves a blank page.
public enum PageVisualInspector {
    public static func assess(_ image: CGImage, noRecognizedText: Bool = false) -> PageVisualAssessment {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue), let data = context.data else {
            return .init(confidentlyBlank:false,background:0,markedFraction:1,reason:"Raster could not be assessed; not classified blank.")
        }
        context.setFillColor(CGColor(gray:1,alpha:1)); context.fill(CGRect(x:0,y:0,width:w,height:h)); context.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        let bytes = data.assumingMemoryBound(to:UInt8.self), count = w*h
        var histogram = [Int](repeating:0,count:256)
        for index in 0..<count { histogram[Int(bytes[index])] += 1 }
        let background = (0...255).max { histogram[$0] < histogram[$1] } ?? 0
        var weak = 0, strong = 0, faint = 0
        for index in 0..<count {
            let value = Int(bytes[index]); if value < background-5 { faint += 1 }; if value < background-12 { weak += 1 }; if value < background-35 { strong += 1 }
        }
        let fraction = Double(weak)/Double(count)
        guard background >= 240 else { return .init(confidentlyBlank:false,background:background,markedFraction:fraction,reason:"Page is not predominantly near-white; image/low-contrast content remains uncertain.") }
        if faint == 0 { return .init(confidentlyBlank:true,background:background,markedFraction:fraction,reason:"Near-white raster with no detectable marks. Original page retained.") }
        guard noRecognizedText, fraction <= 0.001, Double(strong)/Double(count) <= 0.00025 else {
            return .init(confidentlyBlank:false,background:background,markedFraction:fraction,reason:"Visible marks or uncertain faint content; absence of OCR text is not proof of blankness.")
        }
        var visited = [UInt8](repeating:0,count:count), components: [CGRect] = []
        var largestStrong = 0, largestStrongSpan = 0
        for index in 0..<count where visited[index] == 0 && Int(bytes[index]) < background-5 {
            var queue = [index], cursor = 0, minX = index%w, maxX = minX, minY = index/w, maxY = minY, strongCount = 0
            visited[index] = 1
            while cursor < queue.count {
                let item = queue[cursor]; cursor += 1; let x = item%w, y = item/w
                minX = min(minX,x); maxX = max(maxX,x); minY = min(minY,y); maxY = max(maxY,y)
                if Int(bytes[item]) < background-35 { strongCount += 1 }
                for next in [x>0 ? item-1 : -1,x+1<w ? item+1 : -1,y>0 ? item-w : -1,y+1<h ? item+w : -1] where next >= 0 {
                    if visited[next] == 0 && Int(bytes[next]) < background-5 { visited[next] = 1; queue.append(next) }
                }
            }
            let box = CGRect(x:minX,y:minY,width:maxX-minX+1,height:maxY-minY+1)
            if strongCount > 0 { largestStrong = max(largestStrong,strongCount);  }
            if queue.count >= 12, box.height >= 4, box.height <= Double(h)*0.03, box.width >= box.height*0.15, box.width <= box.height*2.5 { components.append(box) }
            if box.width > Double(w)*0.35 && box.height > Double(h)*0.1 { return .init(confidentlyBlank:false,background:background,markedFraction:fraction,reason:"Large faint image/graphic region detected; not classified blank.") }
        }
        for box in components {
            let row = components.filter { abs($0.midY-box.midY) <= max($0.height,box.height)*0.45 && $0.height >= box.height*0.5 && $0.height <= box.height*2 && abs($0.midX-box.midX) <= max($0.height,box.height)*12 }
            let span = (row.map(\.maxX).max() ?? 0) - (row.map(\.minX).min() ?? 0)
            let similar = row.filter { abs($0.height-box.height) <= box.height*0.25 && abs($0.midY-box.midY) <= box.height*0.2 }
            if similar.count >= 4 && span > box.height*4 { return .init(confidentlyBlank:false,background:background,markedFraction:fraction,reason:"Text-like faint mark structure detected; not classified blank.") }
        }
        // Dark specks linked by a faint scanner halo must remain separate components.
        visited = [UInt8](repeating:0,count:count)
        for index in 0..<count where visited[index] == 0 && Int(bytes[index]) < background-35 {
            var queue = [index], cursor = 0, minX = index%w, maxX = minX, minY = index/w, maxY = minY
            visited[index] = 1
            while cursor < queue.count {
                let item = queue[cursor]; cursor += 1; let x = item%w, y = item/w
                minX = min(minX,x); maxX = max(maxX,x); minY = min(minY,y); maxY = max(maxY,y)
                for next in [x>0 ? item-1 : -1,x+1<w ? item+1 : -1,y>0 ? item-w : -1,y+1<h ? item+w : -1] where next >= 0 {
                    if visited[next] == 0 && Int(bytes[next]) < background-35 { visited[next] = 1; queue.append(next) }
                }
            }
            largestStrongSpan = max(largestStrongSpan,max(maxX-minX+1,maxY-minY+1))
        }
        let blank = largestStrong <= max(8,Int(Double(count)*0.0002)) && largestStrongSpan <= max(3,Int(Double(max(w,h))*0.025))
        return .init(confidentlyBlank:blank,background:background,markedFraction:fraction,reason:blank ? "Near-white scan, only sparse small artifacts and no OCR text; classified blank. Original retained; inspect faint marks manually." : "Nonblank graphic/mark structure remains; not classified blank.")
    }
}
