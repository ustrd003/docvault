import Foundation
import PDFKit
import CoreGraphics
import DocVaultCore

public typealias ExtractedPDFPage = SourceTextPage
public typealias ExtractedPDF = DocumentExtractionResult

public enum PDFExtractionError: Error, LocalizedError, Equatable {
    case oversized, unreadable, locked, tooManyPages, empty, invalidConfiguration
    public var errorDescription: String? {
        switch self {
        case .oversized: "This test workflow supports PDFs up to 50 MB."
        case .unreadable: "The PDF could not be read or has no pages. Check that it is downloaded and valid."
        case .locked: "Unlock the PDF before processing it."
        case .tooManyPages: "This test workflow supports up to 256 pages. No pages were silently skipped."
        case .empty: "The PDF has no pages."
        case .invalidConfiguration: "Extraction configuration is invalid. Use supported languages, 72–300 DPI and a 600–3200 pixel cap."
        }
    }
}

public enum PDFTextExtractor {
    public static func extract(from url: URL, configuration: ExtractionConfiguration = .init(), documentID: UUID? = nil,
                               cancellation: ExtractionCancellation = .init(),
                               progress: (@Sendable (ExtractionProgress) -> Void)? = nil,
                               checkpoint: (@Sendable (ExtractedPDF) async throws -> Void)? = nil) async throws -> ExtractedPDF {
        try await extract(from: url, configuration: configuration, documentID: documentID, cancellation: cancellation,
                          progress: progress, checkpoint: checkpoint, recognizer: VisionOCRRecognizer())
    }

