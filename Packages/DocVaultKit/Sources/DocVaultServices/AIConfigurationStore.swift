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

/// User-local, outside libraries and Git. Immutable revisions support provenance and explicit restoration.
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
        return try await publish(draft, expectedRevision: expectedRevision, recoverInvalid: recoverInvalid)
    }
    private func publish(_ draft: AIInstructionConfiguration, expectedRevision: UUID, recoverInvalid: Bool = false, history: [AIInstructionConfiguration] = []) async throws -> AIInstructionSnapshot {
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
        for revision in history { try await validateCapacity(AIInstructionIdentity.snapshot(revision, factory: factory)) }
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
        for var historical in history {
            historical.profileID = next.profileID
            historical.effectiveFingerprint = try AIInstructionIdentity.snapshot(historical, factory: factory).provenance.effectiveFingerprint
            let historicalURL = try safe("revisions/" + historical.revisionID.uuidString + ".json")
            try encoder.encode(historical).write(to: historicalURL, options: [.withoutOverwriting])
        }
        let archive = try safe("revisions/" + next.revisionID.uuidString + ".json")
        try data.write(to: archive, options: [.withoutOverwriting])
        try fault?()
        try data.write(to: activeURL, options: [.atomic])
        return try AIInstructionIdentity.snapshot(next, factory: factory)
    }
}


public struct AIConfigurationHistory: Sendable {
    public let active: AIInstructionSnapshot
    public let revisions: [AIInstructionSnapshot]
    public let warnings: [String]
    public func changedCategories(_ revision: AIInstructionSnapshot) -> [AIInstructionCapability] {
        let parent = revisions.first { $0.configuration.revisionID == revision.configuration.parentRevisionID }
        return AIInstructionCapability.allCases.filter {
            revision.configuration.customInstructions[$0.rawValue] != parent?.configuration.customInstructions[$0.rawValue]
        }
    }
}

public struct AIConfigurationImportPreview: Sendable {
    public let active: AIInstructionConfiguration
    public let history: [AIInstructionConfiguration]
}

public enum AIConfigurationTransferError: Error, LocalizedError {
    case malformed, tooLarge, unreadableHistory
    public var errorDescription: String? {
        switch self {
        case .unreadableHistory: "Some archived revisions cannot be read. Export the active configuration without history instead."
        case .malformed: "This is not a compatible DocVault instruction configuration. Nothing was installed."
        case .tooLarge: "Configuration transfer exceeds 16 MB or 256 revisions. Export the active configuration without history instead."
        }
    }
}

private struct AIConfigurationTransfer: Codable {
    var format = "DocVaultAIInstructions"
    var schemaVersion = 1
    var exportedAt: Date
    var active: AIInstructionConfiguration
    var history: [AIInstructionConfiguration]?
}

