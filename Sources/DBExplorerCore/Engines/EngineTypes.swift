import Foundation

// MARK: - Engine types (ported from veloxdb src-tauri/src/models.rs)

/// A database engine supported (or recognized) by the app.
/// Mirrors veloxdb's `DatabaseEngine`. Engines with no viable Swift driver are
/// recognized for URI detection but report `isSupported == false`.
public enum EngineType: String, Codable, CaseIterable, Identifiable, Hashable {
    case postgres, mysql, sqlite, mongodb, redis, clickhouse, libsql, turso, d1
    case duckdb, mssql, cassandra // recognized, not yet supported in the Swift port

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .postgres: return "PostgreSQL"
        case .mysql: return "MySQL"
        case .sqlite: return "SQLite"
        case .mongodb: return "MongoDB"
        case .redis: return "Redis"
        case .clickhouse: return "ClickHouse"
        case .libsql: return "LibSQL"
        case .turso: return "Turso"
        case .d1: return "Cloudflare D1"
        case .duckdb: return "DuckDB"
        case .mssql: return "SQL Server"
        case .cassandra: return "Cassandra"
        }
    }

    public var icon: String {
        switch self {
        case .postgres: return "cylinder.split.1x2"
        case .mysql: return "cylinder"
        case .sqlite: return "doc"
        case .mongodb: return "leaf"
        case .redis: return "bolt.fill"
        case .clickhouse: return "chart.bar.fill"
        case .libsql, .turso, .d1: return "cloud"
        case .duckdb: return "doc.zipper"
        case .mssql: return "server.rack"
        case .cassandra: return "circle.hexagongrid"
        }
    }

    public var isSupported: Bool {
        switch self {
        case .duckdb, .mssql, .cassandra: return false
        default: return true
        }
    }

    public var defaultPort: Int? {
        switch self {
        case .postgres: return 5432
        case .mysql: return 3306
        case .mongodb: return 27017
        case .redis: return 6379
        case .clickhouse: return 8123
        case .turso, .libsql, .d1: return 443
        case .mssql: return 1433
        case .cassandra: return 9042
        case .sqlite, .duckdb: return nil
        }
    }

    /// Whether connections for this engine are file-based rather than host-based.
    public var isFileBased: Bool {
        switch self {
        case .sqlite, .duckdb: return true
        default: return false
        }
    }

    /// The query language shown in the editor for this engine.
    public var queryLanguageName: String {
        switch self {
        case .redis: return "Redis CLI"
        case .mongodb: return "MongoDB JSON"
        default: return "SQL"
        }
    }

    /// Detect an engine from a connection URI scheme (veloxdb's "smart connection strings").
    public static func detect(fromURI uri: String) -> EngineType? {
        let scheme = uri.components(separatedBy: "://").first?.lowercased() ?? ""
        switch scheme {
        case "postgres", "postgresql": return .postgres
        case "mysql", "mariadb": return .mysql
        case "sqlite", "sqlite3", "file": return .sqlite
        case "mongodb", "mongodb+srv": return .mongodb
        case "redis", "rediss": return .redis
        case "clickhouse", "clickhouses", "ch", "chs": return .clickhouse
        case "libsql": return .libsql
        case "turso": return .turso
        case "d1", "cloudflare-d1", "cloudflared1": return .d1
        case "duckdb": return .duckdb
        case "mssql", "sqlserver", "tds": return .mssql
        case "cassandra", "scylla", "cql": return .cassandra
        default: return nil
        }
    }
}

/// TLS behavior (`sslmode` style), ported from veloxdb's `ConnectionSslMode`.
public enum SSLMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case disable, prefer, require
    public var id: String { rawValue }
}

// MARK: - Introspection models

public struct EngineTableInfo: Identifiable, Hashable {
    public var id: String { "\(schema).\(name)" }
    public let schema: String
    public let name: String
    /// e.g. "table", "view", "collection", "keyspace"
    public let kind: String
    /// Engine-specific query used to preview this table's contents.
    public let previewQuery: String

    public init(schema: String, name: String, kind: String = "table", previewQuery: String) {
        self.schema = schema
        self.name = name
        self.kind = kind
        self.previewQuery = previewQuery
    }
}

public struct EngineColumnInfo: Identifiable, Hashable {
    public var id: String { "\(tableSchema).\(tableName).\(columnName)" }
    public let tableSchema: String
    public let tableName: String
    public let columnName: String
    public let dataType: String
    public let isNullable: Bool
    public let isPrimaryKey: Bool

    public init(tableSchema: String, tableName: String, columnName: String, dataType: String, isNullable: Bool, isPrimaryKey: Bool = false) {
        self.tableSchema = tableSchema
        self.tableName = tableName
        self.columnName = columnName
        self.dataType = dataType
        self.isNullable = isNullable
        self.isPrimaryKey = isPrimaryKey
    }
}

