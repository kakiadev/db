import Foundation
import AppKit

/// Export query results to CSV or JSON, ported from veloxdb's `results-export.ts`.
public enum ResultsExport {
    public static func csv(from result: EngineQueryResult) -> String {
        func escape(_ value: String?) -> String {
            guard let value else { return "" }
            if value.contains(",") || value.contains("\"") || value.contains("\n") {
                return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return value
        }
        var lines: [String] = [result.columns.map { escape($0) }.joined(separator: ",")]
        for row in result.rows {
            lines.append(row.map { escape($0) }.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    public static func json(from result: EngineQueryResult) -> String {
        let objects: [[String: Any]] = result.rows.map { row in
            var obj: [String: Any] = [:]
            for (i, col) in result.columns.enumerated() {
                if i < row.count, let value = row[i] {
                    obj[col] = value
                } else {
                    obj[col] = NSNull()
                }
            }
            return obj
        }
        guard JSONSerialization.isValidJSONObject(objects),
              let data = try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    /// Present a save panel and write the given contents.
    @MainActor
    public static func save(filename: String, contents: String, uti: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.canCreateDirectories = true
        panel.allowedContentTypes = []
        if panel.runModal() == .OK, let url = panel.url {
            try? contents.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
