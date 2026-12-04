import Foundation
import SwiftUI

/// Multi-engine workspace view-model, ported from veloxdb's workspace + connections + queries stores.
@MainActor
public class WorkspaceViewModel: ObservableObject {
    // MARK: - Profiles & connections

    @Published public var savedProfiles: [ConnectionProfile] = []
    @Published public var connectedIds: Set<UUID> = []
    @Published public var connectingIds: Set<UUID> = []
    @Published public var connectionErrors: [UUID: String] = [:]
    @Published public var schemaTrees: [UUID: [SchemaNode]] = [:]
    @Published public var expandedNodes: Set<String> = []
    @Published public var loadingColumns: Set<String> = []
    @Published public var foreignKeys: [UUID: [ForeignKeyEdge]] = [:]

    // MARK: - Tabs

    @Published public var tabs: [QueryTab] = []
    @Published public var activeTabId: UUID?
    @Published public var statusMessage: String = "Ready"

    // MARK: - Dialogs / overlays

    @Published public var isShowingConnectionDialog: Bool = false
    @Published public var isShowingCommandPalette: Bool = false
    @Published public var isShowingHistory: Bool = false
    @Published public var editingProfile: ConnectionProfile?
    @Published public var pendingWriteTabId: UUID?

    // MARK: - Nested mongo browser (legacy document UI)

    public let mongoVM = ExplorerViewModel()

    private let manager = ConnectionManager.shared
    public let history = HistoryStore.shared

    private let profilesKey = "saved_kakia_db_profiles"
    private let legacyProfilesKey = "saved_mongo_profiles"

    public init() {
        loadProfiles()
        let snapshot = WorkspaceStore.load()
        // Only restore tabs whose profile still exists.
        let known = Set(savedProfiles.map { $0.id })
        tabs = snapshot.tabs.filter { known.contains($0.profileId) }
        if let id = snapshot.activeTabId, tabs.contains(where: { $0.id == id }) {
            activeTabId = id
        } else {
            activeTabId = tabs.first?.id
        }
    }

    public var activeTab: QueryTab? {
        guard let id = activeTabId else { return nil }
        return tabs.first(where: { $0.id == id })
    }

    public func profile(for id: UUID) -> ConnectionProfile? {
        savedProfiles.first(where: { $0.id == id })
    }

    public func isConnected(_ id: UUID) -> Bool { connectedIds.contains(id) }

    // MARK: - Profiles

    public func saveProfile(_ profile: ConnectionProfile, password: String?) {
        if let index = savedProfiles.firstIndex(where: { $0.id == profile.id }) {
            savedProfiles[index] = profile
        } else {
            savedProfiles.append(profile)
        }
        if let password, !password.isEmpty {
            KeychainStore.setPassword(password, for: profile.id)
        }
        persistProfiles()
    }

