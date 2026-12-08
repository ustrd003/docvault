import Foundation
import CoreGraphics
import Testing
import DocVaultCore
@testable import DocVaultServices

private func correctionRaster(_ marks: (CGContext) -> Void) throws -> CGImage {
    let context = try #require(CGContext(data:nil,width:1000,height:1200,bitsPerComponent:8,bytesPerRow:1000,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0))
    context.setFillColor(CGColor(gray:1,alpha:1)); context.fill(CGRect(x:0,y:0,width:1000,height:1200)); marks(context)
    return try #require(context.makeImage())
}
@Test func captureCorrectionBlankRequiresRasterEvidence() throws {
    let white = try correctionRaster { _ in }
    #expect(PageVisualInspector.assess(white).confidentlyBlank)
    let noise = try correctionRaster { c in c.setFillColor(CGColor(gray:0.7,alpha:1)); c.fill(CGRect(x:100,y:100,width:3,height:3)) }
    #expect(!PageVisualInspector.assess(noise).confidentlyBlank)
    #expect(PageVisualInspector.assess(noise,noRecognizedText:true).confidentlyBlank)
    let halo = try correctionRaster { c in
        c.setStrokeColor(CGColor(gray:0.97,alpha:1)); c.setLineWidth(1); c.stroke(CGRect(x:100,y:100,width:150,height:150))
        c.setFillColor(CGColor(gray:0.7,alpha:1)); c.fill(CGRect(x:100,y:100,width:3,height:3)); c.fill(CGRect(x:248,y:248,width:3,height:3))
    }
    #expect(PageVisualInspector.assess(halo,noRecognizedText:true).confidentlyBlank)
    let image = try correctionRaster { c in c.setFillColor(CGColor(gray:0.97,alpha:1)); c.fill(CGRect(x:100,y:100,width:700,height:400)) }
    #expect(!PageVisualInspector.assess(image,noRecognizedText:true).confidentlyBlank)
    let faintText = try correctionRaster { c in c.setFillColor(CGColor(gray:0.97,alpha:1)); for x in stride(from:100,to:180,by:15) { c.fill(CGRect(x:x,y:100,width:5,height:10)) } }
    #expect(!PageVisualInspector.assess(faintText,noRecognizedText:true).confidentlyBlank)
    #expect(VisionOCRRecognizer.readingRotation(dx:-0.5,dy:0) == 180)
    #expect(VisionOCRRecognizer.readingRotation(dx:0.5,dy:0) == 0)
    #expect(VisionOCRRecognizer.readingRotation(dx:0.001,dy:0) == nil)
}
private actor CorrectionCalls { var count = 0; func add() { count += 1 } }
private struct CorrectionProvider: PageAnalysisProvider {
    let calls: CorrectionCalls
    var analysisProviderID: String { "capture-correction-fixture" }
    func readiness() async -> ModelReadiness { .init(isAvailable:true,message:"Deterministic fixture") }
    func runSyntheticDiagnostic() async -> DiagnosticReport { .init(readiness:await readiness(),outcome:"Fixture") }
    func analyze(_ input:DocumentAnalysisInput) async -> DiagnosticReport { await runSyntheticDiagnostic() }
    func analysisBudget() async throws -> AnalysisBudget { .init(contextTokens:8192,instructionTokens:0,schemaTokens:0,outputTokens:0,marginTokens:0,countingMethod:"fixture") }
    func countAnalysisPrompt(slices:[AnalysisSlice],pages:[SourceTextPage],mode:AnalysisMode) async throws -> Int { 100 }
    func analyzeChunk(slices:[AnalysisSlice],pages:[SourceTextPage],mode:AnalysisMode) async throws -> ChunkFindings {
        await calls.add(); #expect(!slices.contains { $0.page == 3 })
        return .init(identified:true,filename:"Fictional scanner bill.pdf",notebook:"Inbox",summary:"Synthetic usable pages only.",findings:[])
    }
}
@Test func captureCorrectionPartialAnalysisAndDiagnosticsPreserveOriginal() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let pdf = try makePDF(["Fictional bill with usable text and no personal data."])
    defer { try? FileManager.default.removeItem(at:pdf) }
    let original = try Data(contentsOf:pdf), store = try await LocalLibraryStore.open(at:root)
    let record = try await store.importPDF(from:pdf), calls = CorrectionCalls(), config = ExtractionConfiguration()
    let pages = (1...4).map { SourceTextPage(number:$0,text:$0 == 3 ? "" : "Fictional bill usable page \($0).",status:$0 == 3 ? .failed : .completed) }
    let extraction = DocumentExtractionResult(documentID:record.id,sourceSHA256:record.sha256,configuration:config,engine:VisionOCRRecognizer.engineSignature,pages:pages,startedAt:Date(),durationSeconds:0,status:.partial,warnings:[])
    let processor = InboxProcessor(store:store,provider:CorrectionProvider(calls:calls),extraction:extraction)
    try await processor.process(record.id)
    #expect(await calls.count == 0)
    #expect(try await store.document(record.id).processingDiagnostic?.state == "skipped")
    try await processor.process(record.id,allowPartialAnalysis:true)
    let after = try await store.document(record.id)
    #expect(await calls.count == 1)
    #expect(after.processingDiagnostic?.analyzedPages == [1,2,4])
    #expect(after.processingDiagnostic?.unavailablePages == [3])
    #expect(after.approved == nil && after.suggested != nil)
    #expect(try Data(contentsOf:pdf) == original)
    #expect(try Data(contentsOf:await store.documentURL(record.id)) == original)
    var blankPages = pages; blankPages[2].status = .blank
    let complete = DocumentExtractionResult(pages:blankPages)
    #expect(!complete.hasIncompletePages)
    #expect(ProcessingDiagnostic(state:"ready",reason:"fixture",extraction:complete).blankPages == [3])
    await store.close()
}
@Test func captureCorrectionFolderResolutionPersists() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let folder = root.appendingPathComponent("scanner"); try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    let store = try await LocalLibraryStore.open(at:root.appendingPathComponent("library")), capture = try await FolderCaptureService.open(store:store)
    try await capture.addFolder(name:"Synthetic scanner",url:folder)
    let first = try #require(await capture.snapshot().state.folders.first)
    #expect(first.effectiveOCRDPI == 200)
    try await capture.setOption(folderID:first.id,option:.dpi(300))
    #expect(try await store.loadFolderCaptureState().folders.first?.effectiveOCRDPI == 300)
    do { try await capture.setOption(folderID:first.id,option:.dpi(600)); Issue.record("Unsupported DPI accepted") } catch { }
    await store.close()
}
private struct SilentCorrectionOCR: PageOCRRecognizing {
    var fail = false
    func recognize(_ image:CGImage,configuration:ExtractionConfiguration,cancellation:ExtractionCancellation,progress:@escaping @Sendable(Double)->Void) throws -> OCRRecognition {
        if fail { throw OCRRecognitionError.renderingFailed }
        return .init(text:"",meanConfidence:nil)
    }
}
@Test func captureCorrectionBlankCompletionAndImageFailuresRemainDistinct() async throws {
    let blank = try makePDF([""])
    defer { try? FileManager.default.removeItem(at:blank) }
    let extraction = try await PDFTextExtractor.extract(from:blank,configuration:.init(),recognizer:SilentCorrectionOCR())
    #expect(extraction.status == .completed && extraction.pages[0].status == .blank)
    let image = try correctionRaster { c in c.setFillColor(CGColor(gray:0.5,alpha:1)); c.fill(CGRect(x:50,y:50,width:700,height:700)) }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
    defer { try? FileManager.default.removeItem(at:file) }
    var box = CGRect(x:0,y:0,width:600,height:700)
    let context = try #require(CGContext(file as CFURL,mediaBox:&box,nil))
    context.beginPDFPage(nil); context.draw(image,in:box); context.endPDFPage(); context.closePDF()
    let bytes = try Data(contentsOf:file)
    let silent = try await PDFTextExtractor.extract(from:file,configuration:.init(),recognizer:SilentCorrectionOCR())
    let failed = try await PDFTextExtractor.extract(from:file,configuration:.init(),recognizer:SilentCorrectionOCR(fail:true))
    #expect(silent.status == .partial && silent.pages[0].status == .skipped)
    #expect(failed.status == .partial && failed.pages[0].status == .failed)
    #expect(try Data(contentsOf:file) == bytes)
}
