import Foundation
import DocVaultCore
import DocVaultServices

/// Developer-only synthetic regression experiment. Never opens a library or personal configuration.
enum InstructionEvaluation {
    struct Observation: Codable {
        let fixture: String
        let configuration: String
        let seconds: Double
        let requests: Int
        let status: String
        let filename: String?
        let summary: String?
        let notebook: String?
        let warnings: [String]
        let fingerprint: String
    }
    static func run(output: URL) async throws {
        let fixtures: [(String, String)] = [
            ("Navimow receipt", "FICTIONAL TEST ONLY. Garden Example Store. Receipt dated 2026-06-04. Purchased Segway Navimow i110N robotic lawn mower for USD 1299.00. Transaction complete."),
            ("Rhythm bill", "FICTIONAL TEST ONLY. Rhythm Electricity. Recurring electricity bill. Billing period: November 2026. Service period November 1 through November 30, 2026. Statement date December 2, 2026. Amount due USD 87.45. Due December 20, 2026."),
            ("Bank statement", "FICTIONAL TEST ONLY. Sample Valley Bank. Checking account statement for October 2026. Opening balance USD 400.00. Closing balance USD 520.00. No account number supplied."),
            ("Insurance policy", "FICTIONAL TEST ONLY. Example Mutual. Home insurance policy. Coverage January 1 through December 31, 2027. Annual premium USD 800.00. This is a policy document, not a payment receipt."),
            ("Owner manual", "FICTIONAL TEST ONLY. Segway Navimow i110N robotic mower owner's manual. Setup: place charging station on level ground, install antenna, charge mower, then follow pairing instructions. Cleaning: switch off before cleaning. No publication date supplied.")
        ]
        let base = try AIInstructionIdentity.factorySnapshot()
        var configuration = base.configuration
        configuration.customInstructions["filename.generation"] = "Choose a concise sentence-case descriptive PDF filename using the source product/model or service and stated date if useful. No mandatory template."
        configuration.customInstructions["summary"] = "Begin the factual summary with 'Overview:'. Use one short sentence."
        let custom = try AIInstructionIdentity.snapshot(configuration, factory: base.factory)
        let notebooks = [NotebookChoice(id: UUID(), name: "Bills"), NotebookChoice(id: UUID(), name: "Receipts"), NotebookChoice(id: UUID(), name: "Reference")]
        try await AIInstructionCapacity.validate(custom, notebooks: notebooks)
        var observations: [Observation] = []
        for (name, text) in fixtures {
            for (label, snapshot) in [("factory", base), ("custom", custom)] {
                let start = Date()
                let run = try await LongDocumentAnalyzer().analyze(extraction: .init(pages: [.init(number: 1, text: text)]), documentID: UUID(), sourceSHA256: "synthetic", extractionArtifact: "in-memory fictional text", extractionSHA256: "synthetic", notebooks: notebooks, instructions: snapshot)
                observations.append(.init(fixture: name, configuration: label, seconds: Date().timeIntervalSince(start), requests: run.requestCount, status: run.status.rawValue, filename: run.filing?.filename, summary: run.filing?.summary, notebook: run.filing?.notebookID?.uuidString, warnings: run.warnings, fingerprint: snapshot.provenance.effectiveFingerprint))
                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(observations).write(to: output, options: .atomic)
                print("\(name) / \(label): \(run.requestCount) requests, \(String(format: "%.2f", Date().timeIntervalSince(start))) seconds", terminator: "\n")
            }
        }
    }
}
