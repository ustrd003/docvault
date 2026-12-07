import Foundation
import Testing
@testable import DocVaultCore

private let mowerPages: [SourceTextPage] = [.init(number: 1,text: "Order Summary\nMerchant: Example Outdoor Supply\nProduct: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026")]
@Test func purchaseNameNeedsSubjectAndDistinguishingDateWithoutATemplate() {
    let bad = FilenameQuality.assess("Order Summary 2026.pdf",pages: mowerPages)
    #expect(bad.issues.contains(.genericHeading)); #expect(bad.issues.contains(.missingSubject)); #expect(bad.issues.contains(.missingPeriod))
    for name in ["MeadowBot M240 Mower Receipt May 2026.pdf","May 2026 MeadowBot M240 Robot Mower Purchase.pdf"] {
        #expect(FilenameQuality.assess(name,pages: mowerPages).issues.isEmpty)
    }
}
@Test func billingPeriodMustNotBecomeStatementOrDueDate() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Issuer: Brightstream Energy\nService: Electricity\nBilling period: November 2026\nStatement date: January 2, 2027\nDue date: January 20, 2027")]
    #expect(FilenameQuality.assess("Brightstream Invoice Summary.pdf",pages: pages).issues.contains(.missingSubject))
    #expect(FilenameQuality.assess("Brightstream Electric Bill January 2027.pdf",pages: pages).issues.contains(.wrongDateRole))
    #expect(FilenameQuality.assess("Brightstream Electric Bill November 2026.pdf",pages: pages).issues.isEmpty)
}
@Test func crossMonthAndTaxDatesRetainTheirRoles() {
    let range: [SourceTextPage] = [.init(number: 1,text: "Service: Water\nBilling period: June 15, 2026 to July 14, 2026\nStatement date: August 2, 2026")]
    #expect(FilenameQuality.assess("Water Bill June to July 2026.pdf",pages: range).issues.isEmpty)
    #expect(FilenameQuality.assess("Water Bill June 2026.pdf",pages: range).issues.contains(.missingPeriod))
    let tax: [SourceTextPage] = [.init(number: 1,text: "Subject: W-2 Wage and Tax Statement\nTax year: 2025\nIssued: January 20, 2026")]
    #expect(FilenameQuality.assess("W-2 Tax Statement 2025.pdf",pages: tax).issues.isEmpty)
    #expect(FilenameQuality.assess("W-2 Tax Statement 2026.pdf",pages: tax).issues.contains(.wrongDateRole))
}
@Test func manualNeedsModelButDoesNotNeedAPublicationDate() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Owners Manual\nManufacturer: MeadowBot\nProduct: MeadowBot M240 Robot Mower\nModel: M240\nPublication date: April 2024")]
    #expect(FilenameQuality.assess("MeadowBot M240 Robot Mower Manual.pdf",pages: pages).issues.isEmpty)
    #expect(FilenameQuality.assess("MeadowBot Robot Mower Manual.pdf",pages: pages).issues.contains(.missingSubject))
}
@Test func missingAndConflictingDatesCannotBeFilledFromTheClock() {
    let undated: [SourceTextPage] = [.init(number: 1,text: "Subject: Community Garden Guidelines\nNo date is stated.")]
    #expect(FilenameQuality.assess("Community Garden Guidelines.pdf",pages: undated).isGrounded)
    #expect(!FilenameQuality.assess("Community Garden Guidelines December 2026.pdf",pages: undated).isGrounded)
    let conflicts: [SourceTextPage] = [.init(number: 1,text: "Product: MeadowBot M240 Robot Mower\nPurchase date: May 14, 2026\nPurchase date: June 14, 2026")]
    #expect(FilenameQuality.assess("MeadowBot M240 Mower Purchase May 2026.pdf",pages: conflicts).issues.contains(.conflictingDate))
    #expect(FilenameQuality.assess("MeadowBot M240 Mower Purchase.pdf",pages: conflicts).isGrounded)
}
@Test func identifiersUnsupportedModelsAndRedundancyRemainVisible() {
    let pages = mowerPages + [.init(number: 2,text: "Account number: PRIVATE-DEMO-321")]
    #expect(!FilenameQuality.assess("MeadowBot X999 Mower May 2026.pdf",pages: pages).isGrounded)
    #expect(FilenameQuality.assess("MeadowBot M240 Mower PRIVATE-DEMO-321.pdf",pages: pages).issues.contains(.sensitiveIdentifier))
    #expect(FilenameQuality.assess("MeadowBot M240 Mower Mower May 2026.pdf",pages: pages).issues.contains(.redundantWording))
    #expect(FilenameQuality.readableAIProposal("MeadowBot_M240_May_2026.PDF") == "MeadowBot M240 May 2026.pdf")
    #expect(FilenamePolicy.sanitize("Human_chosen_name.pdf",fileExtension: "pdf") == "Human_chosen_name.pdf")
}
@Test func unrelatedItemsPreferAMerchantTransactionDescription() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Merchant: Example Market\nItem: Apples\nItem: Notebook\nPurchase date: March 8, 2026")]
    #expect(FilenameQuality.assess("Example Market Shopping Receipt March 2026.pdf",pages: pages).issues.isEmpty)
    #expect(FilenameQuality.assess("Apples Receipt March 2026.pdf",pages: pages).issues.contains(.missingSubject))
}