    public func deleteProfile(_ id: UUID) {
        Task { await disconnect(id) }
        savedProfiles.removeAll { $0.id == id }
        KeychainStore.deletePassword(for: id)
        tabs.removeAll { $0.profileId == id }
        if activeTabId != nil, !tabs.contains(where: { $0.id == activeTabId }) {
            activeTabId = tabs.first?.id
        }
        persistProfiles()
        persistWorkspace()
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(savedProfiles) {
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
    }

    private func loadProfiles() {
        if let data = UserDefaults.standard.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([ConnectionProfile].self, from: data), !decoded.isEmpty {
            savedProfiles = decoded
            return
        }
        // Migrate the pre-multi-engine mongo profile list.
        if let data = UserDefaults.standard.data(forKey: legacyProfilesKey),
           let decoded = try? JSONDecoder().decode([ConnectionProfile].self, from: data), !decoded.isEmpty {
            savedProfiles = decoded
            persistProfiles()
            return
        }
        savedProfiles = ConnectionProfile.defaultProfiles
    }

    // MARK: - Connect / disconnect

    public func connect(_ profile: ConnectionProfile) async {
        connectingIds.insert(profile.id)
        connectionErrors[profile.id] = nil
        statusMessage = "Connecting to \(profile.name)…"
        do {
            try await manager.connect(profile: profile)
            connectedIds.insert(profile.id)
            connectingIds.remove(profile.id)
            statusMessage = "Connected to \(profile.name)"
            await refreshSchema(profile.id)
        } catch {
            connectingIds.remove(profile.id)
            connectedIds.remove(profile.id)
            connectionErrors[profile.id] = error.localizedDescription
            statusMessage = "Connection failed: \(error.localizedDescription)"
        }
    }

    public func disconnect(_ id: UUID) async {
        await manager.disconnect(profileId: id)
        connectedIds.remove(id)
        schemaTrees[id] = nil
        foreignKeys[id] = nil
        statusMessage = "Disconnected."
    }

    public func refreshSchema(_ profileId: UUID) async {
        guard let engine = await manager.engine(for: profileId) else { return }
        do {
            let schemas = try await engine.listSchemas()
            var nodes: [SchemaNode] = []
            for schema in schemas {
                let tables = (try? await engine.listTables(schema: schema)) ?? []
                nodes.append(SchemaNode(profileId: profileId, name: schema, tables: tables))
            }
            schemaTrees[profileId] = nodes
            foreignKeys[profileId] = (try? await engine.foreignKeys()) ?? []
            if let first = nodes.first {
                expandedNodes.insert(first.id)
                expandedNodes.insert("profile.\(profileId.uuidString)")
            }
        } catch {
            connectionErrors[profileId] = error.localizedDescription
        }
    }

    public func loadColumns(profileId: UUID, schema: String, table: String) async {
        let key = "\(profileId.uuidString).\(schema).\(table)"
        guard !loadingColumns.contains(key) else { return }
        loadingColumns.insert(key)
        defer { loadingColumns.remove(key) }
        guard let engine = await manager.engine(for: profileId) else { return }
        let columns = (try? await engine.listColumns(schema: schema, table: table)) ?? []
        guard var nodes = schemaTrees[profileId],
              let idx = nodes.firstIndex(where: { $0.name == schema }) else { return }
        nodes[idx].columnsByTable[table] = columns
        schemaTrees[profileId] = nodes
    }

    public func toggleExpanded(_ id: String) {
        if expandedNodes.contains(id) {
            expandedNodes.remove(id)
        } else {
            expandedNodes.insert(id)
        }
    }

    // MARK: - Tabs

    @discardableResult
    public func newQueryTab(profileId: UUID, title: String? = nil, text: String = "", kind: QueryTab.Kind = .query, database: String? = nil, collection: String? = nil, autoSelectFirstRow: Bool = false) -> QueryTab {
        let profile = profile(for: profileId)
        let tab = QueryTab(
            profileId: profileId,
            title: title ?? (profile.map { "Query — \($0.name)" } ?? "Query"),
            text: text,
            kind: kind,
            database: database,
            collection: collection,
            autoSelectFirstRow: autoSelectFirstRow
        )
        tabs.append(tab)
        activeTabId = tab.id
        persistWorkspace()
        return tab
    }

    public func openRelatedRow(profileId: UUID, edge: ForeignKeyEdge, value: String, towardParent: Bool) {
        let engine = profile(for: profileId)?.engine ?? .postgres
        let schema = towardParent ? edge.toSchema : edge.fromSchema
        let table = towardParent ? edge.toTable : edge.fromTable
        let column = towardParent ? edge.toColumn : edge.fromColumn
        let qualified = SQLSupport.qualify(schema: schema, table: table, engine: engine)
        let sql = "SELECT * FROM \(qualified) WHERE \(SQLSupport.quoteIdent(column, engine: engine)) = \(SQLSupport.sqlLiteral(value)) LIMIT \(DatabaseEngineDefaults.maxRows)"
        let title = "\(table).\(column)=\(value)"
        newQueryTab(profileId: profileId, title: title, text: sql, database: schema, collection: table, autoSelectFirstRow: true)
        Task { await runActiveTab(allowWrite: false) }
    }

    public func openRelationship(profileId: UUID, edge: ForeignKeyEdge) {
        let engine = profile(for: profileId)?.engine ?? .postgres
        let child = SQLSupport.qualify(schema: edge.fromSchema, table: edge.fromTable, engine: engine)
        let parent = SQLSupport.qualify(schema: edge.toSchema, table: edge.toTable, engine: engine)
        let childCol = SQLSupport.quoteIdent(edge.fromColumn, engine: engine)
        let parentCol = SQLSupport.quoteIdent(edge.toColumn, engine: engine)
        let sql = "SELECT * FROM \(child) AS child JOIN \(parent) AS parent ON child.\(childCol) = parent.\(parentCol) LIMIT \(DatabaseEngineDefaults.maxRows)"
        let title = "\(edge.fromTable) → \(edge.toTable)"
        newQueryTab(profileId: profileId, title: title, text: sql, database: edge.fromSchema, collection: edge.fromTable)
        Task { await runActiveTab(allowWrite: false) }
    }

    public func openPreview(profileId: UUID, table: EngineTableInfo) {
        let title = "\(table.schema).\(table.name)"
        if let existing = tabs.first(where: { $0.profileId == profileId && $0.title == title && $0.kind == .query }) {
            activeTabId = existing.id
            return
        }
        newQueryTab(profileId: profileId, title: title, text: table.previewQuery, database: table.schema, collection: table.name)
        Task { await runActiveTab(allowWrite: false) }
    }

    public func openMongoBrowse(profileId: UUID, database: String, collection: String) {
        let title = "Browse \(database).\(collection)"
        if let existing = tabs.first(where: { $0.kind == .mongoBrowse && $0.database == database && $0.collection == collection && $0.profileId == profileId }) {
            activeTabId = existing.id
        } else {
            newQueryTab(profileId: profileId, title: title, kind: .mongoBrowse, database: database, collection: collection)
        }
        Task { await prepareMongoBrowse(profileId: profileId, database: database, collection: collection) }
    }

    public func openERDiagram(profileId: UUID) {
        let title = "ER — \(profile(for: profileId)?.name ?? "Diagram")"
        if let existing = tabs.first(where: { $0.kind == .erDiagram && $0.profileId == profileId }) {
            activeTabId = existing.id
            return
        }
        newQueryTab(profileId: profileId, title: title, kind: .erDiagram)
    }

    private func prepareMongoBrowse(profileId: UUID, database: String, collection: String) async {
        guard let profile = profile(for: profileId) else { return }
        if !mongoVM.isConnected || mongoVM.currentUri != profile.uri {
            await mongoVM.connect(uri: profile.uri)
        }
        await mongoVM.selectCollection(database: database, collection: collection)
    }

    public func closeTab(_ id: UUID) {
        tabs.removeAll { $0.id == id }
        if activeTabId == id {
            activeTabId = tabs.last?.id
        }
        persistWorkspace()
    }

    public func updateActiveText(_ text: String) {
        guard let id = activeTabId, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].text = text
    }

