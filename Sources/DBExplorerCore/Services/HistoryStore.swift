import Foundation

/// One executed query, ported from veloxdb's query history feature.
public struct QueryHistoryEntry: Identifiable, Codable, Hashable {
    public var id: UUID
    public var profileId: UUID
    public var engine: EngineType
    public var text: String
    public var executedAt: Date
    public var executionMs: Double
    public var rowCount: Int
    public var isError: Bool
    public var isFavorite: Bool

    public init(id: UUID = UUID(), profileId: UUID, engine: EngineType, text: String, executedAt: Date = Date(), executionMs: Double, rowCount: Int, isError: Bool, isFavorite: Bool = false) {
        self.id = id
        self.profileId = profileId
        self.engine = engine
        self.text = text
        self.executedAt = executedAt
        self.executionMs = executionMs
        self.rowCount = rowCount
        self.isError = isError
        self.isFavorite = isFavorite
    }
}

/// JSON-file-backed query history + favorites, persisted under
/// ~/Library/Application Support/Kakia DB/.
@MainActor
public final class HistoryStore: ObservableObject {
    public static let shared = HistoryStore()

    @Published public private(set) var entries: [QueryHistoryEntry] = []

    private let maxEntries = 200
    private let maxTextChars = 8_000

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kakia DB", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("query-history.json")
    }

    private init() {
        load()
    }

    public func record(profileId: UUID, engine: EngineType, text: String, executionMs: Double, rowCount: Int, isError: Bool) {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.count > maxTextChars {
            trimmed = String(trimmed.prefix(maxTextChars))
        }
        // Collapse consecutive duplicates of the same query on the same connection.
        if let last = entries.first, last.text == trimmed, last.profileId == profileId, !isError {
            entries.removeFirst()
        }
        entries.insert(QueryHistoryEntry(
            profileId: profileId, engine: engine, text: trimmed,
            executionMs: executionMs, rowCount: rowCount, isError: isError
        ), at: 0)
        if entries.count > maxEntries {
            let favorites = entries.filter { $0.isFavorite }
            var rest = entries.filter { !$0.isFavorite }
            rest = Array(rest.prefix(max(0, maxEntries - favorites.count)))
            entries = (favorites + rest).sorted { $0.executedAt > $1.executedAt }
        }
        save()
    }

    public func toggleFavorite(_ entry: QueryHistoryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].isFavorite.toggle()
        save()
    }

    public func remove(_ entry: QueryHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    public func clear() {
        entries.removeAll()
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([QueryHistoryEntry].self, from: data) else { return }
        entries = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