    static func extract(from url: URL, configuration: ExtractionConfiguration, documentID: UUID? = nil,
                        cancellation: ExtractionCancellation = .init(), progress: (@Sendable (ExtractionProgress) -> Void)? = nil,
                        checkpoint: (@Sendable (ExtractedPDF) async throws -> Void)? = nil,
                        recognizer: any PageOCRRecognizing) async throws -> ExtractedPDF {
        guard configuration.isValid else { throw PDFExtractionError.invalidConfiguration }
        let worker = Task.detached(priority: .userInitiated) {
            let clock = ContinuousClock(); let start = clock.now; let startedAt = Date()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else { throw PDFExtractionError.unreadable }
            guard let size = values.fileSize, size <= 50 * 1024 * 1024 else { throw PDFExtractionError.oversized }
            guard let pdf = PDFDocument(url: url) else { throw PDFExtractionError.unreadable }
            guard !pdf.isLocked else { throw PDFExtractionError.locked }
            guard pdf.pageCount > 0 else { throw PDFExtractionError.empty }
            guard pdf.pageCount <= 256 else { throw PDFExtractionError.tooManyPages }
            let sourceHash = try LocalLibraryStore.checksum(of: url)
            let total = pdf.pageCount
            var pages: [SourceTextPage] = []
            func artifact(_ status: ExtractionStatus, includePending: Bool) -> ExtractedPDF {
                let remainder = includePending ? ((pages.count + 1)..<(total + 1)).map {
                    SourceTextPage(number: $0, text: "", method: .none, status: .pending)
                } : []
                return .init(documentID: documentID, sourceSHA256: sourceHash, configuration: configuration,
                    engine: VisionOCRRecognizer.engineSignature, pages: pages + remainder, startedAt: startedAt,
                    durationSeconds: elapsed(start), status: status, warnings: status == .cancelled ? ["Extraction cancelled. Completed pages were retained; rerun to process the remainder."] : [])
            }
            for index in 0..<total {
                if cancellation.isCancelled || Task.isCancelled {
                    for number in (index + 1)...total { pages.append(.init(number: number, text: "", method: .none, status: .cancelled, warnings: ["Not completed because extraction was cancelled."])) }
                    break
                }
                let beforePages = pages
                progress?(.init(pageNumber: index + 1, totalPages: total, pages: beforePages, stage: "Inspecting text layer"))
                let pageResult = autoreleasepool {
                    processPage(pdf.page(at: index), number: index + 1, configuration: configuration,
                        cancellation: cancellation, recognizer: recognizer) { stage in
                            progress?(.init(pageNumber: index + 1, totalPages: total, pages: beforePages, stage: stage))
                        }
                }
                pages.append(pageResult)
                let interim = artifact(index + 1 == total ? finalStatus(pages) : .processing, includePending: true)
                try await checkpoint?(interim)
                progress?(.init(pageNumber: index + 1, totalPages: total, pages: pages, stage: pageResult.status == .cancelled ? "Cancelled" : "Page completed"))
            }
            guard try LocalLibraryStore.checksum(of: url) == sourceHash else { throw LibraryError.integrityFailure }
            let result = artifact(cancellation.isCancelled ? .cancelled : finalStatus(pages), includePending: false)
            try await checkpoint?(result)
            return result
        }
        return try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { cancellation.cancel(); worker.cancel() })
    }

    private static func finalStatus(_ pages: [SourceTextPage]) -> ExtractionStatus {
        if pages.contains(where: { $0.status == .cancelled }) { return .cancelled }
        return pages.contains { $0.status == .failed || $0.status == .skipped || $0.status == .pending } ? .partial : .completed
    }
    private static func elapsed(_ start: ContinuousClock.Instant) -> Double {
        let c = start.duration(to: ContinuousClock.now).components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
    private static func processPage(_ page: PDFPage?, number: Int, configuration: ExtractionConfiguration,
                                    cancellation: ExtractionCancellation, recognizer: any PageOCRRecognizing,
                                    progress: @escaping @Sendable (String) -> Void) -> SourceTextPage {
        guard let page else { return .init(number: number, text: "", method: .none, status: .failed, warnings: ["PDFKit could not load this page."]) }
        let nativeStart = ContinuousClock.now
        let native = page.string ?? ""
        let quality = TextQualityAssessment.assess(native)
        let nativeDuration = elapsed(nativeStart)
        var result = SourceTextPage(number: number, text: native, warnings: quality.reasons)
        result.nativeQuality = quality; result.nativeDurationSeconds = nativeDuration; result.extractedAt = Date()
        if configuration.mode != .forceOCR && quality.isUsable {
            result.status = quality.isUsable ? .completed : .skipped
            if !quality.isUsable { result.warnings.append("Existing text is weak or absent. OCR was disabled; this page is not included as usable AI input.") }
            return result
        }
        let ocrStart = ContinuousClock.now
        do {
            if cancellation.isCancelled { throw CancellationError() }
            progress("Rendering page for local OCR")
            let image = try render(page, configuration: configuration)
            result.renderWidth = image.width; result.renderHeight = image.height
            result.recognitionLanguages = configuration.recognitionLanguages
            let visual = PageVisualInspector.assess(image)
            result.visualAssessment = visual
            if native.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && visual.confidentlyBlank {
                result = .init(number: number, text: "", method: .none, status: .blank, warnings: [visual.reason])
                result.visualAssessment = visual
                result.nativeQuality = quality; result.nativeDurationSeconds = nativeDuration
                result.renderWidth = image.width; result.renderHeight = image.height
            } else if configuration.mode == .existingTextOnly {
                result.status = .skipped; result.warnings.append("OCR disabled. Nonblank/image-only or uncertain content is not included as usable AI text.")
            } else {
                progress("Preparing local Vision OCR — first use may take longer")
                let recognized = try recognizer.recognize(image, configuration: configuration, cancellation: cancellation) { fraction in
                    progress("OCR page \(number): \(Int(fraction * 100))%")
                }
                let ocrQuality = TextQualityAssessment.assess(recognized.text)
                let postVisual = recognized.blankAssessment ?? (recognized.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && native.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? PageVisualInspector.assess(image,noRecognizedText:true) : visual)
                let useOCR = configuration.mode == .forceOCR || ocrQuality.isUsable ||
                    ocrQuality.meaningfulCharacters > quality.meaningfulCharacters
                if recognized.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && native.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && postVisual.confidentlyBlank {
                    result = .init(number:number,text:"",method:.none,status:.blank,warnings:[postVisual.reason])
                } else if recognized.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !quality.isUsable {
                    result.status = .skipped; result.warnings.append("Visible nonblank/image-only or unreadable content produced no OCR text. It is not classified blank or analyzed as text.")
                } else if useOCR {
                    result = .init(number: number, text: recognized.text, method: .ocr,
                        status: ocrQuality.isUsable ? .completed : .failed,
                        warnings: ocrQuality.isUsable ? [] : ["OCR did not yield adequate text. Review this page or file manually."] + ocrQuality.reasons)
                } else {
                    result.status = .failed
                    result.warnings.append("OCR was evaluated but did not improve the weak text layer. Review this page manually.")
                }
                result.nativeQuality = quality; result.nativeDurationSeconds = nativeDuration
                result.renderWidth = image.width; result.renderHeight = image.height
                result.recognitionLanguages = configuration.recognitionLanguages
                result.meanRecognitionConfidence = recognized.meanConfidence
                result.appliedOCROrientation = recognized.orientation
                result.visualAssessment = postVisual
                result.suggestedPreviewRotation = recognized.suggestedRotationDegrees
                if let degrees = recognized.suggestedRotationDegrees { result.warnings.append("Possible page orientation issue (OCR direction may be ambiguous): verify a \(degrees)° preview correction. Original PDF is unchanged.") }
            }
        } catch is CancellationError {
            result.status = .cancelled; result.warnings.append("OCR cancelled; staged original retained.")
        } catch OCRRecognitionError.unsupportedLanguages {
            result.status = .failed; result.warnings.append("Configured recognition language is not supported by this Vision revision.")
        } catch {
            if cancellation.isCancelled { result.status = .cancelled; result.warnings.append("OCR cancelled; staged original retained.") }
            else { result.status = .failed; result.warnings.append("Local page rendering or OCR failed. Retry with another mode or file manually.") }
        }
        result.ocrDurationSeconds = elapsed(ocrStart); result.extractedAt = Date()
        return result
    }

    private static func render(_ page: PDFPage, configuration: ExtractionConfiguration) throws -> CGImage {
        guard let ref = page.pageRef else { throw OCRRecognitionError.renderingFailed }
        let box = ref.getBoxRect(.cropBox)
        guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else { throw OCRRecognitionError.renderingFailed }
        let rotated = abs(page.rotation % 180) == 90
        let width = rotated ? box.height : box.width; let height = rotated ? box.width : box.height
        let scale = min(Double(configuration.renderDPI) / 72, Double(configuration.maximumPixelDimension) / max(width, height))
        let w = max(1, Int((width * scale).rounded())); let h = max(1, Int((height * scale).rounded()))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { throw OCRRecognitionError.renderingFailed }
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.concatenate(ref.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: w, height: h), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(ref)
        guard let image = context.makeImage() else { throw OCRRecognitionError.renderingFailed }
        return image
    }
}
