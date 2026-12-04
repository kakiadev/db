import Foundation
import BSON

public enum JSONToBSON {
    public static func parse(_ jsonString: String) throws -> Document {
        return try BSONFormatter.fromJSON(jsonString)
    }

    public static func parseArray(_ jsonString: String) throws -> [Document] {
        let clean = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty || clean == "[]" {
            return []
        }
        guard let data = clean.data(using: .utf8) else {
            throw NSError(domain: "JSONToBSON", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 string"])
        }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if let arr = jsonObject as? [[String: Any]] {
            return arr.map { BSONFormatter.convertDictToDocument($0) }
        } else if let dict = jsonObject as? [String: Any] {
            return [BSONFormatter.convertDictToDocument(dict)]
        }
        return []
    }
}

public enum BSONFormatter {
    /// Pretty formats a Document as JSON string
    public static func documentToPrettyJson(_ document: Document) -> String {
        return formatValue(document, indentLevel: 0)
    }

    public static func toPrettyJSON(_ document: Document) -> String {
        return documentToPrettyJson(document)
    }

    /// Converts a Document to a single-line JSON string
    public static func toCompactJSON(_ document: Document) -> String {
        return formatValueCompact(document)
    }

    /// Extracts string ID representation from a document
    public static func extractDocumentId(_ doc: Document) -> String {
        if let oid = doc["_id"] as? ObjectId {
            return oid.hexString
        } else if let str = doc["_id"] as? String {
            return str
        } else if let int = doc["_id"] as? Int {
            return "\(int)"
        } else if let int32 = doc["_id"] as? Int32 {
            return "\(int32)"
        } else if let value = doc["_id"] {
            return "\(value)"
        }
        return UUID().uuidString
    }

    /// Extracts key-value-type triplets for inspector
    public static func extractKeyValues(_ doc: Document) -> [(key: String, value: String, type: String)] {
        var kvs: [(key: String, value: String, type: String)] = []
        for key in doc.keys {
            let val = doc[key]
            let valStr = displayString(for: val)
            let typeStr = typeName(for: val)
            kvs.append((key: key, value: valStr, type: typeStr))
        }
        return kvs
    }

    /// Extracts unique top-level keys across an array of documents
    public static func extractFlatKeys(_ docs: [Document]) -> [String] {
        var keySet = Set<String>()
        var keysOrdered: [String] = []

        if docs.contains(where: { $0.keys.contains("_id") }) {
            keysOrdered.append("_id")
            keySet.insert("_id")
        }

        for doc in docs {
            for key in doc.keys {
                if !keySet.contains(key) {
                    keySet.insert(key)
                    keysOrdered.append(key)
                }
            }
        }
        return keysOrdered
    }

    public static func extractSchemaColumns(from docs: [Document]) -> [String] {
        return extractFlatKeys(docs)
    }

    /// Parses JSON String into a BSON Document
    public static func fromJSON(_ jsonString: String) throws -> Document {
        let clean = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty || clean == "{}" {
            return Document()
        }
        guard let data = clean.data(using: .utf8) else {
            throw NSError(domain: "BSONFormatter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 string"])
        }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if let dict = jsonObject as? [String: Any] {
            return convertDictToDocument(dict)
        } else if let arr = jsonObject as? [Any] {
            return convertArrayToDocument(arr)
        } else {
            throw NSError(domain: "BSONFormatter", code: 2, userInfo: [NSLocalizedDescriptionKey: "JSON root must be an Object or Array"])
        }
    }

    /// Formats a single primitive value for display in table cells
    public static func displayString(for value: (any Primitive)?) -> String {
        guard let value = value else { return "null" }
        switch value {
        case let oid as ObjectId:
            return "ObjectId(\"\(oid.hexString)\")"
        case let str as String:
            return "\"\(str)\""
        case let int as Int:
            return "\(int)"
        case let int32 as Int32:
            return "\(int32)"
        case let double as Double:
            return "\(double)"
        case let bool as Bool:
            return bool ? "true" : "false"
        case is Null:
            return "null"
        case let date as Date:
            let formatter = ISO8601DateFormatter()
            return "ISODate(\"\(formatter.string(from: date))\")"
        case let binary as Binary:
            return "BinData(\(binary.subType), \(binary.count)B)"
        case let doc as Document:
            if doc.isArray {
                return "[\(doc.count) items]"
            } else {
                return "{\(doc.count) fields}"
            }
        default:
            return "\(value)"
        }
    }

    /// Returns human readable type string for a value
    public static func typeName(for value: (any Primitive)?) -> String {
        guard let value = value else { return "Null" }
        switch value {
        case is ObjectId: return "ObjectId"
        case is String: return "String"
        case is Int, is Int32: return "Int"
        case is Double: return "Double"
        case is Bool: return "Bool"
        case is Date: return "Date"
        case is Binary: return "Binary"
        case let doc as Document:
            return doc.isArray ? "Array" : "Object"
        case is Null: return "Null"
        default: return "Primitive"
        }
    }

    // MARK: - Private Pretty Formatter

