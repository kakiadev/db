import Foundation

/// Cloudflare D1 over the REST API (`/accounts/.../d1/database/.../query`).
/// URI: `d1://<account_id>/<database_id>` — API token is the password (Keychain).
public final class D1Engine: DatabaseEngine {
    public let engineType: EngineType = .d1
    private let config: EngineConnectionConfig
    private var accountId: String = ""
    private var token: String = ""
    private var databaseByName: [String: String] = [:] // name -> uuid
    private var pinnedDatabaseId: String?
    private var lastDatabaseId: String?

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    public func connect() async throws {
        accountId = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        token = config.password.trimmingCharacters(in: .whitespacesAndNewlines)
        let db = config.database.trimmingCharacters(in: .whitespacesAndNewlines)
        pinnedDatabaseId = db.isEmpty ? nil : db
        lastDatabaseId = pinnedDatabaseId
        guard !accountId.isEmpty else { throw EngineError.message("Cloudflare account ID is required") }
        guard !token.isEmpty else { throw EngineError.message("Cloudflare API token is required (D1 Read, or Edit for writes)") }
        try await refreshCatalog()
        let id = try resolveDatabaseId(nil)
        _ = try await querySQL("SELECT 1", databaseId: id, maxRows: 1)
    }

    public func disconnect() async {
        databaseByName = [:]
        lastDatabaseId = nil
    }

