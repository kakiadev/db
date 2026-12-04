import Foundation

/// Owns the live engine connections, keyed by connection-profile id.
/// Ported from veloxdb's `AppState` connection registry.
public actor ConnectionManager {
    public static let shared = ConnectionManager()

    private var engines: [UUID: DatabaseEngine] = [:]

    public init() {}

    /// Connect a profile, replacing any existing connection for it.
    public func connect(profile: ConnectionProfile) async throws {
        if let existing = engines[profile.id] {
            await existing.disconnect()
            engines[profile.id] = nil
        }
        var config = profile.engineConfig()
        // Fill in the password from the keychain when the profile doesn't carry it.
        if config.password.isEmpty, !config.engine.isFileBased {
            config.password = KeychainStore.password(for: profile.id) ?? ""
        }
        let engine = try EngineFactory.makeEngine(config: config)
        try await engine.connect()
        engines[profile.id] = engine
    }

    public func disconnect(profileId: UUID) async {
        if let engine = engines[profileId] {
            await engine.disconnect()
            engines[profileId] = nil
        }
    }

    public func engine(for profileId: UUID) -> DatabaseEngine? {
        engines[profileId]
    }

    public func isConnected(_ profileId: UUID) -> Bool {
        engines[profileId] != nil
    }

    public func ping(_ profileId: UUID) async -> Bool {
        guard let engine = engines[profileId] else { return false }
        do {
            try await engine.ping()
            return true
        } catch {
            return false
        }
    }
}
