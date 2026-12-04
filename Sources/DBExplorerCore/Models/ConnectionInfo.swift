import Foundation

public struct ConnectionProfile: Identifiable, Codable, Hashable {
    public var id: UUID
    public var name: String
    public var uri: String
    public var createdAt: Date
    /// Database engine. Defaults to MongoDB so profiles saved before the
    /// multi-engine port keep working.
    public var engine: EngineType

    public init(id: UUID = UUID(), name: String, uri: String, createdAt: Date = Date(), engine: EngineType? = nil) {
        self.id = id
        self.name = name
        self.uri = uri
        self.createdAt = createdAt
        self.engine = engine ?? EngineType.detect(fromURI: uri) ?? .mongodb
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, uri, createdAt, engine
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        uri = try c.decode(String.self, forKey: .uri)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        if let engine = try c.decodeIfPresent(EngineType.self, forKey: .engine) {
            self.engine = engine
        } else {
            self.engine = EngineType.detect(fromURI: uri) ?? .mongodb
        }
    }

    /// Decomposed connection parameters for the engine layer.
    public func engineConfig() -> EngineConnectionConfig {
        if var config = EngineConnectionConfig.parse(uri: uri) {
            config.engine = engine
            return config
        }
        return EngineConnectionConfig(engine: engine, rawURI: uri)
    }

    public static let defaultProfiles: [ConnectionProfile] = [
        ConnectionProfile(name: "Local MongoDB", uri: "mongodb://localhost:27017", engine: .mongodb),
        ConnectionProfile(name: "Local PostgreSQL", uri: "postgresql://localhost:5432/postgres", engine: .postgres),
        ConnectionProfile(name: "Local MySQL", uri: "mysql://root@localhost:3306", engine: .mysql),
        ConnectionProfile(name: "Local Redis", uri: "redis://localhost:6379", engine: .redis),
    ]
}

public struct DatabaseInfo: Identifiable, Hashable {
    public var id: String { name }
    public let name: String
    public let sizeOnDisk: Int64?
    public let empty: Bool
    public var collections: [CollectionInfo]

    public init(name: String, sizeOnDisk: Int64? = nil, empty: Bool = false, collections: [CollectionInfo] = []) {
        self.name = name
        self.sizeOnDisk = sizeOnDisk
        self.empty = empty
        self.collections = collections
    }
}

public struct CollectionInfo: Identifiable, Hashable {
    public var id: String { "\(databaseName).\(name)" }
    public let databaseName: String
    public let name: String
    public var documentCount: Int?

    public init(databaseName: String, name: String, documentCount: Int? = nil) {
        self.databaseName = databaseName
        self.name = name
        self.documentCount = documentCount
    }
}

public struct MongoDocItem: Identifiable, Hashable {
    public let id: String
    public let rawJson: String
    public let keyValues: [(key: String, value: String, type: String)]
    public let flattenedKeys: [String]

    public init(id: String, rawJson: String, keyValues: [(key: String, value: String, type: String)], flattenedKeys: [String]) {
        self.id = id
        self.rawJson = rawJson
        self.keyValues = keyValues
        self.flattenedKeys = flattenedKeys
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: MongoDocItem, rhs: MongoDocItem) -> Bool {
        lhs.id == rhs.id
    }
}
