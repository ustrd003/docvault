import Foundation
import DocVaultCore

public struct InboxProcessor: Sendable {
    public let store: LocalLibraryStore
    public let provider: any LocalAIProvider
    public init(store: LocalLibraryStore, provider: any LocalAIProvider = AppleLocalAIProvider()) {
        self.store = store; self.provider = provider
    }

    public func process(_ id: UUID) async throws {
        var token = try await store.beginProcessing(id)
        do {
            let url = try await store.documentURL(id)
            let text = try await PDFTextExtractor.extract(from: url)
            token = try await store.saveExtraction(id, extraction: text, token: token)
            guard text.pagesWithoutText.isEmpty else {
                try await store.failProcessing(id, code: "ocr-required", token: token)
                return
            }
            let report = await provider.analyze(.init(text: text.text, allowedNotebooks: DemoNotebooks.choices.map(\.name)))
            try await store.finishProcessing(id, report: report, token: token)
        } catch {
            try? await store.failProcessing(id, code: "processing-failed", token: token)
            throw error
        }
    }
}
