import Foundation

/// ClickHouse engine over the HTTP interface (`FORMAT JSON`).
/// Ported from veloxdb `engines/clickhouse.rs`.
public final class ClickHouseEngine: DatabaseEngine {
    public let engineType: EngineType = .clickhouse
    private let config: EngineConnectionConfig
    private var baseURL: URL?

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    public func connect() async throws {
        let scheme = config.sslMode == .require ? "https" : "http"
        let host = config.host.isEmpty ? "127.0.0.1" : config.host
        let port = config.port == 0 ? 8123 : config.port
        guard let url = URL(string: "\(scheme)://\(host):\(port)/") else {
            throw EngineError.message("Invalid ClickHouse URL")
        }
        baseURL = url
        _ = try await pingBody()
    }

    public func disconnect() async {
        baseURL = nil
    }

    public func ping() async throws {
        _ = try await pingBody()
    }

    private func pingBody() async throws -> String {
        try await post(sql: "SELECT 1")
    }

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        guard baseURL != nil else { throw EngineError.notConnected }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()
        let isQuery = upper.hasPrefix("SELECT") || upper.hasPrefix("SHOW") || upper.hasPrefix("DESCRIBE") || upper.hasPrefix("DESC") || upper.hasPrefix("EXISTS") || upper.hasPrefix("EXPLAIN") || upper.hasPrefix("WITH")
        if !isQuery && !allowWrite {
            throw EngineError.message("Write statements require confirmation (allowWrite).")
        }
        let start = DispatchTime.now()
        let capped = SQLSupport.cappedSelect(trimmed, maxRows: maxRows)
        let sql = isQuery ? (capped.hasSuffix(";") ? String(capped.dropLast()) : capped) + "\nFORMAT JSON" : trimmed
        let body = try await post(sql: sql)
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        if !isQuery {
            return EngineQueryResult(columns: [], rows: [], executionMs: ms, commandTag: 0)
        }
        return try Self.parseJSON(body, maxRows: maxRows, executionMs: ms)
    }

    public func listSchemas() async throws -> [String] {
        let result = try await runQuery("SELECT name FROM system.databases ORDER BY name", maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { $0.first ?? nil }
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        let s = schema.replacingOccurrences(of: "'", with: "''")
        let result = try await runQuery("SELECT name, engine FROM system.tables WHERE database = '\(s)' AND is_temporary = 0 ORDER BY name", maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            return EngineTableInfo(
                schema: schema,
                name: name,
                kind: (row[safe: 1] ?? nil) ?? "table",
                previewQuery: "SELECT * FROM \(SQLSupport.quoteIdent(schema)).\(SQLSupport.quoteIdent(name)) LIMIT \(DatabaseEngineDefaults.maxRows)"
            )
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let s = schema.replacingOccurrences(of: "'", with: "''")
        let t = table.replacingOccurrences(of: "'", with: "''")
        let result = try await runQuery("SELECT name, type FROM system.columns WHERE database = '\(s)' AND table = '\(t)' ORDER BY position", maxRows: 10_000, allowWrite: false)
        return result.rows.compactMap { row in
            guard let name = row[safe: 0] ?? nil else { return nil }
            return EngineColumnInfo(tableSchema: schema, tableName: table, columnName: name, dataType: (row[safe: 1] ?? nil) ?? "", isNullable: true)
        }
    }

    private func post(sql: String) async throws -> String {
        guard let baseURL else { throw EngineError.notConnected }
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        let database = config.database.isEmpty ? "default" : config.database
        comps?.queryItems = [
            URLQueryItem(name: "database", value: database),
            URLQueryItem(name: "default_format", value: "JSON"),
        ]
        guard let url = comps?.url else { throw EngineError.message("Invalid ClickHouse URL") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(sql.utf8)
        request.timeoutInterval = 60
        if !config.user.isEmpty {
            request.setValue(config.user, forHTTPHeaderField: "X-ClickHouse-User")
        }
        if !config.password.isEmpty {
            request.setValue(config.password, forHTTPHeaderField: "X-ClickHouse-Key")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let text = String(data: data, encoding: .utf8) ?? ""
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw EngineError.message(text.isEmpty ? "ClickHouse HTTP \(http.statusCode)" : text)
        }
        return text
    }

    private static func parseJSON(_ body: String, maxRows: Int, executionMs: Double) throws -> EngineQueryResult {
        guard let data = body.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw EngineError.message(body.isEmpty ? "Empty ClickHouse response" : body)
        }
        var columns: [String] = []
        if let meta = obj["meta"] as? [[String: Any]] {
            columns = meta.compactMap { $0["name"] as? String }
        }
        var rows: [[String?]] = []
        var truncated = false
        if let dataRows = obj["data"] as? [[String: Any]] {
            for (i, rec) in dataRows.enumerated() {
                if i >= maxRows { truncated = true; break }
                rows.append(columns.map { key in stringifyJSON(rec[key]) })
            }
        }
        return EngineQueryResult(columns: columns, rows: rows, executionMs: executionMs, truncated: truncated)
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
