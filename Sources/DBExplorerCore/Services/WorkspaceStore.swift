import Foundation

/// Persists open tabs (drafts) across launches, ported from veloxdb's
/// `query-workspace-persistence.ts`.
public enum WorkspaceStore {
    private struct Snapshot: Codable {
        var tabs: [PersistedTab]
        var activeTabId: UUID?
    }

    private struct PersistedTab: Codable {
        var id: UUID
        var profileId: UUID
        var title: String
        var text: String
        var kind: QueryTab.Kind
        var database: String?
        var collection: String?
    }

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kakia DB", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("workspace.json")
    }

    public static func save(tabs: [QueryTab], activeTabId: UUID?) {
        let snapshot = Snapshot(
            tabs: tabs.map {
                PersistedTab(id: $0.id, profileId: $0.profileId, title: $0.title, text: $0.text, kind: $0.kind, database: $0.database, collection: $0.collection)
            },
            activeTabId: activeTabId
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    public static func load() -> (tabs: [QueryTab], activeTabId: UUID?) {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return ([], nil)
        }
        let tabs = snapshot.tabs.map {
            QueryTab(id: $0.id, profileId: $0.profileId, title: $0.title, text: $0.text, kind: $0.kind, database: $0.database, collection: $0.collection)
        }
        return (tabs, snapshot.activeTabId)
    }
}