/// One column-pair of a foreign-key constraint (ported from veloxdb's `ForeignKeyEdge`).
public struct ForeignKeyEdge: Hashable, Identifiable {
    public var id: String { "\(fromSchema).\(fromTable).\(fromColumn)->\(toSchema).\(toTable).\(toColumn)" }
    public let fromSchema: String
    public let fromTable: String
    public let fromColumn: String
    public let toSchema: String
    public let toTable: String
    public let toColumn: String

    public init(fromSchema: String, fromTable: String, fromColumn: String, toSchema: String, toTable: String, toColumn: String) {
        self.fromSchema = fromSchema
        self.fromTable = fromTable
        self.fromColumn = fromColumn
        self.toSchema = toSchema
        self.toTable = toTable
        self.toColumn = toColumn
    }
}

// MARK: - Query result

/// Engine-agnostic query result. All cell values are stringified (nil = SQL NULL),
/// matching veloxdb's `QueryResult` shape.
public struct EngineQueryResult {
    public let columns: [String]
    public let rows: [[String?]]
    public let rowCount: Int
    public let executionMs: Double
    public let truncated: Bool
    /// Rows affected for write statements, when the engine reports it.
    public let commandTag: Int?

    public init(columns: [String], rows: [[String?]], executionMs: Double, truncated: Bool = false, commandTag: Int? = nil) {
        self.columns = columns
        self.rows = rows
        self.rowCount = rows.count
        self.executionMs = executionMs
        self.truncated = truncated
        self.commandTag = commandTag
    }

    public static func empty(executionMs: Double = 0) -> EngineQueryResult {
        EngineQueryResult(columns: [], rows: [], executionMs: executionMs)
    }
}

// MARK: - Errors

public enum EngineError: Error, LocalizedError {
    case notConnected
    case unsupported(String)
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected: return "Not connected"
        case .unsupported(let what): return what
        case .message(let msg): return msg
        }
    }
}

// MARK: - Connection configuration

/// Parsed connection parameters for one profile. Engines consume this; it is
/// produced from either a URI or the per-field connection form.
public struct EngineConnectionConfig: Hashable {
    public var engine: EngineType
    public var host: String
    public var port: Int
    public var user: String
    public var password: String
    public var database: String
    /// File path for file-based engines (SQLite).
    public var filePath: String?
    public var sslMode: SSLMode
    /// mongodb+srv style SRV resolution.
    public var srvEnabled: Bool
    public var extraParams: [String: String]
    /// The original URI this config was parsed from, when available. Engines with
    /// their own URI handling (MongoDB) prefer this over the decomposed fields.
    public var rawURI: String?

    public init(engine: EngineType, host: String = "localhost", port: Int? = nil, user: String = "", password: String = "", database: String = "", filePath: String? = nil, sslMode: SSLMode = .prefer, srvEnabled: Bool = false, extraParams: [String: String] = [:], rawURI: String? = nil) {
        self.engine = engine
        self.host = host
        self.port = port ?? engine.defaultPort ?? 0
        self.user = user
        self.password = password
        self.database = database
        self.filePath = filePath
        self.sslMode = sslMode
        self.srvEnabled = srvEnabled
        self.extraParams = extraParams
        self.rawURI = rawURI
    }

    /// Parse a connection URI into a config. Returns nil when the scheme is unknown.
    public static func parse(uri rawURI: String) -> EngineConnectionConfig? {
        let uri = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let engine = EngineType.detect(fromURI: uri) else { return nil }

        // File-based: sqlite:///abs/path.db, sqlite:relative.db, file:/abs/path.db
        if engine.isFileBased {
            var path = uri
            for prefix in ["sqlite://", "sqlite3://", "file://", "file:"] {
                if path.lowercased().hasPrefix(prefix) { path = String(path.dropFirst(prefix.count)); break }
            }
            if path.hasPrefix("/") == false, path.hasPrefix("~") == false {
                path = (path as NSString).expandingTildeInPath
            }
            return EngineConnectionConfig(engine: engine, filePath: path, rawURI: uri)
        }

        guard let comps = URLComponents(string: uri) else { return nil }
        var config = EngineConnectionConfig(engine: engine, rawURI: uri)
        config.host = comps.host ?? "localhost"
        if let port = comps.port { config.port = port }
        config.user = comps.user?.removingPercentEncoding ?? ""
        config.password = comps.password?.removingPercentEncoding ?? ""
        let path = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        config.database = path.removingPercentEncoding ?? path
        config.srvEnabled = uri.lowercased().hasPrefix("mongodb+srv://")
        var params: [String: String] = [:]
        for item in comps.queryItems ?? [] {
            params[item.name.lowercased()] = item.value ?? ""
        }
        config.extraParams = params
        if let ssl = params["sslmode"] ?? params["ssl"] {
            switch ssl.lowercased() {
            case "disable", "false", "0": config.sslMode = .disable
            case "require", "required", "true", "1", "verify-ca", "verify-full": config.sslMode = .require
            default: config.sslMode = .prefer
            }
        }
        return config
    }
}
