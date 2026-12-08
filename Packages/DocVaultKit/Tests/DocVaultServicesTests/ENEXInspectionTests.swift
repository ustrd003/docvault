import Foundation
import Testing
@testable import DocVaultServices

private func fixture() -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/representative.enex")
}
@Test func enexRepresentativeInspectionPreservesSourceAndReportsContent() throws {
    let source = fixture(), before = try Data(contentsOf: source)
    let report = try ENEXInspector.inspect(source); defer { report.removeTemporaryResults() }
    #expect(report.noteCount == 5); #expect(report.tags["Sample"] == 2)
    let first = try report.note(0)
    #expect(first.classifications.contains("PDF")); #expect(first.classifications.contains("Rich text")); #expect(first.classifications.contains("Mixed content"))
    #expect(first.resources[0].decodedBytes == 9); #expect(first.resources[0].filename == "../untrusted.pdf")
    #expect(first.attributes["author"] == "Fictional Author"); #expect(first.enml.contains("<en-media"))
    #expect(try report.note(1).resources[0].decodedBytes == 5)
    let clip = try report.note(2)
    #expect(clip.classifications.contains("Web clip")); #expect(clip.warnings.contains { $0.contains("Encrypted") }); #expect(clip.warnings.contains { $0.contains("Internal") }); #expect(clip.warnings.contains { $0.contains("Active") })
    let bad = try report.note(3)
    #expect(bad.warnings.contains { $0.contains("Malformed") }); #expect(bad.warnings.contains { $0.contains("Unsupported note") }); #expect(bad.resources[0].warnings.contains { $0.contains("base64") })
    #expect(try report.note(4).warnings.contains { $0.contains("Missing ENML") })
    #expect(try Data(contentsOf: source) == before)
    #expect(!FileManager.default.fileExists(atPath: report.directory.appendingPathComponent("untrusted.pdf").path))
}
@Test func enexRejectsEntitiesMalformedXMLAndCancellation() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("bad.enex")
    for xml in ["<en-export><note>", "<other/>", "<!DOCTYPE en-export [<!ENTITY leak SYSTEM 'file:///etc/passwd'>]><en-export><note><title>&leak;</title></note></en-export>", "<!DOCTYPE en-export [<!ENTITY expand 'test'>]><en-export/>"] {
        try Data(xml.utf8).write(to: url); let before = try Data(contentsOf: url)
        #expect(throws: (any Error).self) { try ENEXInspector.inspect(url) }
        #expect(try Data(contentsOf: url) == before)
    }
    #expect(throws: (any Error).self) { try ENEXInspector.inspect(fixture(), cancelled: { true }) }
}
@Test func enexStreamsLargeResourcesAndBoundsText() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).enex")
    defer { try? FileManager.default.removeItem(at: url) }
    var xml = "<en-export><note><title>Large fictional resource</title><content><![CDATA[<en-note/>]]></content><resource><data encoding='base64'>"
    xml += String(repeating: "YWFh", count: 400000)
    xml += "</data><mime>application/octet-stream</mime></resource></note></en-export>"
    try Data(xml.utf8).write(to: url)
    let report = try ENEXInspector.inspect(url); defer { report.removeTemporaryResults() }
    #expect(try report.note(0).resources[0].decodedBytes == 1200000)
    try Data(("<en-export><note><content>" + String(repeating: "a", count: 2100000) + "</content></note></en-export>").utf8).write(to: url)
    let capped = try ENEXInspector.inspect(url); defer { capped.removeTemporaryResults() }
    #expect(try capped.note(0).warnings.contains { $0.contains("truncated") })
}
