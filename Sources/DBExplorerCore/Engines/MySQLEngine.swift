import Foundation
import Logging
import NIOCore
import NIOPosix
import NIOSSL
import MySQLNIO

/// MySQL engine over MySQLNIO 1.7. Ported from veloxdb `engines/mysql.rs`.
public final class MySQLEngine: DatabaseEngine {
    public let engineType: EngineType = .mysql
    private let config: EngineConnectionConfig
    private var connection: MySQLConnection?

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    public func connect() async throws {
        let host = config.host.isEmpty ? "localhost" : config.host
        let port = config.port == 0 ? 3306 : config.port
        let address = try SocketAddress.makeAddressResolvingHost(host, port: port)
        var tls: TLSConfiguration? = .makeClientConfiguration()
        if config.sslMode == .disable { tls = nil }
        do {
            connection = try await MySQLConnection.connect(
                to: address,
                username: config.user.isEmpty ? "root" : config.user,
                database: config.database.isEmpty ? "mysql" : config.database,
                password: config.password.isEmpty ? nil : config.password,
                tlsConfiguration: tls,
                serverHostname: host,
                logger: Logger(label: "kakia.db.mysql"),
                on: NIORuntime.group.next()
            ).get()
        } catch {
            throw EngineError.message(error.localizedDescription)
        }
    }

    public func disconnect() async {
        _ = try? await connection?.close().get()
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
        var columns: [String] = []
        var rows: [[String?]] = []
        rows.reserveCapacity(min(maxRows, 256))
        var truncated = false
        var affected = 0
        try await connection.simpleQuery(sql) { mysqlRow in
            affected += 1
            if columns.isEmpty {
                columns = mysqlRow.columnDefinitions.map { $0.name }
            }
            if rows.count >= maxRows {
                truncated = true
                return
            }
            var row: [String?] = []
            row.reserveCapacity(mysqlRow.columnDefinitions.count)
            for (idx, def) in mysqlRow.columnDefinitions.enumerated() {
                if idx < mysqlRow.values.count {
                    let data = MySQLData(
                        type: def.columnType,
                        format: mysqlRow.format,
                        buffer: mysqlRow.values[idx],
                        isUnsigned: def.flags.contains(.COLUMN_UNSIGNED)
                    )
                    row.append(data.string)
                } else {
                    row.append(nil)
                }
            }
            rows.append(row)
        }.get()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        return EngineQueryResult(columns: columns, rows: rows, executionMs: ms, truncated: truncated, commandTag: columns.isEmpty ? affected : nil)
    }

    public func listSchemas() async throws -> [String] {
        let result = try await runQuery(
            "SELECT schema_name FROM information_schema.schemata WHERE schema_name NOT IN ('information_schema','mysql','performance_schema','sys') ORDER BY schema_name",
            maxRows: 10_000, allowWrite: false
        )
        let names = result.rows.compactMap { $0.first ?? nil }
        return names.isEmpty ? [config.database.isEmpty ? "mysql" : config.database] : names
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        let s = schema.replacingOccurrences(of: "'", with: "''")
        let result = try await runQuery(
            "SELECT table_name, table_type FROM information_schema.tables WHERE table_schema = '\(s)' ORDER BY table_name",
            maxRows: 10_000, allowWrite: false
        )
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            let kind = (row[safe: 1] ?? nil)?.lowercased().contains("view") == true ? "view" : "table"
            return EngineTableInfo(
                schema: schema,
                name: name,
                kind: kind,
                previewQuery: "SELECT * FROM `\(schema)`.`\(name)` LIMIT \(DatabaseEngineDefaults.maxRows)"
            )
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let s = schema.replacingOccurrences(of: "'", with: "''")
        let t = table.replacingOccurrences(of: "'", with: "''")
        let result = try await runQuery(
            "SELECT column_name, data_type, is_nullable, column_key FROM information_schema.columns WHERE table_schema = '\(s)' AND table_name = '\(t)' ORDER BY ordinal_position",
            maxRows: 10_000, allowWrite: false
        )
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            return EngineColumnInfo(
                tableSchema: schema, tableName: table, columnName: name,
                dataType: (row[safe: 1] ?? nil) ?? "",
                isNullable: (row[safe: 2] ?? nil) == "YES",
                isPrimaryKey: (row[safe: 3] ?? nil) == "PRI"
            )
        }
    }

    public func foreignKeys() async throws -> [ForeignKeyEdge] {
        let result = try await runQuery(
            "SELECT table_schema, table_name, column_name, referenced_table_schema, referenced_table_name, referenced_column_name FROM information_schema.key_column_usage WHERE referenced_table_name IS NOT NULL",
            maxRows: 10_000, allowWrite: false
        )
        return result.rows.compactMap { row in
            guard let fs = row[safe: 0] ?? nil, let ft = row[safe: 1] ?? nil, let fc = row[safe: 2] ?? nil,
                  let ts = row[safe: 3] ?? nil, let tt = row[safe: 4] ?? nil, let tc = row[safe: 5] ?? nil else { return nil }
            return ForeignKeyEdge(fromSchema: fs, fromTable: ft, fromColumn: fc, toSchema: ts, toTable: tt, toColumn: tc)
        }
    }
}
