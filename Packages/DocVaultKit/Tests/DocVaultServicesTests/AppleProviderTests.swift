import Foundation
import FoundationModels
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func readinessReasonsAreActionable() {
    #expect(AppleLocalAIProvider.describe(.available).isAvailable)
    for reason: SystemLanguageModel.Availability.UnavailableReason in [.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady] {
        let value = AppleLocalAIProvider.describe(.unavailable(reason))
        #expect(!value.isAvailable)
        #expect(!value.message.isEmpty)
    }
}

@Test func sourceFixtureMatchesCompiledSample() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let fixture = try String(contentsOf: root.appendingPathComponent("TestFixtures/Synthetic/water-bill.txt"), encoding: .utf8)
    #expect(fixture.trimmingCharacters(in: .whitespacesAndNewlines) == SyntheticBill.text)
}