    public func persistWorkspace() {
        WorkspaceStore.save(tabs: tabs, activeTabId: activeTabId)
    }

    /// Keep the active result plus two recent ones. Result grids are 500×N strings.
    public func evictInactiveResults() {
        guard let active = activeTabId else { return }
        var kept = 0
        for i in tabs.indices.reversed() {
            if tabs[i].id == active { continue }
            if tabs[i].result != nil {
                kept += 1
                if kept > 2 {
                    tabs[i].result = nil
                }
            }
        }
    }

    // MARK: - Run query

    public func runActiveTab(allowWrite: Bool) async {
        guard let id = activeTabId, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[idx]
        guard tab.kind == .query else { return }
        guard connectedIds.contains(tab.profileId) else {
            tabs[idx].error = "Not connected. Connect this profile from the sidebar first."
            return
        }
        guard let engine = await manager.engine(for: tab.profileId) else {
            tabs[idx].error = "Not connected."
            return
        }

        tabs[idx].isRunning = true
        tabs[idx].error = nil
        tabs[idx].confirmWrite = false
        statusMessage = "Running query…"
        let text = tab.text
        let profileId = tab.profileId
        let engineType = profile(for: profileId)?.engine ?? .postgres

        do {
            let result = try await engine.runQuery(text, maxRows: DatabaseEngineDefaults.maxRows, allowWrite: allowWrite)
            if let i = tabs.firstIndex(where: { $0.id == id }) {
                tabs[i].result = result
                tabs[i].isRunning = false
                tabs[i].error = nil
            }
            history.record(profileId: profileId, engine: engineType, text: text, executionMs: result.executionMs, rowCount: result.rowCount, isError: false)
            let trunc = result.truncated ? " (truncated)" : ""
            statusMessage = "\(result.rowCount) rows in \(String(format: "%.1f", result.executionMs))ms\(trunc)"
            persistWorkspace()
            evictInactiveResults()
        } catch {
            let message = error.localizedDescription
            let looksLikeWrite = message.lowercased().contains("allowwrite") || message.lowercased().contains("write statement")
            if let i = tabs.firstIndex(where: { $0.id == id }) {
                tabs[i].isRunning = false
                if looksLikeWrite && !allowWrite {
                    tabs[i].confirmWrite = true
                    tabs[i].error = "This looks like a write. Run again to confirm."
                    pendingWriteTabId = id
                } else {
                    tabs[i].error = message
                    tabs[i].result = nil
                }
            }
            history.record(profileId: profileId, engine: engineType, text: text, executionMs: 0, rowCount: 0, isError: true)
            statusMessage = "Query error: \(message)"
        }
    }