@Test func dateRangesDoNotCrossPairMonthsAcrossDifferentYears() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Subject: Home insurance\nCoverage period: June 2026 to May 2027")]
    #expect(FilenameQuality.assess("Home Insurance June 2026 to May 2027.pdf",pages: pages).issues.isEmpty)
    #expect(FilenameQuality.assess("Home Insurance June 2027 to May 2026.pdf",pages: pages).issues.contains(.wrongDateRole))
    let numeric: [SourceTextPage] = [.init(number: 1,text: "Product: Mower\nPurchase date: 05/14/2026")]
    #expect(FilenameQuality.assess("Mower Purchase May 2026.pdf",pages: numeric).issues.isEmpty)
}
@Test func consolidationCanPreferASpecificLaterChunkWithoutANameTemplate() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Fictional order summary"), .init(number: 2,text: "Product: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026")]
    var chunks = pages.enumerated().map { AnalysisChunk(index: $0.offset,slices: [.init(page: $0.element.number,start: 0,count: $0.element.text.count)],promptTokens: 100) }
    for i in chunks.indices { chunks[i].status = .completed }
    chunks[0].result = .init(identified: true,filename: "Order Summary 2026.pdf",summary: "An order.")
    chunks[1].result = .init(identified: true,filename: "MeadowBot M240 Mower Purchase May 2026.pdf",summary: "A mower.")
    var run = AnalysisRun(documentID: UUID(),mode: .deep,sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text",policyVersion: "test",provider: "test",budget: .init(),extraction: .init(pages: pages),selectedPages: [1,2],chunks: chunks)
    AnalysisConsolidation.consolidate(&run,pages: pages)
    #expect(run.filing?.filename == chunks[1].result?.filename)
}