    public func ping() async throws {
        let id = try resolveDatabaseId(nil)
        _ = try await querySQL("SELECT 1", databaseId: id, maxRows: 1)
    }

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        if !allowWrite && !SQLSupport.isReadOnly(text) {
            throw EngineError.message("Write statements require confirmation (allowWrite).")
        }
        let id = try resolveDatabaseId(nil)
        return try await querySQL(SQLSupport.cappedSelect(text, maxRows: maxRows), databaseId: id, maxRows: maxRows)
    }

    public func listSchemas() async throws -> [String] {
        try await refreshCatalog()
        let names = databaseByName.keys.sorted()
        return names.isEmpty ? ["default"] : names
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        let id = try resolveDatabaseId(schema)
        lastDatabaseId = id
        let result = try await querySQL(
            "SELECT name, type FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '_cf_%' ORDER BY name",
            databaseId: id, maxRows: 10_000
        )
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            let kind = (row[safe: 1] ?? nil) ?? "table"
            return EngineTableInfo(
                schema: schema,
                name: name,
                kind: kind,
                previewQuery: "SELECT * FROM \(SQLSupport.quoteIdent(name)) LIMIT \(DatabaseEngineDefaults.maxRows)"
            )
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let id = try resolveDatabaseId(schema)
        let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
        let result = try await querySQL("PRAGMA table_info(\"\(escaped)\")", databaseId: id, maxRows: 10_000)
        return result.rows.compactMap { row in
            guard let name = row[safe: 1] ?? nil else { return nil }
            let type = (row[safe: 2] ?? nil) ?? ""
            let notNull = (row[safe: 3] ?? nil) == "1"
            let pk = Int((row.indices.contains(5) ? row[5] : nil) ?? "0") ?? 0
            return EngineColumnInfo(tableSchema: schema, tableName: table, columnName: name, dataType: type, isNullable: !notNull, isPrimaryKey: pk > 0)
        }
    }

    public func foreignKeys() async throws -> [ForeignKeyEdge] {
        let schemas = try await listSchemas()
        var edges: [ForeignKeyEdge] = []
        for schema in schemas {
            let tables = try await listTables(schema: schema)
            let id = try resolveDatabaseId(schema)
            for table in tables where table.kind == "table" {
                let escaped = table.name.replacingOccurrences(of: "\"", with: "\"\"")
                guard let result = try? await querySQL("PRAGMA foreign_key_list(\"\(escaped)\")", databaseId: id, maxRows: 10_000) else { continue }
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
        }
        return edges
    }

    // MARK: - HTTP

    private func refreshCatalog() async throws {
        if let pinned = pinnedDatabaseId {
            let info = try await getDatabase(id: pinned)
            databaseByName = [info.name: info.id]
            return
        }
        let url = try apiURL("d1/database")
        let json = try await request(url, method: "GET", body: nil)
        var map: [String: String] = [:]
        if let items = json["result"] as? [[String: Any]] {
            for item in items {
                let id = (item["uuid"] as? String) ?? (item["id"] as? String) ?? ""
                let name = (item["name"] as? String) ?? id
                if !id.isEmpty { map[name] = id }
            }
        }
        databaseByName = map
    }

    private struct DBInfo {
        let id: String
        let name: String
    }

    private func getDatabase(id: String) async throws -> DBInfo {
        let url = try apiURL("d1/database/\(id)")
        let json = try await request(url, method: "GET", body: nil)
        guard let item = json["result"] as? [String: Any] else {
            return DBInfo(id: id, name: id)
        }
        let uuid = (item["uuid"] as? String) ?? id
        let name = (item["name"] as? String) ?? uuid
        return DBInfo(id: uuid, name: name)
    }

    private func resolveDatabaseId(_ schema: String?) throws -> String {
        if let schema, !schema.isEmpty, schema != "default", schema != "main" {
            if let id = databaseByName[schema] { return id }
            if databaseByName.values.contains(schema) { return schema }
            // Treat the schema string itself as a UUID if that's what the sidebar stored.
            if schema.count >= 32 { return schema }
        }
        if let pinned = pinnedDatabaseId, !pinned.isEmpty { return pinned }
        if let last = lastDatabaseId, !last.isEmpty { return last }
        if let only = databaseByName.values.first { return only }
        throw EngineError.message("No D1 database selected. Set the database ID on the connection, or pick a database in the sidebar.")
    }

    private func querySQL(_ sql: String, databaseId: String, maxRows: Int) async throws -> EngineQueryResult {
        let start = DispatchTime.now()
        let url = try apiURL("d1/database/\(databaseId)/query")
        let json = try await request(url, method: "POST", body: ["sql": sql])
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        return Self.parseQueryResult(json, maxRows: maxRows, executionMs: ms)
    }

    private func apiURL(_ path: String) throws -> URL {
        let encodedAccount = accountId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? accountId
        guard let url = URL(string: "https://api.cloudflare.com/client/v4/accounts/\(encodedAccount)/\(path)") else {
            throw EngineError.message("Invalid D1 API URL")
        }
        return url
    }

    private func request(_ url: URL, method: String, body: [String: Any]?) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let success = json["success"] as? Bool, success == false {
            let errors = json["errors"] as? [[String: Any]] ?? []
            let message = errors.compactMap { $0["message"] as? String }.joined(separator: "; ")
            throw EngineError.message(message.isEmpty ? "D1 request failed (HTTP \(http?.statusCode ?? 0))" : message)
        }
        if let status = http?.statusCode, status >= 400 {
            let text = String(data: data, encoding: .utf8) ?? "HTTP \(status)"
            throw EngineError.message(text)
        }
        return json
    }

    private static func parseQueryResult(_ json: [String: Any], maxRows: Int, executionMs: Double) -> EngineQueryResult {
        let batches = json["result"] as? [[String: Any]] ?? []
        // Use the last batch that produced rows (same as SQLite multi-statement behavior).
        var columns: [String] = []
        var rows: [[String?]] = []
        var truncated = false
        var changes: Int?
        for batch in batches {
            if let meta = batch["meta"] as? [String: Any] {
                if let c = meta["changes"] as? Int { changes = c }
                else if let c = meta["changes"] as? Double { changes = Int(c) }
            }
            guard let records = batch["results"] as? [[String: Any]], !records.isEmpty else { continue }
            var keys: [String] = []
            var seen = Set<String>()
            for rec in records {
                for key in rec.keys where !seen.contains(key) {
                    seen.insert(key)
                    keys.append(key)
                }
            }
            columns = keys
            rows = []
            for (i, rec) in records.enumerated() {
                if i >= maxRows { truncated = true; break }
                rows.append(keys.map { stringifyJSON(rec[$0]) })
            }
        }
        return EngineQueryResult(
            columns: columns,
            rows: rows,
            executionMs: executionMs,
            truncated: truncated,
            commandTag: columns.isEmpty ? changes : nil
        )
    }

    private static func stringifyJSON(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value),
           let s = String(data: data, encoding: .utf8) {
            return s
        }
        return String(describing: value)
    }
}