    public func confirmWriteAndRun() async {
        pendingWriteTabId = nil
        await runActiveTab(allowWrite: true)
    }

    public func explainActiveTab() async {
        guard let id = activeTabId, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let engine = profile(for: tabs[idx].profileId)?.engine ?? .postgres
        var text = tabs[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch engine {
        case .postgres:
            if !text.lowercased().hasPrefix("explain") { text = "EXPLAIN ANALYZE \(text)" }
        case .mysql, .clickhouse:
            if !text.lowercased().hasPrefix("explain") { text = "EXPLAIN \(text)" }
        case .sqlite, .libsql, .turso, .d1:
            if !text.lowercased().hasPrefix("explain") { text = "EXPLAIN QUERY PLAN \(text)" }
        default:
            statusMessage = "EXPLAIN is not supported for \(engine.displayName)."
            return
        }
        tabs[idx].text = text
        await runActiveTab(allowWrite: false)
    }

    public func insertHistory(_ entry: QueryHistoryEntry) {
        if let id = activeTabId, let idx = tabs.firstIndex(where: { $0.id == id }), tabs[idx].kind == .query {
            tabs[idx].text = entry.text
        } else if let profileId = savedProfiles.first?.id {
            newQueryTab(profileId: entry.profileId, text: entry.text)
        }
        isShowingHistory = false
    }

    // MARK: - Command palette actions

    public struct PaletteAction: Identifiable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let icon: String
        public let run: () -> Void
    }

    public func paletteActions() -> [PaletteAction] {
        var actions: [PaletteAction] = []
        actions.append(PaletteAction(id: "new-conn", title: "New connection", subtitle: "Add a database profile", icon: "plus.circle") { [weak self] in
            self?.editingProfile = nil
            self?.isShowingConnectionDialog = true
            self?.isShowingCommandPalette = false
        })
        actions.append(PaletteAction(id: "run", title: "Run query", subtitle: "Execute the active tab", icon: "play.fill") { [weak self] in
            self?.isShowingCommandPalette = false
            Task { await self?.runActiveTab(allowWrite: false) }
        })
        actions.append(PaletteAction(id: "new-tab", title: "New query tab", subtitle: "On the current connection", icon: "plus.square.on.square") { [weak self] in
            guard let self, let id = self.activeTab?.profileId ?? self.connectedIds.first ?? self.savedProfiles.first?.id else { return }
            self.newQueryTab(profileId: id)
            self.isShowingCommandPalette = false
        })
        actions.append(PaletteAction(id: "history", title: "Query history", subtitle: "Search previous queries", icon: "clock") { [weak self] in
            self?.isShowingHistory = true
            self?.isShowingCommandPalette = false
        })
        actions.append(PaletteAction(id: "export-csv", title: "Export results as CSV", subtitle: "Save the active result set", icon: "square.and.arrow.up") { [weak self] in
            self?.exportActive(asJSON: false)
            self?.isShowingCommandPalette = false
        })
        actions.append(PaletteAction(id: "export-json", title: "Export results as JSON", subtitle: "Save the active result set", icon: "curlybraces") { [weak self] in
            self?.exportActive(asJSON: true)
            self?.isShowingCommandPalette = false
        })
        for profile in savedProfiles {
            let connected = connectedIds.contains(profile.id)
            let title = connected ? "Disconnect \(profile.name)" : "Connect \(profile.name)"
            actions.append(PaletteAction(id: "conn-\(profile.id)", title: title, subtitle: profile.engine.displayName, icon: profile.engine.icon) { [weak self] in
                self?.isShowingCommandPalette = false
                Task {
                    if connected { await self?.disconnect(profile.id) }
                    else { await self?.connect(profile) }
                }
            })
            if connected {
                actions.append(PaletteAction(id: "er-\(profile.id)", title: "Open ER diagram — \(profile.name)", subtitle: profile.engine.displayName, icon: "point.3.connected.trianglepath.dotted") { [weak self] in
                    self?.openERDiagram(profileId: profile.id)
                    self?.isShowingCommandPalette = false
                })
            }
        }
        return actions
    }

    public func exportActive(asJSON: Bool) {
        guard let result = activeTab?.result else {
            statusMessage = "No results to export."
            return
        }
        if asJSON {
            ResultsExport.save(filename: "results.json", contents: ResultsExport.json(from: result), uti: "json")
        } else {
            ResultsExport.save(filename: "results.csv", contents: ResultsExport.csv(from: result), uti: "csv")
        }
    }
}
