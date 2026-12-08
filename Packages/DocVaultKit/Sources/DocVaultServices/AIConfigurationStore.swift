import Foundation
import CryptoKit
import DocVaultCore

public enum AIInstructionIdentity {
    public static func snapshot(_ configuration: AIInstructionConfiguration, factory: AIFactoryInstructions) throws -> AIInstructionSnapshot {
        try configuration.validate(factory: factory)
        struct Effective: Encodable {
            let factory: String
            let composer = "protected-composer-v1"
            let schema = "factory-or-neutral-v1"
            let platformFlavor: String
            let customCapabilities: [String]
            let resolved: [String: String]
        }
        let flavor: String
        if #available(macOS 26.4, *) { flavor = "exact-tokenizer-detailed" } else { flavor = "conservative-compact" }
        let resolved = Dictionary(uniqueKeysWithValues: AIInstructionCapability.allCases.map { ($0.rawValue, configuration.customInstructions[$0.rawValue] ?? factory.text($0)) })
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(Effective(factory: factory.identity, platformFlavor: flavor, customCapabilities: configuration.customInstructions.keys.sorted(), resolved: resolved))
        let fingerprint = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return .init(configuration: configuration, factory: factory, fingerprint: fingerprint)
    }
    public static func factorySnapshot() throws -> AIInstructionSnapshot {
        let factory = try AIFactoryInstructions.load()
        return try snapshot(.init(factoryIdentity: factory.identity), factory: factory)
    }
}

/// User-local, outside libraries and Git. Immutable revision copies support provenance, not a history UI.
public actor AIConfigurationStore {
    public static let shared = AIConfigurationStore(root: userRoot())
    public nonisolated let root: URL
    private let validateCapacity: @Sendable (AIInstructionSnapshot) async throws -> Void
    private let fault: (@Sendable () throws -> Void)?
    public init(root: URL) {
        self.root = root; validateCapacity = { try await AIInstructionCapacity.validate($0) }; fault = nil
    }
    init(root: URL, validate: @escaping @Sendable (AIInstructionSnapshot) async throws -> Void, fault: (@Sendable () throws -> Void)? = nil) {
        self.root = root; validateCapacity = validate; self.fault = fault
    }
    private static func userRoot() -> URL {
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DocVault/Configuration", isDirectory: true)
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["DOCVAULT_UI_TEST_LIBRARY"], UUID(uuidString: id) != nil { url.appendPathComponent("UITestProfiles/" + id, isDirectory: true) }
        #endif
        return url
    }
    private func safe(_ name: String) throws -> URL {
        let fm = FileManager.default
        for url in [root, root.appendingPathComponent("revisions"), root.appendingPathComponent(name)] {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { throw AIConfigurationError.unsafePath }
        }
        if !fm.fileExists(atPath: root.path) { try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        return root.appendingPathComponent(name)
    }
    public func snapshot() throws -> AIInstructionSnapshot {
        let factory = try AIFactoryInstructions.load(), url = try safe("active.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return try AIInstructionIdentity.snapshot(.init(factoryIdentity: factory.identity), factory: factory) }
        do {
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let configuration = try decoder.decode(AIInstructionConfiguration.self, from: Data(contentsOf: url))
            let snapshot = try AIInstructionIdentity.snapshot(configuration, factory: factory)
            guard configuration.effectiveFingerprint == snapshot.provenance.effectiveFingerprint else { throw AIConfigurationError.invalidExisting }
            return snapshot
        } catch let error as AIConfigurationError { throw error }
        catch { throw AIConfigurationError.invalidExisting }
    }
    @discardableResult public func save(_ draft: AIInstructionConfiguration, expectedRevision: UUID, recoverInvalid: Bool = false) async throws -> AIInstructionSnapshot {
        let factory = try AIFactoryInstructions.load()
        try draft.validate(factory: factory)
        let activeURL = try safe("active.json")
        let originalBytes = try? Data(contentsOf: activeURL)
        let prior: AIInstructionSnapshot?
        do { prior = try snapshot() }
        catch { guard recoverInvalid else { throw error }; prior = nil }
        if let prior { guard prior.configuration.revisionID == expectedRevision else { throw AIConfigurationError.staleRevision } }
        var next = draft
        next.profileID = originalBytes == nil ? UUID() : (prior?.configuration.profileID ?? UUID())
        next.parentRevisionID = prior?.configuration.revisionID
        next.revisionID = UUID(); next.modifiedAt = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let effective = try AIInstructionIdentity.snapshot(next, factory: factory)
        try await validateCapacity(effective)
        // Recheck after asynchronous validation; no lost update from another Settings window.
        if let prior { guard try snapshot().configuration.revisionID == prior.configuration.revisionID else { throw AIConfigurationError.staleRevision } }
        if prior == nil { guard (try? Data(contentsOf: activeURL)) == originalBytes else { throw AIConfigurationError.staleRevision } }
        next.effectiveFingerprint = effective.provenance.effectiveFingerprint
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(next)
        let revisions = try safe("revisions")
        try FileManager.default.createDirectory(at: revisions, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Preserve each valid previous configuration even if it was written before revision archives existed.
        if let prior {
            let previousURL = try safe("revisions/" + prior.configuration.revisionID.uuidString + ".json")
            if !FileManager.default.fileExists(atPath: previousURL.path) {
                try encoder.encode(prior.configuration).write(to: previousURL, options: [.withoutOverwriting])
            }
        } else if FileManager.default.fileExists(atPath: activeURL.path) {
            let preserved = try safe("preserved-invalid-" + UUID().uuidString + ".json")
            try Data(contentsOf: activeURL).write(to: preserved, options: [.withoutOverwriting])
        }
        let archive = try safe("revisions/" + next.revisionID.uuidString + ".json")
        try data.write(to: archive, options: [.withoutOverwriting])
        try fault?()
        try data.write(to: activeURL, options: [.atomic])
        return try AIInstructionIdentity.snapshot(next, factory: factory)
    }
}
