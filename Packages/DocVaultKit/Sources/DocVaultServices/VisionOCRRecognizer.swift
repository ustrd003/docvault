import Foundation
import Vision
import PDFKit
import CoreImage
import CoreGraphics
import ImageIO
import DocVaultCore

/// Only cancellation state and the current request cross threads; page images stay on the worker.
public final class ExtractionCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var request: VNRequest?
    public init() {}
    public var isCancelled: Bool { lock.withLock { cancelled } }
    public func cancel() {
        let current = lock.withLock { cancelled = true; return request }
        current?.cancel()
    }
    func register(_ request: VNRequest) throws {
        let stopped = lock.withLock { self.request = request; return cancelled }
        if stopped { request.cancel(); throw CancellationError() }
    }
    func unregister() { lock.withLock { request = nil } }
}

public struct OCRRecognition: Sendable {
    public let text: String
    public let meanConfidence: Double?
    public let orientation: String
    public let suggestedRotationDegrees: Int?
    public let blankAssessment: PageVisualAssessment?
    public init(text: String, meanConfidence: Double?, orientation: String = "up", suggestedRotationDegrees: Int? = nil, blankAssessment: PageVisualAssessment? = nil) {
        self.text = text; self.meanConfidence = meanConfidence; self.orientation = orientation; self.suggestedRotationDegrees = suggestedRotationDegrees; self.blankAssessment = blankAssessment
    }
}
public protocol PageOCRRecognizing: Sendable {
    func recognize(_ image: CGImage, configuration: ExtractionConfiguration, cancellation: ExtractionCancellation,
                   progress: @escaping @Sendable (Double) -> Void) throws -> OCRRecognition
}
public enum OCRRecognitionError: Error { case unsupportedLanguages, renderingFailed }

