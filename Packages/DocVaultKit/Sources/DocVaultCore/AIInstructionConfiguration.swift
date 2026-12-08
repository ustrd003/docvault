import Foundation

public enum AIInstructionCapability: String, CaseIterable, Codable, Identifiable, Sendable {
    case filenameGeneration = "filename.generation", filenameRefinement = "filename.refinement"
    case notebookClassification = "notebook.classification", tags, summary, metadata
    case quick = "analysis.quick", deep = "analysis.deep"
    public var id: String { rawValue }
}

public struct AIFactoryCapability: Codable, Equatable, Sendable {
    public let title: String
    public let description: String
    public let instructions: String
}
public struct AIFactoryInstructions: Codable, Sendable {
    public let schemaVersion: Int
    public let identity: String
    public let capabilities: [String: AIFactoryCapability]
    public let compactFilenameInstructions: String
    public static func load() throws -> Self {
        guard let url = Bundle.module.url(forResource: "AIFactoryInstructions", withExtension: "json") else { throw AIConfigurationError.factoryUnavailable }
        let value = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard value.schemaVersion == 1, AIInstructionCapability.allCases.allSatisfy({ value.capabilities[$0.rawValue] != nil }) else { throw AIConfigurationError.factoryUnavailable }
        return value
    }
    public func text(_ capability: AIInstructionCapability) -> String {
        if capability == .filenameGeneration {
            if #unavailable(macOS 26.4) { return compactFilenameInstructions }
        }
        return capabilities[capability.rawValue]?.instructions ?? ""
    }
}

public struct AIInstructionConfiguration: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var profileID: UUID
    public var revisionID: UUID
    public var parentRevisionID: UUID?
    public var modifiedAt: Date
    public var factoryIdentity: String
    public var effectiveFingerprint: String?
    /// Missing means factory. An empty string deliberately omits that capability's advisory text.
    public var customInstructions: [String: String]
    public init(factoryIdentity: String, profileID: UUID = UUID(uuidString: "A1F00000-0000-4000-8000-000000000001")!, revisionID: UUID = UUID(uuidString: "A1F00000-0000-4000-8000-000000000002")!, modifiedAt: Date = Date(timeIntervalSince1970: 0), customInstructions: [String: String] = [:]) {
        self.factoryIdentity = factoryIdentity; self.profileID = profileID; self.revisionID = revisionID; self.modifiedAt = modifiedAt; self.customInstructions = customInstructions
    }
    public func validate(factory: AIFactoryInstructions) throws {
        guard schemaVersion == 1 else { throw AIConfigurationError.unsupportedSchema }
        guard factoryIdentity == factory.identity else { throw AIConfigurationError.factoryMismatch }
        guard customInstructions.keys.allSatisfy({ AIInstructionCapability(rawValue: $0) != nil }) else { throw AIConfigurationError.unknownCapability }
        guard customInstructions.values.allSatisfy({ $0.utf8.count <= 16_384 && !$0.contains("\0") }), customInstructions.values.reduce(0, { $0 + $1.utf8.count }) <= 32_768 else { throw AIConfigurationError.tooLong }
    }
}

public struct AIInstructionProvenance: Codable, Equatable, Sendable {
    public let profileID: UUID
    public let revisionID: UUID
    public let factoryIdentity: String
    public let effectiveFingerprint: String
    public let composerIdentity: String
    public let customCapabilities: [String]
    public init(configuration: AIInstructionConfiguration, fingerprint: String) {
        profileID = configuration.profileID; revisionID = configuration.revisionID; factoryIdentity = configuration.factoryIdentity
        effectiveFingerprint = fingerprint; composerIdentity = "protected-composer-v1"; customCapabilities = configuration.customInstructions.keys.sorted()
    }
    public func isCustom(_ capability: AIInstructionCapability) -> Bool { customCapabilities.contains(capability.rawValue) }
    public var customNaming: Bool { isCustom(.filenameGeneration) || isCustom(.filenameRefinement) }
}

public struct AIInstructionSnapshot: Sendable {
    public let configuration: AIInstructionConfiguration
    public let factory: AIFactoryInstructions
    public let provenance: AIInstructionProvenance
    public init(configuration: AIInstructionConfiguration, factory: AIFactoryInstructions, fingerprint: String) {
        self.configuration = configuration; self.factory = factory; provenance = .init(configuration: configuration, fingerprint: fingerprint)
    }
    public var isFactory: Bool { configuration.customInstructions.isEmpty }
    public func isCustom(_ capability: AIInstructionCapability) -> Bool { configuration.customInstructions[capability.rawValue] != nil }
    public func text(_ capability: AIInstructionCapability) -> String { configuration.customInstructions[capability.rawValue] ?? factory.text(capability) }
}

public enum AIConfigurationError: Error, LocalizedError, Equatable {
    case factoryUnavailable, unsupportedSchema, factoryMismatch, unknownCapability, tooLong, unsafePath, staleRevision, invalidExisting, capacity, unavailableValidation, unsupportedProvider
    public var errorDescription: String? {
        switch self {
        case .factoryUnavailable: "Factory AI instructions could not be loaded. Manual filing remains available."
        case .unsupportedSchema: "Saved AI settings use an unsupported version. The existing file was preserved."
        case .factoryMismatch: "Saved AI settings require a different factory version. The existing file was preserved."
        case .unknownCapability: "Saved AI settings contain an unsupported capability. The existing file was preserved."
        case .tooLong: "Instructions are too long or contain an invalid character. Shorten the draft; nothing was truncated or saved."
        case .unsafePath: "AI settings storage could not be accessed safely. Existing settings were preserved."
        case .staleRevision: "AI settings changed elsewhere. Revert to reload saved settings, then reapply your edits."
        case .invalidExisting: "Saved AI settings could not be read. Manual filing is available. Restore All Defaults and Save to recover while preserving the invalid file."
        case .capacity: "These instructions cannot fit with protected rules, schema, response and source context. Shorten the draft. Nothing was truncated or saved."
        case .unavailableValidation: "On-device context validation is unavailable. Your draft is retained; retry when the model is ready. Manual filing still works."
        case .unsupportedProvider: "This provider cannot apply custom instructions. Manual filing remains available."
        }
    }
}
