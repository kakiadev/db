import Foundation
import SQLite3

/// SQLite engine over the system libsqlite3 (covers SQLite + local LibSQL files).
/// Ported from veloxdb's `engines/sqlite.rs`.
public final class SQLiteEngine: DatabaseEngine {
    public let engineType: EngineType = .sqlite
    private let config: EngineConnectionConfig
    private var db: OpaquePointer?

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    public func connect() async throws {
        guard let path = config.filePath, !path.isEmpty else {
            throw EngineError.message("No SQLite file path specified")
        }
        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        if rc != SQLITE_OK {
            let msg = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "unknown error"
            if let handle { sqlite3_close(handle) }
            throw EngineError.message("Cannot open SQLite database at \(path): \(msg)")
        }
        self.db = handle
    }

    public func disconnect() async {
        if let db { sqlite3_close(db) }
        db = nil
    }

    public func ping() async throws {
        guard db != nil else { throw EngineError.notConnected }
    }

    // MARK: - Query

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        guard let db else { throw EngineError.notConnected }
        let start = DispatchTime.now()

        var remaining = SQLSupport.cappedSelect(text, maxRows: maxRows)
        var lastResult = EngineQueryResult.empty()
        var executedAny = false

        // Walk all statements in the input; return the result of the last one that yields rows.
        while true {
            var stmt: OpaquePointer?
            var consumedBytes = 0
            let rc = remaining.withCString { cStr -> Int32 in
                var nextTail: UnsafePointer<CChar>?
                let r = sqlite3_prepare_v2(db, cStr, -1, &stmt, &nextTail)
                if let nextTail {
                    consumedBytes = cStr.distance(to: nextTail)
                }
                return r
            }
            if rc != SQLITE_OK {
                throw EngineError.message(String(cString: sqlite3_errmsg(db)))
            }
            remaining = String(decoding: remaining.utf8.dropFirst(consumedBytes), as: UTF8.self)
            guard let stmt else { break } // no more statements
            defer { sqlite3_finalize(stmt) }

            let isReadOnly = sqlite3_stmt_readonly(stmt) != 0
            if !isReadOnly && !allowWrite {
                throw EngineError.message("Write statements require confirmation (allowWrite).")
            }

            let columnCount = sqlite3_column_count(stmt)
            var columns: [String] = []
            if columnCount > 0 {
                columns = (0..<Int(columnCount)).map { i in
                    sqlite3_column_name(stmt, Int32(i)).map { String(cString: $0) } ?? "col\(i)"
                }
            }

            var rows: [[String?]] = []
            var truncated = false
            while true {
                let stepRc = sqlite3_step(stmt)
                if stepRc == SQLITE_ROW {
                    if rows.count >= maxRows { truncated = true; break }
                    var row: [String?] = []
                    for i in 0..<Int32(columnCount) {
                        row.append(Self.columnString(stmt: stmt, index: i))
                    }
                    rows.append(row)
                } else if stepRc == SQLITE_DONE {
                    break
                } else {
                    throw EngineError.message(String(cString: sqlite3_errmsg(db)))
                }
            }

            let changes = Int(sqlite3_changes(db))
            lastResult = EngineQueryResult(
                columns: columns,
                rows: rows,
                executionMs: 0,
                truncated: truncated,
                commandTag: columnCount == 0 ? changes : nil
            )
            executedAny = true

            // Stop when no statement text remains.
            if remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break }
        }

        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        if !executedAny { return EngineQueryResult.empty(executionMs: ms) }
        return EngineQueryResult(columns: lastResult.columns, rows: lastResult.rows, executionMs: ms, truncated: lastResult.truncated, commandTag: lastResult.commandTag)
    }

    private static func columnString(stmt: OpaquePointer?, index: Int32) -> String? {
        switch sqlite3_column_type(stmt, index) {
        case SQLITE_NULL:
            return nil
        case SQLITE_INTEGER:
            return String(sqlite3_column_int64(stmt, index))
        case SQLITE_FLOAT:
            return String(sqlite3_column_double(stmt, index))
        case SQLITE_BLOB:
            guard let bytes = sqlite3_column_blob(stmt, index) else { return nil }
            let count = Int(sqlite3_column_bytes(stmt, index))
            let data = Data(bytes: bytes, count: min(count, 32))
            let hex = data.map { String(format: "%02x", $0) }.joined()
            return "<blob \(count)B: \(hex)\(count > 32 ? "…" : "")>"
        default:
            guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
            return String(cString: cStr)
        }
    }

    // MARK: - Introspection

    public func listSchemas() async throws -> [String] {
        let result = try await runQuery("PRAGMA database_list", maxRows: 100, allowWrite: false)
        // columns: seq, name, file
        let names = result.rows.compactMap { $0.count > 1 ? $0[1] : nil }
        return names.isEmpty ? ["main"] : names
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        let result = try await runQuery(
            "SELECT name, type FROM \"\(schema)\".sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' ORDER BY name",
            maxRows: 10_000, allowWrite: false
        )
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            let kind = (row[safe: 1] ?? nil) ?? "table"
            return EngineTableInfo(
                schema: schema,
                name: name,
                kind: kind,
                previewQuery: "SELECT * FROM \"\(name)\" LIMIT \(DatabaseEngineDefaults.maxRows)"
            )
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
        let result = try await runQuery("PRAGMA \"\(schema)\".table_info(\"\(escaped)\")", maxRows: 10_000, allowWrite: false)
        // columns: cid, name, type, notnull, dflt_value, pk
        return result.rows.compactMap { row in
            guard let name = row[safe: 1] ?? nil else { return nil }
            let type = (row[safe: 2] ?? nil) ?? ""
            let notNull = (row[safe: 3] ?? nil) == "1"
            let pk = Int((row.indices.contains(5) ? row[5] : nil) ?? "0") ?? 0
            return EngineColumnInfo(tableSchema: schema, tableName: table, columnName: name, dataType: type, isNullable: !notNull, isPrimaryKey: pk > 0)
        }
    }

    public func foreignKeys() async throws -> [ForeignKeyEdge] {
        guard let schema = try await listSchemas().first else { return [] }
        let tables = try await listTables(schema: schema)
        var edges: [ForeignKeyEdge] = []
        for table in tables where table.kind == "table" {
            let escaped = table.name.replacingOccurrences(of: "\"", with: "\"\"")
            guard let result = try? await runQuery("PRAGMA foreign_key_list(\"\(escaped)\")", maxRows: 10_000, allowWrite: false) else { continue }
            // columns: id, seq, table, from, to, on_update, on_delete, match
            for row in result.rows {
                guard let toTable = row[safe: 2] ?? nil,
                      let fromCol = row[safe: 3] ?? nil,
                      let toCol = row[safe: 4] ?? nil else { continue }
                edges.append(ForeignKeyEdge(
                    fromSchema: schema, fromTable: table.name, fromColumn: fromCol,
                    toSchema: schema, toTable: toTable, toColumn: toCol
                ))
            }
        }
        return edges
    }
}

extension Array {
    /// Safe subscript returning nil instead of trapping.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
