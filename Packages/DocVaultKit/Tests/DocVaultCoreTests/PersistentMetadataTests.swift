import Foundation
import Testing
@testable import DocVaultCore

@Test func metadataRoundTripPreservesCompleteSchemaAndSeparateApproval() throws {
    let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
    var record = DocumentMetadata(originalFilename: "Scan_0001.pdf", sourceFormat: "pdf", fileSize: 123,
        sha256: String(repeating: "a", count: 64), importSource: "synthetic-test", now: timestamp)
    record.suggested = .init(filename: "AI proposed name.pdf", title: "Suggested title", documentType: "Bill",
        documentDate: .init(value: "2026-06", precision: .month), billingPeriod: "2026-06",
        notebookID: DemoNotebooks.choices[0].id, tags: ["Utilities"], merchant: "Example Utility",
        amount: .init(value: "42.75", currency: "USD"), summary: "Fictional bill.")
    record.reviewDraft = .init(filename: "Edited name.pdf", title: "Human title")
    record.approved = record.reviewDraft
    record.status = .approved
    record.aiProvider = .init(name: "Synthetic stub", onDevice: true, generatedAt: timestamp, durationSeconds: 1.25)
    record.evidence = [.init(field: "billingPeriod", excerpt: "June 2026", disposition: .explicit, pages: [.init(number: 2, text: "Billing period: June 2026")])]
    record.recordRevision(now: timestamp)
    let decoded = try MetadataCodec.decode(MetadataCodec.encode(record))
    #expect(decoded == record)
    #expect(decoded.originalFilename == "Scan_0001.pdf")
    #expect(decoded.suggested?.filename == "AI proposed name.pdf")
    #expect(decoded.approved?.filename == "Edited name.pdf")
    #expect(decoded.revision.number == 2)
}

@Test func unknownSchemaAndInvalidIntegrityFieldsAreRejected() throws {
    #expect(throws: MetadataCodingError.unsupportedSchema(999)) { try MetadataCodec.decode(Data(#"{"schemaVersion":999}"#.utf8)) }
    #expect(throws: MetadataCodingError.unsupportedSchema(0)) { try MetadataCodec.decode(Data(#"{"schemaVersion":0}"#.utf8)) }
    let record = DocumentMetadata(originalFilename: "bill.pdf", sourceFormat: "pdf", fileSize: 1, sha256: "not-a-hash", importSource: "test")
    #expect(throws: MetadataCodingError.invalidRecord) { try MetadataCodec.decode(MetadataCodec.encode(record)) }
}

@Test func documentDatesAndMoneyDoNotInventPrecision() {
    #expect(DocumentDate(value: "2026", precision: .year).isValid)
    #expect(DocumentDate(value: "2026-06", precision: .month).isValid)
    #expect(DocumentDate(value: "2024-02-29", precision: .day).isValid)
    #expect(!DocumentDate(value: "2026-02-29", precision: .day).isValid)
    #expect(!DocumentDate(value: "2026-06", precision: .day).isValid)
    #expect(!DocumentDate(value: "0000", precision: .year).isValid)
    #expect(MonetaryAmount(value: "42.75", currency: nil).isValid)
    #expect(!MonetaryAmount(value: "1,000.00", currency: "USD").isValid)
    #expect(!MonetaryAmount(value: "12.00", currency: "dollars").isValid)
}

@Test func filenameSanitizationPreservesExtensionAndUnicodeWithinByteLimit() {
    let name = FilenamePolicy.sanitize("../../Example: Utility/Statement\\2026\n", fileExtension: "pdf")
    #expect(name.hasSuffix(".pdf"))
    #expect(!name.contains("/") && !name.contains("\\") && !name.contains(":"))
    #expect(!name.hasPrefix("."))
    #expect(FilenamePolicy.sanitize("", fileExtension: "pdf") == "Untitled.pdf")
    #expect(FilenamePolicy.sanitize("An appropriate title.PDF", fileExtension: "pdf") == "An appropriate title.pdf")
    let long = FilenamePolicy.sanitize(String(repeating: "🗂", count: 100), fileExtension: "pdf")
    #expect(long.utf8.count <= 200)
}

@Test func collisionsRespectCaseUnicodeAndLongNames() {
    #expect(FilenamePolicy.collisionFree("Bill.pdf", existingNames: ["bill.pdf", "Bill (2).pdf"]) == "Bill (3).pdf")
    let long = FilenamePolicy.sanitize(String(repeating: "x", count: 200), fileExtension: "pdf")
    let second = FilenamePolicy.collisionFree(long, existingNames: [long])
    #expect(second != long && second.hasSuffix("(2).pdf") && second.utf8.count <= 200)
    #expect(FilenamePolicy.collisionFree("Café.pdf", existingNames: ["Cafe\u{301}.pdf"]) == "Café (2).pdf")
}

@Test func evidenceDistinguishesExactWhitespacePageMismatchAndParaphrase() {
    let pages = [SourceTextPage(number: 1, text: "Billing period:\nJune\u{00a0}2026"), SourceTextPage(number: 2, text: "Total due 42.75")]
    #expect(EvidenceValidator.validate(excerpt: "Total due 42.75", claimedPage: 2, pages: pages).match == .exact)
    let normalized = EvidenceValidator.validate(excerpt: "Billing period: June 2026", pages: pages)
    #expect(normalized.match == .whitespaceNormalized && normalized.matchingPages == [1])
    #expect(EvidenceValidator.validate(excerpt: "Total due 42.75", claimedPage: 1, pages: pages).match == .unverified)
    #expect(EvidenceValidator.validate(excerpt: "This bill is for June", pages: pages).match == .unverified)
    #expect(EvidenceValidator.validate(excerpt: "Fabricated merchant", pages: pages).match == .unverified)
    #expect(EvidenceValidator.validate(excerpt: nil, pages: pages).match == .missing)
    #expect(!EvidenceValidator.validate(excerpt: String(repeating: "a", count: 301), pages: pages).isSourceMatched)
}
