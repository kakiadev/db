import Foundation

/// Per-engine operations, ported from veloxdb's `DatabaseEngineOps` trait
/// (src-tauri/src/engines/mod.rs). One instance per live connection.
public protocol DatabaseEngine: AnyObject {
    var engineType: EngineType { get }

    /// Establish the connection (and verify it, unless lazy).
    func connect() async throws
    /// Tear down the connection.
    func disconnect() async
    /// Lightweight liveness check used by connection health tracking.
    func ping() async throws

    /// Run a query/command in the engine's native language.
    /// - `text`: SQL for relational engines, a command line for Redis, JSON for MongoDB.
    /// - `maxRows`: cap on returned rows; the result's `truncated` flag is set when the cap is hit.
    /// - `allowWrite`: must be true for non-read-only statements (mirrors veloxdb's editor confirmation flow).
    func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult

    /// Top-level namespaces: databases for MySQL/MongoDB/ClickHouse, schemas for
    /// PostgreSQL, ["main"] for SQLite, ["db0"...] for Redis.
    func listSchemas() async throws -> [String]
    /// Tables (or collections / key prefixes) within one schema.
    func listTables(schema: String) async throws -> [EngineTableInfo]
    /// Columns of one table.
    func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo]
    /// Foreign-key edges across the whole database, for ER diagrams. Empty when unsupported.
    func foreignKeys() async throws -> [ForeignKeyEdge]
}

extension DatabaseEngine {
    public func foreignKeys() async throws -> [ForeignKeyEdge] { [] }

    /// Convenience: run a read-only query with the default row cap.
    public func runQuery(_ text: String) async throws -> EngineQueryResult {
        try await runQuery(text, maxRows: DatabaseEngineDefaults.maxRows, allowWrite: false)
    }
}

public enum DatabaseEngineDefaults {
    public static let maxRows = 500
}

/// Factory: create a live engine instance for a config.
public enum EngineFactory {
    public static func makeEngine(config: EngineConnectionConfig) throws -> DatabaseEngine {
        switch config.engine {
        case .sqlite:
            return SQLiteEngine(config: config)
        case .postgres:
            return PostgresEngine(config: config)
        case .mysql:
            return MySQLEngine(config: config)
        case .redis:
            return RedisEngine(config: config)
        case .clickhouse:
            return ClickHouseEngine(config: config)
        case .libsql, .turso:
            return LibSQLEngine(config: config)
        case .d1:
            return D1Engine(config: config)
        case .mongodb:
            return MongoEngineAdapter(config: config)
        case .duckdb:
            throw EngineError.unsupported("DuckDB is not supported in the Swift port yet (no Swift driver).")
        case .mssql:
            throw EngineError.unsupported("SQL Server is not supported in the Swift port yet (no Swift TDS driver).")
        case .cassandra:
            throw EngineError.unsupported("Cassandra/ScyllaDB is not supported in the Swift port yet (no Swift CQL driver).")
        }
    }
}
