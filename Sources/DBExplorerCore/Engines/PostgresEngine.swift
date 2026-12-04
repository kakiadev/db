import Foundation
import Logging
import NIOCore
import NIOPosix
import NIOSSL
import PostgresNIO

/// PostgreSQL engine over PostgresNIO 1.22. Ported from veloxdb `engines/postgres.rs`.
public final class PostgresEngine: DatabaseEngine {
    public let engineType: EngineType = .postgres
    private let config: EngineConnectionConfig
    private var connection: PostgresConnection?
    private let logger = Logger(label: "kakia.db.postgres")

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    public func connect() async throws {
        let tls: PostgresConnection.Configuration.TLS
        switch config.sslMode {
        case .disable:
            tls = .disable
        case .prefer:
            tls = .prefer(try NIOSSLContext(configuration: .makeClientConfiguration()))
        case .require:
            tls = .require(try NIOSSLContext(configuration: .makeClientConfiguration()))
        }
        let configuration = PostgresConnection.Configuration(
            host: config.host.isEmpty ? "localhost" : config.host,
            port: config.port == 0 ? 5432 : config.port,
            username: config.user.isEmpty ? "postgres" : config.user,
            password: config.password.isEmpty ? nil : config.password,
            database: config.database.isEmpty ? nil : config.database,
            tls: tls
        )
        do {
            connection = try await PostgresConnection.connect(
                on: NIORuntime.group.next(),
                configuration: configuration,
                id: 1,
                logger: logger
            )
        } catch {
            throw EngineError.message(error.localizedDescription)
        }
    }

    public func disconnect() async {
        try? await connection?.close()
        connection = nil
    }

    public func ping() async throws {
        _ = try await runQuery("SELECT 1", maxRows: 1, allowWrite: false)
    }

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        guard let connection else { throw EngineError.notConnected }
        if !allowWrite && !SQLSupport.isReadOnly(text) {
            throw EngineError.message("Write statements require confirmation (allowWrite).")
        }
        let start = DispatchTime.now()
        let sql = SQLSupport.cappedSelect(text, maxRows: maxRows)
        let sequence = try await connection.query(PostgresQuery(unsafeSQL: sql), logger: logger)
        var columns: [String] = []
        var rows: [[String?]] = []
        rows.reserveCapacity(min(maxRows, 256))
        var truncated = false
        for try await row in sequence {
            if columns.isEmpty {
                columns = row.map { $0.columnName }
            }
            if rows.count >= maxRows {
                truncated = true
                break
            }
            rows.append(row.map { Self.stringify($0) })
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        return EngineQueryResult(columns: columns, rows: rows, executionMs: ms, truncated: truncated)
    }

    private static func stringify(_ cell: PostgresCell) -> String? {
        guard cell.bytes != nil else { return nil }
        if let value = try? cell.decode(String.self) { return value }
        if let value = try? cell.decode(Int64.self) { return String(value) }
        if let value = try? cell.decode(Double.self) { return String(value) }
        if let value = try? cell.decode(Bool.self) { return value ? "t" : "f" }
        if var bytes = cell.bytes, let s = bytes.readString(length: bytes.readableBytes) { return s }
        return nil
    }

    public func listSchemas() async throws -> [String] {
        let result = try await runQuery(
            "SELECT nspname FROM pg_catalog.pg_namespace WHERE nspname NOT LIKE 'pg_%' AND nspname <> 'information_schema' ORDER BY nspname",
            maxRows: 10_000, allowWrite: false
        )
        let names = result.rows.compactMap { $0.first ?? nil }
        return names.isEmpty ? ["public"] : names
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        let sql = """
            SELECT c.relname::text,
                   CASE c.relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized_view' ELSE 'table' END
            FROM pg_catalog.pg_class c
            JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = '\(schema.replacingOccurrences(of: "'", with: "''"))'
              AND c.relkind IN ('r','p','v','m')
              AND c.relispartition = false
            ORDER BY c.relname
            """
        let result = try await runQuery(sql, maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            let kind = (row[safe: 1] ?? nil) ?? "table"
            return EngineTableInfo(
                schema: schema,
                name: name,
                kind: kind,
                previewQuery: "SELECT * FROM \(SQLSupport.quoteIdent(schema)).\(SQLSupport.quoteIdent(name)) LIMIT \(DatabaseEngineDefaults.maxRows)"
            )
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let s = schema.replacingOccurrences(of: "'", with: "''")
        let t = table.replacingOccurrences(of: "'", with: "''")
        let sql = """
            SELECT c.column_name, c.data_type, c.is_nullable,
                   CASE WHEN kcu.column_name IS NULL THEN 'NO' ELSE 'YES' END AS is_pk
            FROM information_schema.columns c
            LEFT JOIN information_schema.table_constraints tc
              ON tc.table_schema = c.table_schema AND tc.table_name = c.table_name AND tc.constraint_type = 'PRIMARY KEY'
            LEFT JOIN information_schema.key_column_usage kcu
              ON kcu.constraint_name = tc.constraint_name AND kcu.table_schema = tc.table_schema
             AND kcu.table_name = c.table_name AND kcu.column_name = c.column_name
            WHERE c.table_schema = '\(s)' AND c.table_name = '\(t)'
            ORDER BY c.ordinal_position
            """
        let result = try await runQuery(sql, maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            return EngineColumnInfo(
                tableSchema: schema, tableName: table, columnName: name,
                dataType: (row[safe: 1] ?? nil) ?? "",
                isNullable: (row[safe: 2] ?? nil) == "YES",
                isPrimaryKey: (row[safe: 3] ?? nil) == "YES"
            )
        }
    }

    public func foreignKeys() async throws -> [ForeignKeyEdge] {
        let sql = """
            SELECT tc.table_schema, tc.table_name, kcu.column_name,
                   ccu.table_schema, ccu.table_name, ccu.column_name
            FROM information_schema.table_constraints AS tc
            JOIN information_schema.key_column_usage AS kcu
              ON tc.constraint_name = kcu.constraint_name AND tc.table_schema = kcu.table_schema
            JOIN information_schema.constraint_column_usage AS ccu
              ON ccu.constraint_name = tc.constraint_name AND ccu.table_schema = tc.table_schema
            WHERE tc.constraint_type = 'FOREIGN KEY'
            """
        let result = try await runQuery(sql, maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { row in
            guard let fs = row[safe: 0] ?? nil, let ft = row[safe: 1] ?? nil, let fc = row[safe: 2] ?? nil,
                  let ts = row[safe: 3] ?? nil, let tt = row[safe: 4] ?? nil, let tc = row[safe: 5] ?? nil else { return nil }
            return ForeignKeyEdge(fromSchema: fs, fromTable: ft, fromColumn: fc, toSchema: ts, toTable: tt, toColumn: tc)
        }
    }
}
