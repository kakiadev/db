import Foundation

/// One workspace tab, ported from veloxdb's multi-tab query workspace.
public struct QueryTab: Identifiable, Hashable {
    public enum Kind: String, Codable, Hashable {
        case query
        case mongoBrowse
        case erDiagram
    }

    public var id: UUID
    public var profileId: UUID
    public var title: String
    public var text: String
    public var kind: Kind
    public var database: String?
    public var collection: String?
    public var result: EngineQueryResult?
    public var error: String?
    public var isRunning: Bool
    public var confirmWrite: Bool
    /// When true, the results grid opens the first row inspector after the query returns.
    public var autoSelectFirstRow: Bool

    public init(
        id: UUID = UUID(),
        profileId: UUID,
        title: String,
        text: String = "",
        kind: Kind = .query,
        database: String? = nil,
        collection: String? = nil,
        autoSelectFirstRow: Bool = false
    ) {
        self.id = id
        self.profileId = profileId
        self.title = title
        self.text = text
        self.kind = kind
        self.database = database
        self.collection = collection
        self.result = nil
        self.error = nil
        self.isRunning = false
        self.confirmWrite = false
        self.autoSelectFirstRow = autoSelectFirstRow
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
    public static func == (lhs: QueryTab, rhs: QueryTab) -> Bool { lhs.id == rhs.id }
}

/// A schema node in the connections sidebar tree.
public struct SchemaNode: Identifiable, Hashable {
    public var id: String { "\(profileId.uuidString).\(name)" }
    public let profileId: UUID
    public let name: String
    public var tables: [EngineTableInfo]
    public var columnsByTable: [String: [EngineColumnInfo]]

    public init(profileId: UUID, name: String, tables: [EngineTableInfo] = [], columnsByTable: [String: [EngineColumnInfo]] = [:]) {
        self.profileId = profileId
        self.name = name
        self.tables = tables
        self.columnsByTable = columnsByTable
    }
}
