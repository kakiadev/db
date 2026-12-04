import Foundation

/// LibSQL / Turso remote engine over the HTTP `/v2/pipeline` API.
/// Ported from veloxdb `engines/libsql.rs`. Local files should use SQLiteEngine.
public final class LibSQLEngine: DatabaseEngine {
    public let engineType: EngineType
    private let config: EngineConnectionConfig
    private var pipelineURL: URL?
    private var token: String = ""

    public init(config: EngineConnectionConfig) {
        self.config = config
        self.engineType = config.engine
    }

    public func connect() async throws {
        if let path = config.filePath, !path.isEmpty {
            throw EngineError.message("Local LibSQL files are opened with the SQLite engine. Pick SQLite and choose the file.")
        }
        let host = config.host.isEmpty ? (config.rawURI.flatMap { URL(string: $0)?.host } ?? "") : config.host
        guard !host.isEmpty else {
            throw EngineError.message("Missing LibSQL / Turso host")
        }
        let scheme = config.sslMode == .disable ? "http" : "https"
        let portPart = (config.port == 0 || config.port == 443 || config.port == 80) ? "" : ":\(config.port)"
        guard let url = URL(string: "\(scheme)://\(host)\(portPart)/v2/pipeline") else {
            throw EngineError.message("Invalid LibSQL / Turso URL")
        }
        pipelineURL = url
        token = config.password
        _ = try await execute("SELECT 1")
    }

    public func disconnect() async {
        pipelineURL = nil
    }

    public func ping() async throws {
        _ = try await execute("SELECT 1")
    }

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        guard pipelineURL != nil else { throw EngineError.notConnected }
        if !allowWrite && !SQLSupport.isReadOnly(text) {
            throw EngineError.message("Write statements require confirmation (allowWrite).")
        }
        let start = DispatchTime.now()
        let result = try await execute(SQLSupport.cappedSelect(text, maxRows: maxRows))
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        return Self.parse(result, maxRows: maxRows, executionMs: ms)
    }

    public func listSchemas() async throws -> [String] { ["main"] }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        let result = try await runQuery(
            "SELECT name, type FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' ORDER BY name",
            maxRows: 10_000, allowWrite: false
        )
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            let kind = (row[safe: 1] ?? nil) ?? "table"
            return EngineTableInfo(schema: schema, name: name, kind: kind, previewQuery: "SELECT * FROM \(SQLSupport.quoteIdent(name)) LIMIT \(DatabaseEngineDefaults.maxRows)")
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
        let result = try await runQuery("PRAGMA table_info(\"\(escaped)\")", maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { row in
            guard let name = row[safe: 1] ?? nil else { return nil }
            let type = (row[safe: 2] ?? nil) ?? ""
            let notNull = (row[safe: 3] ?? nil) == "1"
            let pk = Int((row.indices.contains(5) ? row[5] : nil) ?? "0") ?? 0
            return EngineColumnInfo(tableSchema: schema, tableName: table, columnName: name, dataType: type, isNullable: !notNull, isPrimaryKey: pk > 0)
        }
    }

    private func execute(_ sql: String) async throws -> [String: Any] {
        guard let pipelineURL else { throw EngineError.notConnected }
        let payload: [String: Any] = [
            "requests": [
                ["type": "execute", "stmt": ["sql": sql]],
                ["type": "close"],
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        var request = URLRequest(url: pipelineURL)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let text = String(data: data, encoding: .utf8) ?? ""
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw EngineError.message(text.isEmpty ? "LibSQL HTTP \(http.statusCode)" : text)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw EngineError.message("Invalid LibSQL JSON response")
        }
        if let results = json["results"] as? [[String: Any]], let first = results.first {
            if (first["type"] as? String) == "error" {
                let msg = ((first["error"] as? [String: Any])?["message"] as? String) ?? "LibSQL error"
                throw EngineError.message(msg)
            }
            if let responseObj = first["response"] as? [String: Any],
               let result = responseObj["result"] as? [String: Any] {
                return result
            }
        }
        return json
    }

    private static func parse(_ result: [String: Any], maxRows: Int, executionMs: Double) -> EngineQueryResult {
        var columns: [String] = []
        if let cols = result["cols"] as? [[String: Any]] {
            columns = cols.compactMap { $0["name"] as? String }
        }
        var rows: [[String?]] = []
        var truncated = false
        if let items = result["rows"] as? [Any] {
            for (i, item) in items.enumerated() {
                if i >= maxRows { truncated = true; break }
                guard let cells = item as? [Any] else { continue }
                var row: [String?] = []
                for cell in cells {
                    if let obj = cell as? [String: Any] {
                        let typ = obj["type"] as? String ?? "null"
                        if typ == "null" {
                            row.append(nil)
                        } else if let s = obj["value"] as? String {
                            row.append(s)
                        } else if let v = obj["value"] {
                            row.append(String(describing: v))
                        } else {
                            row.append(nil)
                        }
                    } else {
                        row.append(String(describing: cell))
                    }
                }
                rows.append(row)
            }
        }
        let affected = result["affected_row_count"] as? Int
        return EngineQueryResult(columns: columns, rows: rows, executionMs: executionMs, truncated: truncated, commandTag: columns.isEmpty ? affected : nil)
    }
}
