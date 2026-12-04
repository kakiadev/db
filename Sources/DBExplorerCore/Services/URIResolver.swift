import Foundation

public struct ResolvedMongoURI {
    public let originalUri: String
    public let normalizedUri: String
    public let targetDatabase: String?
    public let hosts: [String]
    public let isAtlasSRV: Bool
}

public enum URIResolver {
    /// Resolves `mongodb+srv://` to standard `mongodb://` multi-host URI with SSL & auth parameters
    public static func resolve(uri: String) -> ResolvedMongoURI {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.hasPrefix("mongodb+srv://") else {
            // Standard mongodb:// URI - extract target db if present
            let targetDb = extractDatabaseName(from: trimmed)
            return ResolvedMongoURI(
                originalUri: trimmed,
                normalizedUri: trimmed,
                targetDatabase: targetDb,
                hosts: [],
                isAtlasSRV: false
            )
        }

        // Parse mongodb+srv://
        var withoutScheme = String(trimmed.dropFirst("mongodb+srv://".count))

        // Split credentials & host
        var credentials: String? = nil
        if let atIndex = withoutScheme.lastIndex(of: "@") {
            credentials = String(withoutScheme[..<atIndex])
            withoutScheme = String(withoutScheme[withoutScheme.index(after: atIndex)...])
        }

        // Split host, path, and queries
        var hostPart = withoutScheme
        var queryPart: String? = nil
        var pathPart: String? = nil

        if let qIndex = hostPart.firstIndex(of: "?") {
            queryPart = String(hostPart[hostPart.index(after: qIndex)...])
            hostPart = String(hostPart[..<qIndex])
        }

        if let slashIndex = hostPart.firstIndex(of: "/") {
            pathPart = String(hostPart[hostPart.index(after: slashIndex)...])
            hostPart = String(hostPart[..<slashIndex])
        }

        let srvHostname = hostPart.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetDb = (pathPart?.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).flatMap { $0.isEmpty ? nil : $0 }

        // Perform DNS SRV lookup
        var resolvedHosts = resolveSRVRecords(for: srvHostname)
        if resolvedHosts.isEmpty {
            // Fallback: use default hostname with port 27017
            resolvedHosts = ["\(srvHostname):27017"]
        }

        // Query TXT records (replicaSet, authSource)
        let txtParams = resolveTXTRecords(for: srvHostname)

        // Merge query parameters (URI parameters override TXT records)
        var params: [String: String] = [
            "ssl": "true"
        ]
        for (k, v) in txtParams {
            params[k] = v
        }

        if let queryPart = queryPart {
            for item in queryPart.split(separator: "&") {
                let pair = item.split(separator: "=", maxSplits: 1)
                if pair.count == 2 {
                    params[String(pair[0])] = String(pair[1])
                } else if pair.count == 1 {
                    params[String(pair[0])] = "true"
                }
            }
        }

        // If authSource is still missing and user has credentials, default to admin for Atlas
        if credentials != nil && params["authSource"] == nil {
            params["authSource"] = "admin"
        }

        // Construct normalized mongodb:// URI
        let hostString = resolvedHosts.joined(separator: ",")
        let credPrefix = credentials.map { "\($0)@" } ?? ""
        let dbPath = targetDb != nil ? "/\(targetDb!)" : ""
        let queryString = params.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "&")
        let querySuffix = queryString.isEmpty ? "" : "?\(queryString)"

        let normalized = "mongodb://\(credPrefix)\(hostString)\(dbPath)\(querySuffix)"

        return ResolvedMongoURI(
            originalUri: trimmed,
            normalizedUri: normalized,
            targetDatabase: targetDb,
            hosts: resolvedHosts,
            isAtlasSRV: true
        )
    }

    public static func deriveName(from uri: String) -> String {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("localhost") || trimmed.contains("127.0.0.1") {
            return "Local MongoDB"
        }
        if let atIndex = trimmed.lastIndex(of: "@") {
            let hostPart = String(trimmed[trimmed.index(after: atIndex)...])
            let host = hostPart.components(separatedBy: "/").first?.components(separatedBy: "?").first ?? ""
            let mainHost = host.components(separatedBy: ".").first ?? host
            if !mainHost.isEmpty {
                return mainHost.capitalized
            }
        }
        if let db = extractDatabaseName(from: trimmed), !db.isEmpty {
            return "\(db.capitalized) Cluster"
        }
        return "MongoDB Connection"
    }

    private static func extractDatabaseName(from uri: String) -> String? {
        guard let url = URL(string: uri) else {
            // Fallback string extraction
            if let slashIndex = uri.range(of: "/", options: .backwards)?.lowerBound {
                let sub = String(uri[slashIndex...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let db = sub.components(separatedBy: "?").first
                return db?.isEmpty == false ? db : nil
            }
            return nil
        }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? nil : path
    }

    /// Queries DNS for SRV records using macOS /usr/bin/dig
    private static func resolveSRVRecords(for hostname: String) -> [String] {
        let srvName = "_mongodb._tcp.\(hostname)"
        let output = runProcess(executable: "/usr/bin/dig", arguments: ["+short", "SRV", srvName])
        var hosts: [String] = []

        for line in output.components(separatedBy: .newlines) {
            let parts = line.trimmingCharacters(in: .whitespaces).components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            // Format: Priority Weight Port Target
            if parts.count >= 4 {
                let port = parts[2]
                var target = parts[3]
                // Strip trailing dot
                if target.hasSuffix(".") {
                    target.removeLast()
                }
                if !target.isEmpty {
                    hosts.append("\(target):\(port)")
                }
            }
        }
        return hosts
    }

    /// Queries DNS for TXT records using macOS /usr/bin/dig
    private static func resolveTXTRecords(for hostname: String) -> [String: String] {
        let output = runProcess(executable: "/usr/bin/dig", arguments: ["+short", "TXT", hostname])
        var params: [String: String] = [:]

        for line in output.components(separatedBy: .newlines) {
            let clean = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"\t\r\n"))
            for item in clean.split(separator: "&") {
                let pair = item.split(separator: "=", maxSplits: 1)
                if pair.count == 2 {
                    params[String(pair[0])] = String(pair[1])
                }
            }
        }
        return params
    }

    private static func runProcess(executable: String, arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