public struct VisionOCRRecognizer: PageOCRRecognizing {
    public init() {}
    public static let requestRevision = VNRecognizeTextRequestRevision3
    public static var engineSignature: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let pdfVersion = Bundle(for: PDFDocument.self).object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unavailable"
        let visionVersion = Bundle(for: VNRequest.self).object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unavailable"
        return "DocVaultExtraction/2.2 blank+logical-direction+tiles; PDFKit \(pdfVersion); Vision \(visionVersion) VNRecognizeTextRequest revision \(requestRevision); macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
    public static func supportedLanguages() throws -> [String] {
        let request = VNRecognizeTextRequest(); request.revision = requestRevision; request.recognitionLevel = .accurate
        return try request.supportedRecognitionLanguages()
    }
    private struct Line {
        let text: String
        var bounds: CGRect
        let confidence: Double
        let upright: Bool
        let direction: Int?
    }
    private func lines(in image: CGImage, orientation: CGImagePropertyOrientation, configuration: ExtractionConfiguration,
                       cancellation: ExtractionCancellation, progress: @escaping @Sendable (Double) -> Void, minimumTextHeight: Float = 0) throws -> [Line] {
        if cancellation.isCancelled { throw CancellationError() }
        let request = VNRecognizeTextRequest()
        request.revision = Self.requestRevision; request.recognitionLevel = .accurate; request.minimumTextHeight = minimumTextHeight
        request.recognitionLanguages = configuration.recognitionLanguages; request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = configuration.recognitionLanguages.count > 1
        request.progressHandler = { _, fraction, _ in progress(fraction) }
        try cancellation.register(request)
        defer { cancellation.unregister() }
        try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:]).perform([request])
        if cancellation.isCancelled { throw CancellationError() }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = try? candidate.boundingBox(for: candidate.string.startIndex..<candidate.string.endIndex)
            let dx = (box?.topRight.x ?? observation.boundingBox.maxX) - (box?.topLeft.x ?? observation.boundingBox.minX)
            let dy = (box?.topRight.y ?? observation.boundingBox.maxY) - (box?.topLeft.y ?? observation.boundingBox.maxY)
            let direction: Int?
            if candidate.string.count >= 8,
               let first = try? candidate.boundingBox(for:candidate.string.startIndex..<candidate.string.index(candidate.string.startIndex,offsetBy:3)),
               let last = try? candidate.boundingBox(for:candidate.string.index(candidate.string.endIndex,offsetBy:-3)..<candidate.string.endIndex) {
                let x = last.boundingBox.midX-first.boundingBox.midX, y = last.boundingBox.midY-first.boundingBox.midY
                direction = Self.readingRotation(dx:x,dy:y)
            } else { direction = nil }
            return Line(text:candidate.string,bounds:observation.boundingBox,confidence:Double(candidate.confidence),upright:direction.map { $0 == 0 } ?? (dx > abs(dy)*2),direction:direction)
        }
    }
    static func readingRotation(dx: Double, dy: Double) -> Int? {
        guard hypot(dx,dy) >= 0.01 else { return nil }
        if abs(dx) > abs(dy)*2 { return dx > 0 ? 0 : 180 }
        if abs(dy) > abs(dx)*2 { return dy > 0 ? 90 : 270 }
        return nil
    }
    public func recognize(_ image: CGImage, configuration: ExtractionConfiguration, cancellation: ExtractionCancellation,
                          progress: @escaping @Sendable (Double) -> Void) throws -> OCRRecognition {
        let supported = try Self.supportedLanguages()
        guard configuration.recognitionLanguages.allSatisfy(supported.contains) else { throw OCRRecognitionError.unsupportedLanguages }
        let orientations: [(CGImagePropertyOrientation, String)] = [(.up, "up"), (.right, "right"), (.down, "down"), (.left, "left")]
        var selected: [Line] = []; var selectedOrientation = CGImagePropertyOrientation.up; var selectedName = "up"
        var bestScore = -1.0
        var suggestedRotation: Int?
        for (orientation, name) in orientations {
            let candidate = try lines(in: image, orientation: orientation, configuration: configuration, cancellation: cancellation, progress: progress)
            if name == "up" {
                let orientationLines = try lines(in:image,orientation:.up,configuration:configuration,cancellation:cancellation,progress:progress,minimumTextHeight:0.03125)
                let votes = orientationLines.compactMap(\.direction)
                if let winner = Dictionary(grouping:votes.filter { $0 != 0 },by:{ $0 }).max(by:{ $0.value.count < $1.value.count }), winner.key != 0, winner.value.count >= 2, Double(winner.value.count)/Double(max(1,votes.count)) >= 0.25 { suggestedRotation = winner.key }
                if candidate.isEmpty {
                    let blank = PageVisualInspector.assess(image,noRecognizedText:true)
                    if blank.confidentlyBlank { return .init(text:"",meanConfidence:nil,blankAssessment:blank) }
                }
            }
            let upright = candidate.filter(\.upright).count
            let ratio = candidate.isEmpty ? 0 : Double(upright) / Double(candidate.count)
            // Geometric direction is not a confidence/accuracy score. It prevents reversed reading order.
            let score = candidate.reduce(0) { $0 + Double($1.text.count) * $1.confidence } * (ratio >= 0.7 ? 1 : 0.05)
            if score > bestScore { selected = candidate; selectedOrientation = orientation; selectedName = name; bestScore = score }
            if ratio >= 0.7 && TextQualityAssessment.assess(candidate.map(\.text).joined(separator: " ")).isUsable { break }
        }
        if cancellation.isCancelled { throw CancellationError() }
        let uprightImage: CGImage
        if selectedOrientation == .up { uprightImage = image }
        else {
            let transformed = CIImage(cgImage: image).oriented(selectedOrientation)
            guard let rendered = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(transformed, from: transformed.extent) else { throw OCRRecognitionError.renderingFailed }
            uprightImage = rendered
        }
        // Overlapping strips recover short lines that whole-page detection can omit. Crop buffers share
        // the current page; neither full-document bitmaps nor invented/concatenated OCR strings are retained.
        let tileHeight = min(1000, uprightImage.height)
        if uprightImage.height > tileHeight {
            let step = max(1, tileHeight - 200)
            for top in stride(from: 0, to: uprightImage.height, by: step) {
                if cancellation.isCancelled { throw CancellationError() }
                let height = min(tileHeight, uprightImage.height - top)
                if height < 100 { continue }
                guard let tile = uprightImage.cropping(to: CGRect(x: 0, y: top, width: uprightImage.width, height: height)) else { throw OCRRecognitionError.renderingFailed }
                let recognized = try lines(in: tile, orientation: .up, configuration: configuration, cancellation: cancellation, progress: progress)
                for var line in recognized {
                    line.bounds = CGRect(x: line.bounds.minX,
                        y: (Double(uprightImage.height - top - height) + line.bounds.minY * Double(height)) / Double(uprightImage.height),
                        width: line.bounds.width, height: line.bounds.height * Double(height) / Double(uprightImage.height))
                    if let duplicate = selected.firstIndex(where: { old in
                        let intersection = old.bounds.intersection(line.bounds)
                        let area = min(old.bounds.width * old.bounds.height, line.bounds.width * line.bounds.height)
                        return !intersection.isNull && area > 0 && intersection.width * intersection.height / area > 0.65 &&
                            abs(old.bounds.midY - line.bounds.midY) < max(old.bounds.height, line.bounds.height) * 0.6
                    }) {
                        let old = selected[duplicate]
                        if line.text.count > old.text.count || (line.text.count == old.text.count && line.confidence > old.confidence) { selected[duplicate] = line }
                    } else { selected.append(line) }
                }
            }
        }
        var rows: [[Line]] = []
        for line in selected.sorted(by: { $0.bounds.midY > $1.bounds.midY }) {
            if let index = rows.firstIndex(where: { abs($0[0].bounds.midY - line.bounds.midY) <= max(0.004, min($0[0].bounds.height, line.bounds.height) * 0.5) }) { rows[index].append(line) }
            else { rows.append([line]) }
        }
        let ordered = rows.flatMap { $0.sorted { $0.bounds.minX < $1.bounds.minX } }
        let mean = ordered.isEmpty ? nil : ordered.map(\.confidence).reduce(0, +) / Double(ordered.count)
        return .init(text: ordered.map(\.text).joined(separator: "\n"), meanConfidence: mean, orientation: selectedName, suggestedRotationDegrees: suggestedRotation)
    }
}