    private static func formatValue(_ value: (any Primitive)?, indentLevel: Int) -> String {
        guard let value = value else { return "null" }
        let indent = String(repeating: "  ", count: indentLevel)
        let nextIndent = String(repeating: "  ", count: indentLevel + 1)

        switch value {
        case let oid as ObjectId:
            return "{\n\(nextIndent)\"$oid\": \"\(oid.hexString)\"\n\(indent)}"
        case let str as String:
            return escapeJsonString(str)
        case let int as Int:
            return "\(int)"
        case let int32 as Int32:
            return "\(int32)"
        case let double as Double:
            return "\(double)"
        case let bool as Bool:
            return bool ? "true" : "false"
        case is Null:
            return "null"
        case let date as Date:
            let formatter = ISO8601DateFormatter()
            return "{\n\(nextIndent)\"$date\": \"\(formatter.string(from: date))\"\n\(indent)}"
        case let bin as Binary:
            return "{\n\(nextIndent)\"$binary\": \"\(bin.data.base64EncodedString())\"\n\(indent)}"
        case let doc as Document:
            if doc.isArray {
                let items = doc.values
                if items.isEmpty { return "[]" }
                let formatted = items.map { "\(nextIndent)\(formatValue($0, indentLevel: indentLevel + 1))" }
                return "[\n" + formatted.joined(separator: ",\n") + "\n\(indent)]"
            } else {
                let keys = doc.keys
                if keys.isEmpty { return "{}" }
                let formatted = keys.map { key -> String in
                    let valStr = formatValue(doc[key], indentLevel: indentLevel + 1)
                    return "\(nextIndent)\(escapeJsonString(key)): \(valStr)"
                }
                return "{\n" + formatted.joined(separator: ",\n") + "\n\(indent)}"
            }
        default:
            return "\"\(value)\""
        }
    }

    private static func formatValueCompact(_ value: (any Primitive)?) -> String {
        guard let value = value else { return "null" }
        switch value {
        case let oid as ObjectId:
            return "{\"$oid\":\"\(oid.hexString)\"}"
        case let str as String:
            return escapeJsonString(str)
        case let int as Int:
            return "\(int)"
        case let int32 as Int32:
            return "\(int32)"
        case let double as Double:
            return "\(double)"
        case let bool as Bool:
            return bool ? "true" : "false"
        case is Null:
            return "null"
        case let date as Date:
            let formatter = ISO8601DateFormatter()
            return "{\"$date\":\"\(formatter.string(from: date))\"}"
        case let doc as Document:
            if doc.isArray {
                return "[" + doc.values.map { formatValueCompact($0) }.joined(separator: ",") + "]"
            } else {
                return "{" + doc.keys.map { "\(escapeJsonString($0)):\(formatValueCompact(doc[$0]))" }.joined(separator: ",") + "}"
            }
        default:
            return "\"\(value)\""
        }
    }

    private static func escapeJsonString(_ str: String) -> String {
        let escaped = str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "\"\(escaped)\""
    }

    internal static func convertDictToDocument(_ dict: [String: Any]) -> Document {
        var doc = Document()
        for (key, val) in dict {
            if let nestedDict = val as? [String: Any] {
                if let oidHex = nestedDict["$oid"] as? String, let oid = ObjectId(oidHex) {
                    doc[key] = oid
                } else if let dateStr = nestedDict["$date"] as? String, let date = ISO8601DateFormatter().date(from: dateStr) {
                    doc[key] = date
                } else {
                    doc[key] = convertDictToDocument(nestedDict)
                }
            } else if let arr = val as? [Any] {
                doc[key] = convertArrayToDocument(arr)
            } else if let str = val as? String {
                if str.hasPrefix("$oid:"), let oid = ObjectId(String(str.dropFirst(5))) {
                    doc[key] = oid
                } else {
                    doc[key] = str
                }
            } else if let num = val as? NSNumber {
                if CFGetTypeID(num) == CFBooleanGetTypeID() {
                    doc[key] = num.boolValue
                } else if num.stringValue.contains(".") {
                    doc[key] = num.doubleValue
                } else {
                    doc[key] = num.intValue
                }
            } else if val is NSNull {
                doc[key] = Null()
            }
        }
        return doc
    }

    internal static func convertArrayToDocument(_ arr: [Any]) -> Document {
        var doc = Document()
        for (index, val) in arr.enumerated() {
            let key = "\(index)"
            if let nestedDict = val as? [String: Any] {
                doc[key] = convertDictToDocument(nestedDict)
            } else if let nestedArr = val as? [Any] {
                doc[key] = convertArrayToDocument(nestedArr)
            } else if let str = val as? String {
                doc[key] = str
            } else if let num = val as? NSNumber {
                if CFGetTypeID(num) == CFBooleanGetTypeID() {
                    doc[key] = num.boolValue
                } else if num.stringValue.contains(".") {
                    doc[key] = num.doubleValue
                } else {
                    doc[key] = num.intValue
                }
            } else if val is NSNull {
                doc[key] = Null()
            }
        }
        return doc
    }
}
