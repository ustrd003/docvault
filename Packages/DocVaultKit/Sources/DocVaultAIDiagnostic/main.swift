import Foundation
import DocVaultServices

@main
struct DiagnosticCommand {
    static func main() async throws {
        let report = await AppleLocalAIProvider().runSyntheticDiagnostic()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
    }
}
