import Foundation

/// Shared helpers for the SQL-family engines.
enum SQLSupport {
    static func isReadOnly(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.split(whereSeparator: { $0.isWhitespace || $0 == "(" }).first else { return true }
        switch first.uppercased() {
        case "SELECT", "SHOW", "DESCRIBE", "DESC", "EXPLAIN", "WITH", "VALUES", "TABLE", "PRAGMA":
            return true
        default:
            return false
        }
    }

    static func quoteIdent(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func quoteIdent(_ name: String, engine: EngineType) -> String {
        switch engine {
        case .mysql:
            return "`" + name.replacingOccurrences(of: "`", with: "``") + "`"
        default:
            return quoteIdent(name)
        }
    }

    static func qualify(schema: String, table: String, engine: EngineType) -> String {
        let quotedTable = quoteIdent(table, engine: engine)
        switch engine {
        case .sqlite, .d1, .libsql, .turso:
            return quotedTable
        default:
            if schema.isEmpty || schema == "main" || schema == "default" {
                return quotedTable
            }
            return quoteIdent(schema, engine: engine) + "." + quotedTable
        }
    }

    static func sqlLiteral(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
    }

    /// Push the row cap into the database so engines do not download a giant result
    /// only to throw it away in Swift. Leaves PRAGMA/SHOW/EXPLAIN and explicit LIMIT alone.
    static func cappedSelect(_ sql: String, maxRows: Int) -> String {
        guard maxRows > 0 else { return sql }
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isReadOnly(trimmed) else { return sql }
        let upper = trimmed.uppercased()
        if upper.hasPrefix("PRAGMA") || upper.hasPrefix("SHOW") || upper.hasPrefix("DESCRIBE")
            || upper.hasPrefix("DESC ") || upper.hasPrefix("EXPLAIN") {
            return sql
        }
        if upper.hasPrefix("SELECT") || upper.hasPrefix("WITH") || upper.hasPrefix("TABLE") || upper.hasPrefix("VALUES") {
            if upper.contains(" LIMIT ") || upper.hasSuffix(" LIMIT") || upper.contains("\nLIMIT ") {
                return sql
            }
            var body = trimmed
            if body.hasSuffix(";") { body.removeLast() }
            return body + " LIMIT \(maxRows + 1)"
        }
        return sql
    }
}
