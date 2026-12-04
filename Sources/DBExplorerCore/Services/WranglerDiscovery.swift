import Foundation

/// Reads the local Cloudflare Wrangler CLI login cache so D1 connections can
/// pick up the account id (and OAuth token) without retyping them.
public struct WranglerAccount: Equatable {
    public var accountId: String
    public var accountName: String?
    public var oauthToken: String?
    public var tokenExpired: Bool

    public init(accountId: String, accountName: String? = nil, oauthToken: String? = nil, tokenExpired: Bool = false) {
        self.accountId = accountId
        self.accountName = accountName
        self.oauthToken = oauthToken
        self.tokenExpired = tokenExpired
    }
}

public enum WranglerDiscovery {
    public static func detect() -> WranglerAccount? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let jsonPaths = [
            home.appendingPathComponent(".wrangler/cache/wrangler-account.json"),
            home.appendingPathComponent(".config/.wrangler/cache/wrangler-account.json"),
        ]
        var accountId: String?
        var accountName: String?
        for url in jsonPaths {
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let account = obj["account"] as? [String: Any] ?? obj
            if let id = account["id"] as? String, !id.isEmpty {
                accountId = id
                accountName = account["name"] as? String
                break
            }
        }

        let tomlPaths = [
            home.appendingPathComponent(".wrangler/config/default.toml"),
            home.appendingPathComponent(".config/.wrangler/config/default.toml"),
            home.appendingPathComponent(".config/wrangler/config/default.toml"),
        ]
        var token: String?
        var expired = false
        for url in tomlPaths {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            if token == nil {
                token = tomlString(text, key: "oauth_token")
            }
            if let exp = tomlString(text, key: "expiration_time"),
               let date = parseDate(exp),
               date < Date() {
                expired = true
            }
            if token != nil { break }
        }

        guard let accountId, !accountId.isEmpty else { return nil }
        return WranglerAccount(accountId: accountId, accountName: accountName, oauthToken: token, tokenExpired: expired)
    }

    private static func tomlString(_ text: String, key: String) -> String? {
        // oauth_token = "..."  or  expiration_time = 2026-01-01T00:00:00.000Z
        let quoted = try? NSRegularExpression(pattern: "^\\s*\(key)\\s*=\\s*\"([^\"]*)\"", options: [.anchorsMatchLines])
        if let quoted,
           let match = quoted.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            return String(text[range])
        }
        let bare = try? NSRegularExpression(pattern: "^\\s*\(key)\\s*=\\s*([^\\s#]+)", options: [.anchorsMatchLines])
        if let bare,
           let match = bare.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            return String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return nil
    }

    private static func parseDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: raw)
    }
}