@Test func singleExplicitBillingMonthStillProducesPortableMetadata() {
    for (raw,source) in [("November 2026","Billing period: November 2026"),("2026-11","Billing period: November 2026"),("2026-11","Billing period\nNovember 2026")] {
        let page = SourceTextPage(number: 1,text: "Service: Electricity\n" + source)
        var chunk = AnalysisChunk(index: 0,slices: [.init(page: 1,start: 0,count: page.text.count)],promptTokens: 100)
        chunk.status = .completed
        chunk.result = .init(identified: true,filename: "Electric Bill November 2026.pdf",summary: "Fictional bill.",findings: [.init(field: "billingPeriod",value: raw,page: 1,excerpt: "November 2026")])
        var run = AnalysisRun(documentID: UUID(),mode: .quick,sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text",policyVersion: "test",provider: "test",budget: .init(),extraction: .init(pages: [page]),selectedPages: [1],chunks: [chunk])
        AnalysisConsolidation.consolidate(&run,pages: [page])
        #expect(run.filing?.billingPeriod == "2026-11")
    }
}

@Test func monthNamesMustBeWholeWordsAndSpecificWorkMustRemainInTheName() {
    let legal: [SourceTextPage] = [.init(number: 1,text: "Subject: Garden Maintenance Agreement\nEffective date: April 1, 2026")]
    #expect(!FilenameQuality.assess("Garden Maintenance Agreement 2026.pdf",pages: legal).issues.contains(.wrongDateRole))
    let service: [SourceTextPage] = [.init(number: 1,text: "Service Invoice\nVehicle: Trailway Rover\nService: Oil change\nService date: November 8, 2026")]
    #expect(FilenameQuality.assess("Trailway Rover Service Invoice November 2026.pdf",pages: service).issues.contains(.missingSubject))
    #expect(FilenameQuality.assess("Trailway Rover Oil Change November 2026.pdf",pages: service).issues.isEmpty)
    let travel: [SourceTextPage] = [.init(number: 1,text: "Subject: Train journey to Sample City\nTravel date: August 12, 2026")]
    #expect(FilenameQuality.assess("Train Journey August 2026.pdf",pages: travel).issues.contains(.missingSubject))
}
@Test func sourcePointDateDoesNotEstablishABillingPeriod() {
    let page = SourceTextPage(number: 1,text: "Service: Oil change\nService date: November 8, 2026")
    var chunk = AnalysisChunk(index: 0,slices: [.init(page: 1,start: 0,count: page.text.count)],promptTokens: 100)
    chunk.status = .completed
    chunk.result = .init(identified: true,filename: "Oil Change November 2026.pdf",summary: "A service.",findings: [.init(field: "billingPeriod",value: "2026-11",page: 1,excerpt: "Service date: November 8, 2026")])
    var run = AnalysisRun(documentID: UUID(),mode: .quick,sourceSHA256: "source",extractionArtifact: "text",extractionSHA256: "text",policyVersion: "test",provider: "test",budget: .init(),extraction: .init(pages: [page]),selectedPages: [1],chunks: [chunk])
    AnalysisConsolidation.consolidate(&run,pages: [page])
    #expect(run.filing?.billingPeriod == nil)
}

@Test func disputedDateCanBeOmittedWithoutConstructingATemplateOrInventingFacts() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Product: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026\nPurchase date: June 14, 2026")]
    #expect(FilenameQuality.omittingDisputedDate("MeadowBot M240 Mower Purchase - May 14, 2026.pdf",pages: pages) == "MeadowBot M240 Mower Purchase.pdf")
    #expect(FilenameQuality.omittingDisputedDate("Purchase of MeadowBot M240 Mower - 2026-05.pdf",pages: pages) == "Purchase of MeadowBot M240 Mower.pdf")
    #expect(FilenameQuality.omittingDisputedDate("MeadowBot X999 Mower Purchase May 2026.pdf",pages: pages) == nil)
    #expect(FilenameQuality.omittingDisputedDate("MeadowBot M240 Mower Purchase.pdf",pages: pages) == nil)
}

@Test func explicitDocumentDateCanDistinguishAnInvoiceWhenNoPeriodIsKnown() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Electricity Invoice\nIssuer: Brightstream Energy\nService: Electricity\nInvoice date: November 4, 2026\nNo billing period is stated.")]
    #expect(FilenameQuality.assess("Brightstream Electricity Invoice Issued November 4, 2026.pdf",pages: pages).issues.isEmpty)
    #expect(FilenameQuality.assess("Brightstream Electricity Invoice.pdf",pages: pages).issues.contains(.missingPeriod))
}

@Test func splitOCRPeriodLabelMustNotBeOverruledByTheStatementDate() {
    let pages: [SourceTextPage] = [.init(number: 1,text: "Electricity Bill\nService: Electricity\nBilling period\nJune 2026\nStatement date: July 2, 2026",method: .ocr)]
    #expect(FilenameQuality.hasApplicablePeriodReference(pages))
    #expect(FilenameQuality.assess("Electric Bill June 2026.pdf",pages: pages).isGrounded)
    #expect(!FilenameQuality.assess("Electric Bill June 2026.pdf",pages: pages).issues.contains(.wrongDateRole))
}
