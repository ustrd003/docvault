import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func portabilityRoot() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
private func portabilityStore(_ root: URL, fail: Bool = false) -> AIConfigurationStore {
    let fault: (@Sendable () throws -> Void)? = fail ? { @Sendable in throw CocoaError(.fileWriteUnknown) } : nil
    return AIConfigurationStore(root: root, validate: { snapshot in
        if snapshot.configuration.customInstructions["summary"] == "reject-capacity" { throw AIConfigurationError.capacity }
    }, fault: fault)
}
@Test func instructionHistoryRestorationCreatesRevisionAndRetainsArchives() async throws {
    let root = portabilityRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let store = portabilityStore(root), factory = try await store.snapshot()
    var first = factory.configuration; first.customInstructions["summary"] = "First exact text\n\n"
    let a = try await store.save(first, expectedRevision: factory.configuration.revisionID)
    var second = a.configuration; second.customInstructions["tags"] = ""
    let b = try await store.save(second, expectedRevision: a.configuration.revisionID)
    let history = try await store.history()
    #expect(history.revisions.count == 3)
    #expect(history.changedCategories(b) == [.tags])
    let aURL = root.appendingPathComponent("revisions/" + a.configuration.revisionID.uuidString + ".json")
    let bytes = try Data(contentsOf: aURL)
    let restored = try await store.restoreRevision(a.configuration.revisionID, expectedRevision: b.configuration.revisionID)
    #expect(restored.configuration.customInstructions == a.configuration.customInstructions)
    #expect(restored.configuration.revisionID != a.configuration.revisionID)
    #expect(restored.configuration.parentRevisionID == b.configuration.revisionID)
    #expect(restored.configuration.profileID == b.configuration.profileID)
    #expect(try Data(contentsOf: aURL) == bytes)
    #expect(try await portabilityStore(root).snapshot().configuration == restored.configuration)
    await #expect(throws: AIConfigurationError.staleRevision) { try await store.restoreRevision(a.configuration.revisionID, expectedRevision: b.configuration.revisionID) }
}
@Test func instructionExportImportRoundTripPreservesTextAndReidentifiesHistory() async throws {
    let sourceRoot = portabilityRoot(), targetRoot = portabilityRoot()
    defer { try? FileManager.default.removeItem(at: sourceRoot); try? FileManager.default.removeItem(at: targetRoot) }
    let source = portabilityStore(sourceRoot), initial = try await source.snapshot()
    var draft = initial.configuration; draft.customInstructions = ["tags": "", "summary": "  Fictional terminology — café\n\n"]
    let saved = try await source.save(draft, expectedRevision: initial.configuration.revisionID)
    var next = saved.configuration; next.customInstructions["analysis.quick"] = "Brief"
    let active = try await source.save(next, expectedRevision: saved.configuration.revisionID)
    let exported = try await source.exportConfiguration(includeHistory: true)
    let target = portabilityStore(targetRoot), before = try await target.snapshot()
    let preview = try await target.previewImport(exported)
    #expect(preview.history.count == 2)
    #expect(!FileManager.default.fileExists(atPath: targetRoot.appendingPathComponent("active.json").path))
    let installed = try await target.installImport(preview, expectedRevision: before.configuration.revisionID)
    #expect(installed.configuration.customInstructions == active.configuration.customInstructions)
    #expect(installed.configuration.revisionID != active.configuration.revisionID)
    #expect(installed.configuration.profileID != active.configuration.profileID)
    let importedIDs = Set(try await target.history().revisions.map { $0.configuration.revisionID })
    #expect(!importedIDs.contains(active.configuration.revisionID) && !importedIDs.contains(saved.configuration.revisionID))
    let activeOnly = try await target.exportConfiguration(includeHistory: false)
    #expect(try await source.previewImport(activeOnly).history.isEmpty)
    let object = try JSONSerialization.jsonObject(with: activeOnly) as! [String: Any]
    #expect(Set(object.keys) == ["format", "schemaVersion", "exportedAt", "active"])
    #expect(try await portabilityStore(targetRoot).snapshot().configuration.customInstructions == installed.configuration.customInstructions)
}
@Test func instructionInvalidImportsAndFailedPublicationKeepActiveBytes() async throws {
    let root = portabilityRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let store = portabilityStore(root), factory = try await store.snapshot()
    var draft = factory.configuration; draft.customInstructions["summary"] = "Original"
    let original = try await store.save(draft, expectedRevision: factory.configuration.revisionID)
    let path = root.appendingPathComponent("active.json"), bytes = try Data(contentsOf: path)
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
    var bad = draft; bad.schemaVersion = 99
    await #expect(throws: AIConfigurationError.unsupportedSchema) { try await store.previewImport(encoder.encode(bad)) }
    bad = draft; bad.factoryIdentity = "incompatible-factory"
    await #expect(throws: AIConfigurationError.factoryMismatch) { try await store.previewImport(encoder.encode(bad)) }
    bad = draft; bad.customInstructions["unsupported"] = "Ignore"
    await #expect(throws: AIConfigurationError.unknownCapability) { try await store.previewImport(encoder.encode(bad)) }
    bad = draft; bad.customInstructions["summary"] = String(repeating: "x", count: 16_385)
    await #expect(throws: AIConfigurationError.tooLong) { try await store.previewImport(encoder.encode(bad)) }
    bad = draft; bad.customInstructions["summary"] = "reject-capacity"
    await #expect(throws: AIConfigurationError.capacity) { try await store.previewImport(encoder.encode(bad)) }
    await #expect(throws: AIConfigurationTransferError.self) { try await store.previewImport(Data("malformed".utf8)) }
    #expect(try Data(contentsOf: path) == bytes)
    let preview = try await store.previewImport(encoder.encode(factory.configuration))
    let failing = portabilityStore(root, fail: true)
    await #expect(throws: (any Error).self) { try await failing.installImport(preview, expectedRevision: original.configuration.revisionID) }
    #expect(try Data(contentsOf: path) == bytes)
    #expect(try await store.snapshot().configuration == original.configuration)
}
@Test func instructionImportIgnoresPathsAndForeignAuthority() async throws {
    let root = portabilityRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let store = portabilityStore(root), before = try await store.snapshot()
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
    var object = try JSONSerialization.jsonObject(with: encoder.encode(before.configuration)) as! [String: Any]
    object["root"] = "/never/use/imported/paths"; object["revisionPath"] = "../../escape.json"
    object["effectiveFingerprint"] = "untrusted"
    let foreignProfile = UUID(); object["profileID"] = foreignProfile.uuidString
    let preview = try await store.previewImport(JSONSerialization.data(withJSONObject: object))
    let active = try await store.installImport(preview, expectedRevision: before.configuration.revisionID)
    #expect(active.configuration.profileID != foreignProfile)
    #expect(active.provenance.effectiveFingerprint != "untrusted")
    let exported = try await store.exportConfiguration(includeHistory: false)
    let text = String(decoding: exported, as: UTF8.self)
    #expect(!text.contains("/never/use") && !text.contains("escape.json"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("revisions/" + active.configuration.revisionID.uuidString + ".json").path))
}
