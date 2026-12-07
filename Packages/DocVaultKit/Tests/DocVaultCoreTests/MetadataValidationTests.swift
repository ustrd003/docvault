import Foundation
import Testing
@testable import DocVaultCore

private func validSuggestion() -> MetadataSuggestion {
    .init(filename: "Water Bill - June 2026.pdf", documentType: "Water Bill", billingPeriod: "2026-06",
          notebook: "Bills 2026", tags: ["Water", "Utilities"], summary: "Fictional June water bill.",
          billingPeriodEvidence: "Billing period: June 2026")
}

@Test func validFixturePasses() throws {
    let value = validSuggestion()
    #expect(SyntheticBill.evaluationIssues(value).isEmpty)
    let decoded = try JSONDecoder().decode(MetadataSuggestion.self, from: JSONEncoder().encode(value))
    #expect(decoded == value)
}

@Test(arguments: ["../bill.pdf", "/bill.pdf", "bad/name.pdf", "bad\\name.pdf", ".hidden.pdf", "bad:bill.pdf", "bill.pdf\n", "bill.txt", " bill.pdf"])
func unsafeFilenamesAreRejected(_ filename: String) {
    var value = validSuggestion(); value.filename = filename
    #expect(!value.validationIssues(source: SyntheticBill.text, allowedNotebooks: SyntheticBill.allowedNotebooks).isEmpty)
}

@Test func unknownNotebookAndBadPeriodAreRejected() {
    var value = validSuggestion(); value.notebook = "Invented"; value.billingPeriod = "2026-13"
    #expect(value.validationIssues(source: SyntheticBill.text, allowedNotebooks: SyntheticBill.allowedNotebooks).count == 2)
}

@Test func evidenceMustBePresentAndGrounded() {
    var value = validSuggestion(); value.billingPeriodEvidence = "Invented quotation"
    #expect(!SyntheticBill.evaluationIssues(value).isEmpty)
    value.billingPeriodEvidence = nil
    #expect(!SyntheticBill.evaluationIssues(value).isEmpty)
    value.billingPeriod = nil
    #expect(value.validationIssues(source: SyntheticBill.text, allowedNotebooks: SyntheticBill.allowedNotebooks).isEmpty)
    #expect(!SyntheticBill.evaluationIssues(value).isEmpty) // Fixture explicitly has a month.
}

@Test func statementMonthCannotReplaceBillingMonth() {
    var value = validSuggestion(); value.billingPeriod = "2026-07"; value.billingPeriodEvidence = "Statement date: July 2, 2026"
    #expect(SyntheticBill.evaluationIssues(value).count >= 2)
}

@Test func excessiveAndEmptyFieldsAreRejected() {
    var value = validSuggestion(); value.tags = Array(repeating: "", count: 13)
    value.summary = ""; value.documentType = " "
    #expect(value.validationIssues(source: SyntheticBill.text, allowedNotebooks: SyntheticBill.allowedNotebooks).count == 3)
}

@Test func explicitServiceRangeSupportsBillingMonth() {
    var value = validSuggestion()
    value.billingPeriodEvidence = "Service period: June 1, 2026 through June 30, 2026"
    #expect(SyntheticBill.evaluationIssues(value).isEmpty)
}
