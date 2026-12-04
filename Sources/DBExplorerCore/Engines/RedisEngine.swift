import Foundation
import Logging
import NIOCore
import NIOPosix
import RediStack

/// Redis engine over RediStack 1.6. Ported from veloxdb `engines/redis.rs`.
public final class RedisEngine: DatabaseEngine {
    public let engineType: EngineType = .redis
    private let config: EngineConnectionConfig
    private var connection: RedisConnection?

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    public func connect() async throws {
        do {
            let configuration = try RedisConnection.Configuration(
                hostname: config.host.isEmpty ? "localhost" : config.host,
                port: config.port == 0 ? 6379 : config.port,
                password: config.password.isEmpty ? nil : config.password,
                initialDatabase: Int(config.database)
            )
            connection = try await RedisConnection.make(configuration: configuration, boundEventLoop: NIORuntime.group.next()).get()
        } catch {
            throw EngineError.message(error.localizedDescription)
        }
    }

    public func disconnect() async {
        _ = try? await connection?.close().get()
        connection = nil
    }

    public func ping() async throws {
        guard let connection else { throw EngineError.notConnected }
        _ = try await connection.send(command: "PING", with: []).get()
    }

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        guard let connection else { throw EngineError.notConnected }
        let parts = Self.tokenize(text)
        guard let command = parts.first else {
            return EngineQueryResult.empty()
        }
        let args = parts.dropFirst().map { RESPValue(from: $0) }
        let start = DispatchTime.now()
        let value = try await connection.send(command: command.uppercased(), with: Array(args)).get()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        return Self.render(value, maxRows: maxRows, executionMs: ms)
    }

    public func listSchemas() async throws -> [String] {
        guard let connection else { throw EngineError.notConnected }
        do {
            let value = try await connection.send(command: "CONFIG", with: [RESPValue(from: "GET"), RESPValue(from: "databases")]).get()
            if case .array(let items) = value, items.count >= 2, let n = Int(items[1].string ?? "") {
                return (0..<n).map { "db\($0)" }
            }
        } catch {
            // CONFIG may be disabled.
        }
        return (0..<16).map { "db\($0)" }
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        guard let connection else { throw EngineError.notConnected }
        if let n = Int(schema.dropFirst(2)) { // "db12"
            _ = try? await connection.send(command: "SELECT", with: [RESPValue(from: String(n))]).get()
        }
        var cursor = "0"
        var prefixes = Set<String>()
        var keys: [String] = []
        for _ in 0..<20 {
            let value = try await connection.send(command: "SCAN", with: [RESPValue(from: cursor), RESPValue(from: "COUNT"), RESPValue(from: "200")]).get()
            guard case .array(let parts) = value, parts.count >= 2 else { break }
            cursor = parts[0].string ?? "0"
            if case .array(let scanned) = parts[1] {
                for item in scanned {
                    if let key = item.string {
                        keys.append(key)
                        let prefix = key.split(separator: ":", maxSplits: 1).first.map(String.init) ?? key
                        prefixes.insert(prefix)
                    }
                }
            }
            if cursor == "0" { break }
        }
        if prefixes.isEmpty {
            return keys.prefix(50).map {
                EngineTableInfo(schema: schema, name: $0, kind: "key", previewQuery: "GET \($0)")
            }
        }
        return prefixes.sorted().map { prefix in
            EngineTableInfo(schema: schema, name: prefix, kind: "keyspace", previewQuery: "SCAN 0 MATCH \(prefix):* COUNT 100")
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        [EngineColumnInfo(tableSchema: schema, tableName: table, columnName: "value", dataType: "string", isNullable: true)]
    }

    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        for ch in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private static func render(_ value: RESPValue, maxRows: Int, executionMs: Double) -> EngineQueryResult {
        switch value {
        case .null:
            return EngineQueryResult(columns: ["value"], rows: [[nil]], executionMs: executionMs)
        case .simpleString, .bulkString, .integer:
            return EngineQueryResult(columns: ["value"], rows: [[value.string]], executionMs: executionMs)
        case .error(let err):
            return EngineQueryResult(columns: ["error"], rows: [[err.message]], executionMs: executionMs)
        case .array(let items):
            var rows: [[String?]] = []
            var truncated = false
            for (i, item) in items.enumerated() {
                if i >= maxRows { truncated = true; break }
                rows.append([Self.scalar(item)])
            }
            return EngineQueryResult(columns: ["value"], rows: rows, executionMs: executionMs, truncated: truncated)
        }
    }

    private static func scalar(_ value: RESPValue) -> String? {
        switch value {
        case .null: return nil
        case .simpleString, .bulkString, .integer: return value.string
        case .error(let e): return e.message
        case .array(let items): return items.map { scalar($0) ?? "nil" }.joined(separator: ",")
        }
    }
}
