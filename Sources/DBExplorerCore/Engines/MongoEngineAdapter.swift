import Foundation
import BSON
import MongoKitten

/// MongoDB engine adapter over the existing MongoKitten-based `MongoService`.
/// Query language (ported from veloxdb's mongo engine, simplified):
///   db.<collection>.find(<filter json>)           — query documents
///   db.<collection>.aggregate(<pipeline json>)    — run an aggregation pipeline
///   db.<collection>.count(<filter json>)          — count documents
public final class MongoEngineAdapter: DatabaseEngine {
    public let engineType: EngineType = .mongodb
    private let config: EngineConnectionConfig
    private let service = MongoService()

    public init(config: EngineConnectionConfig) {
        self.config = config
    }

    private var uri: String {
        config.rawURI ?? "mongodb://\(config.host):\(config.port)/\(config.database)"
    }

    public func connect() async throws {
        try await service.connect(uri: uri)
    }

    public func disconnect() async {
        await service.disconnect()
    }

    public func ping() async throws {
        _ = try await service.listDatabases()
    }

    // MARK: - Query

    private struct ParsedMongoQuery {
        var collection: String
        var method: String
        var argument: String
    }

    /// Parse `db.<collection>.<method>(<argument>)` tolerating nested braces/parens.
    private func parseQuery(_ text: String) throws -> ParsedMongoQuery {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("db."),
              let openParen = trimmed.firstIndex(of: "("),
              trimmed.hasSuffix(")") else {
            throw EngineError.message("MongoDB queries look like: db.<collection>.find({...}), .aggregate([...]) or .count({...})")
        }
        let head = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 3)..<openParen])
        guard let dot = head.lastIndex(of: ".") else {
            throw EngineError.message("MongoDB queries look like: db.<collection>.find({...})")
        }
        let collection = String(head[head.startIndex..<dot])
        let method = String(head[head.index(after: dot)...]).lowercased()
        let argument = String(trimmed[trimmed.index(after: openParen)..<trimmed.index(before: trimmed.endIndex)])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collection.isEmpty else {
            throw EngineError.message("Missing collection name in query")
        }
        return ParsedMongoQuery(collection: collection, method: method, argument: argument)
    }

    public func runQuery(_ text: String, maxRows: Int, allowWrite: Bool) async throws -> EngineQueryResult {
        let start = DispatchTime.now()
        let parsed = try parseQuery(text)
        let database = config.database.isEmpty ? try await firstDatabaseName() : config.database

        switch parsed.method {
        case "find":
            let filter = parsed.argument.isEmpty ? "{}" : parsed.argument
            let result = try await service.queryCollection(
                databaseName: database, collectionName: parsed.collection,
                filterJson: filter, sortJson: "", skip: 0, limit: maxRows + 1
            )
            var docs = result.documents
            let truncated = docs.count > maxRows
            if truncated { docs = Array(docs.prefix(maxRows)) }
            let ms = Self.elapsedMs(since: start)
            return Self.documentsToResult(docs, executionMs: ms, truncated: truncated)

        case "aggregate":
            let result = try await service.aggregate(
                databaseName: database, collectionName: parsed.collection,
                pipelineJson: parsed.argument.isEmpty ? "[]" : parsed.argument
            )
            var docs = result.documents
            let truncated = docs.count > maxRows
            if truncated { docs = Array(docs.prefix(maxRows)) }
            let ms = Self.elapsedMs(since: start)
            return Self.documentsToResult(docs, executionMs: ms, truncated: truncated)

        case "count", "countdocuments":
            let filter = parsed.argument.isEmpty ? "{}" : parsed.argument
            let result = try await service.queryCollection(
                databaseName: database, collectionName: parsed.collection,
                filterJson: filter, sortJson: "", skip: 0, limit: 0
            )
            let ms = Self.elapsedMs(since: start)
            return EngineQueryResult(columns: ["count"], rows: [[String(result.totalCount)]], executionMs: ms)

        default:
            throw EngineError.message("Unsupported MongoDB method '\(parsed.method)'. Use find, aggregate or count.")
        }
    }

    private func firstDatabaseName() async throws -> String {
        let dbs = try await service.listDatabases()
        guard let name = dbs.first(where: { !["admin", "config", "local"].contains($0.name) })?.name ?? dbs.first?.name else {
            throw EngineError.message("No database found on this MongoDB server")
        }
        return name
    }

    static func documentsToResult(_ docs: [Document], executionMs: Double, truncated: Bool) -> EngineQueryResult {
        let columns = BSONFormatter.extractFlatKeys(docs)
        let rows: [[String?]] = docs.map { doc in
            let kvs = BSONFormatter.extractKeyValues(doc)
            return columns.map { col in kvs.first(where: { $0.key == col })?.value }
        }
        return EngineQueryResult(columns: columns, rows: rows, executionMs: executionMs, truncated: truncated)
    }

    private static func elapsedMs(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
    }

    // MARK: - Introspection

    public func listSchemas() async throws -> [String] {
        try await service.listDatabases().map { $0.name }
    }

    public func listTables(schema: String) async throws -> [EngineTableInfo] {
        try await service.listCollections(databaseName: schema).map { col in
            EngineTableInfo(
                schema: schema,
                name: col.name,
                kind: "collection",
                previewQuery: "db.\(col.name).find({})"
            )
        }
    }

    public func listColumns(schema: String, table: String) async throws -> [EngineColumnInfo] {
        let result = try await service.queryCollection(
            databaseName: schema, collectionName: table,
            filterJson: "{}", sortJson: "", skip: 0, limit: 20
        )
        var seen: [String: String] = [:] // column -> bson type
        for doc in result.documents {
            for kv in BSONFormatter.extractKeyValues(doc) {
                if seen[kv.key] == nil { seen[kv.key] = kv.type }
            }
        }
        return seen.keys.sorted().map {
            EngineColumnInfo(tableSchema: schema, tableName: table, columnName: $0, dataType: seen[$0] ?? "mixed", isNullable: true)
        }
    }
}