extension AIConfigurationStore {
    public func history() throws -> AIConfigurationHistory {
        let active = try snapshot(), directory = try safe("revisions")
        var revisions: [UUID: AIInstructionSnapshot] = [active.configuration.revisionID: active]
        var warnings: [String] = []
        if FileManager.default.fileExists(atPath: directory.path) {
            for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) where url.pathExtension == "json" {
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
                do {
                    let path = try safe("revisions/" + url.lastPathComponent)
                    let data = try boundedData(path, maximum: 262_144)
                    let revision = try configurationDecoder().decode(AIInstructionConfiguration.self, from: data)
                    guard revision.revisionID == id else { throw AIConfigurationTransferError.malformed }
                    let resolved = try AIInstructionIdentity.snapshot(revision, factory: active.factory)
                    if let hash = revision.effectiveFingerprint, hash != resolved.provenance.effectiveFingerprint { throw AIConfigurationError.invalidExisting }
                    // active.json remains authoritative if an archive copy differs.
                    if id != active.configuration.revisionID { revisions[id] = resolved }
                } catch { warnings.append("An unreadable or incompatible revision was preserved and omitted from this list.") }
            }
        }
        return .init(active: active, revisions: revisions.values.sorted {
            if $0.configuration.modifiedAt == $1.configuration.modifiedAt { return $0.configuration.revisionID.uuidString < $1.configuration.revisionID.uuidString }
            return $0.configuration.modifiedAt > $1.configuration.modifiedAt
        }, warnings: warnings)
    }
    public func restoreRevision(_ id: UUID, expectedRevision: UUID) async throws -> AIInstructionSnapshot {
        let record = try history()
        guard let selected = record.revisions.first(where: { $0.configuration.revisionID == id }) else { throw AIConfigurationTransferError.malformed }
        // Copy advisory text only. Never adopt a selected record's identities or paths as authority.
        let draft = AIInstructionConfiguration(factoryIdentity: selected.factory.identity, customInstructions: selected.configuration.customInstructions)
        return try await save(draft, expectedRevision: expectedRevision)
    }
    public func exportConfiguration(includeHistory: Bool) throws -> Data {
        let active: AIInstructionSnapshot
        let revisions: [AIInstructionConfiguration]?
        if includeHistory {
            let record = try history()
            guard record.warnings.isEmpty else { throw AIConfigurationTransferError.unreadableHistory }
            active = record.active
            revisions = record.revisions.filter { $0.configuration.revisionID != active.configuration.revisionID }.map(\.configuration)
        } else { active = try snapshot(); revisions = nil }
        guard (revisions?.count ?? 0) <= 256 else { throw AIConfigurationTransferError.tooLarge }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(AIConfigurationTransfer(exportedAt: Date(), active: active.configuration, history: revisions))
        guard data.count <= 16 * 1024 * 1024 else { throw AIConfigurationTransferError.tooLarge }
        return data
    }
    public func previewImport(_ data: Data) async throws -> AIConfigurationImportPreview {
        guard data.count <= 16 * 1024 * 1024 else { throw AIConfigurationTransferError.tooLarge }
        let decoder = configurationDecoder(), factory = try AIFactoryInstructions.load()
        let active: AIInstructionConfiguration, history: [AIInstructionConfiguration]
        do {
            struct Header: Decodable { let format: String? }
            let header = try decoder.decode(Header.self, from: data)
            if let format = header.format {
                let transfer = try decoder.decode(AIConfigurationTransfer.self, from: data)
                guard format == "DocVaultAIInstructions", transfer.schemaVersion == 1 else { throw AIConfigurationTransferError.malformed }
                active = transfer.active; history = transfer.history ?? []
            } else { active = try decoder.decode(AIInstructionConfiguration.self, from: data); history = [] }
            guard history.count <= 256 else { throw AIConfigurationTransferError.tooLarge }
            // Validate all included revisions before showing an install confirmation. Supplied hashes are not trusted across OS prompt flavors.
            for revision in [active] + history {
                try revision.validate(factory: factory)
                try await validateCapacity(AIInstructionIdentity.snapshot(revision, factory: factory))
            }
        } catch let error as AIConfigurationError { throw error }
        catch let error as AIConfigurationTransferError { throw error }
        catch { throw AIConfigurationTransferError.malformed }
        return .init(active: active, history: history)
    }
    public func installImport(_ preview: AIConfigurationImportPreview, expectedRevision: UUID) async throws -> AIInstructionSnapshot {
        let factory = try AIFactoryInstructions.load()
        // Reassign every imported identifier, including ancestry. No imported ID is used as a path.
        let identifiers = Dictionary(preview.history.map { ($0.revisionID, UUID()) }, uniquingKeysWith: { first, _ in first })
        let history = preview.history.map { source -> AIInstructionConfiguration in
            var local = AIInstructionConfiguration(factoryIdentity: source.factoryIdentity, revisionID: UUID(), modifiedAt: source.modifiedAt, customInstructions: source.customInstructions)
            local.revisionID = identifiers[source.revisionID]!
            local.parentRevisionID = source.parentRevisionID.flatMap { identifiers[$0] }
            return local
        }
        guard Set(history.map(\.revisionID)).count == history.count else { throw AIConfigurationTransferError.malformed }
        let draft = AIInstructionConfiguration(factoryIdentity: factory.identity, customInstructions: preview.active.customInstructions)
        // Factory compatibility is checked again, rather than replacing a supplied incompatible factory identity.
        try preview.active.validate(factory: factory)
        return try await publish(draft, expectedRevision: expectedRevision, history: history)
    }
    private func configurationDecoder() -> JSONDecoder { let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return decoder }
    private func boundedData(_ url: URL, maximum: Int) throws -> Data {
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attributes.isRegularFile == true, let size = attributes.fileSize, size <= maximum else { throw AIConfigurationTransferError.tooLarge }
        let data = try Data(contentsOf: url)
        guard data.count <= maximum else { throw AIConfigurationTransferError.tooLarge }
        return data
    }
}
