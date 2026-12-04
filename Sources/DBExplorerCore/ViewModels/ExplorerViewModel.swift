import Foundation
import SwiftUI
import MongoKitten
import BSON

public enum ViewMode: String, CaseIterable, Identifiable {
    case table = "Table"
    case jsonTree = "Tree"
    case rawJson = "JSON"
    case aggregate = "Aggregate"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .table: return "tablecells"
        case .jsonTree: return "list.bullet.indent"
        case .rawJson: return "curlybraces"
        case .aggregate: return "chart.xyaxis.line"
        }
    }
}

@MainActor
public class ExplorerViewModel: ObservableObject {
    // Connection State
    @Published public var savedProfiles: [ConnectionProfile] = ConnectionProfile.defaultProfiles
    @Published public var currentUri: String = "mongodb://localhost:27017"
    @Published public var isConnected: Bool = false
    @Published public var isConnecting: Bool = false
    @Published public var connectionError: String? = nil

    // Databases & Collections
    @Published public var databases: [DatabaseInfo] = []
    @Published public var selectedDatabase: String? = nil
    @Published public var selectedCollection: String? = nil
    @Published public var expandedDatabases: Set<String> = []

    // Collection Data
    @Published public var docItems: [MongoDocItem] = []
    @Published public var tableColumns: [String] = []
    @Published public var totalDocumentCount: Int = 0
    @Published public var executionTimeMs: Double = 0.0
    @Published public var isLoadingData: Bool = false
    @Published public var queryError: String? = nil

    // Query & Pagination
    @Published public var filterText: String = "{}"
    @Published public var sortText: String = "{\"_id\": -1}"
    @Published public var pageSize: Int = 50
    @Published public var currentPage: Int = 1

    // Aggregation
    @Published public var aggregationPipelineText: String = "[\n  { \"$match\": {} },\n  { \"$limit\": 20 }\n]"
    @Published public var aggregationResults: [Document] = []
    @Published public var isRunningAggregation: Bool = false

    // View & Inspector State
    @Published public var viewMode: ViewMode = .table
    @Published public var selectedDocItem: MongoDocItem? = nil
    @Published public var isEditingDoc: Bool = false
    @Published public var editingDocJson: String = ""
    @Published public var isShowingNewDocSheet: Bool = false
    @Published public var newDocJson: String = "{\n  \n}"
    @Published public var isShowingConnectionSheet: Bool = false
    @Published public var statusMessage: String = "Ready"

    private let mongoService = MongoService.shared

    public init() {
        loadSavedProfiles()
    }

    public func connect(uri: String? = nil) async {
        let targetUri = uri ?? currentUri
        isConnecting = true
        connectionError = nil
        statusMessage = "Connecting to \(targetUri)..."

        do {
            try await mongoService.connect(uri: targetUri)
            isConnected = true
            isConnecting = false
            currentUri = targetUri
            statusMessage = "Connected successfully."
            await refreshDatabases()
        } catch {
            isConnected = false
            isConnecting = false
            connectionError = error.localizedDescription
            statusMessage = "Connection failed: \(error.localizedDescription)"
        }
    }

    public func disconnect() async {
        await mongoService.disconnect()
        isConnected = false
        databases = []
        selectedDatabase = nil
        selectedCollection = nil
        docItems = []
        tableColumns = []
        statusMessage = "Disconnected."
    }

    public func refreshDatabases() async {
        guard isConnected else { return }
        do {
            let dbs = try await mongoService.listDatabases()
            self.databases = dbs

            // Auto-expand database and select first collection immediately
            if let firstUserDb = dbs.first(where: { !["admin", "config", "local"].contains($0.name) }) ?? dbs.first {
                expandedDatabases.insert(firstUserDb.name)
                if selectedDatabase == nil, let firstCol = firstUserDb.collections.first {
                    await selectCollection(database: firstUserDb.name, collection: firstCol.name)
                }
            }
        } catch {
            connectionError = "Failed to list databases: \(error.localizedDescription)"
        }
    }

    public func selectCollection(database: String, collection: String) async {
        selectedDatabase = database
        selectedCollection = collection
        currentPage = 1
        await executeQuery()
    }

    public func executeQuery() async {
        guard let db = selectedDatabase, let col = selectedCollection else { return }
        isLoadingData = true
        queryError = nil
        statusMessage = "Querying \(db).\(col)..."

        let skip = (currentPage - 1) * pageSize
        let filter = filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{}" : filterText
        let sort = sortText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : sortText

        do {
            let result = try await mongoService.queryCollection(
                databaseName: db,
                collectionName: col,
                filterJson: filter,
                sortJson: sort,
                skip: skip,
                limit: pageSize
            )

            self.totalDocumentCount = result.totalCount
            self.executionTimeMs = result.executionTimeMs

            // Format items
            self.tableColumns = BSONFormatter.extractFlatKeys(result.documents)
            self.docItems = result.documents.map { doc in
                let id = BSONFormatter.extractDocumentId(doc)
                let pretty = BSONFormatter.documentToPrettyJson(doc)
                let kvs = BSONFormatter.extractKeyValues(doc)
                return MongoDocItem(id: id, rawJson: pretty, keyValues: kvs, flattenedKeys: self.tableColumns)
            }

            self.isLoadingData = false
            self.statusMessage = "Fetched \(result.documents.count) of \(result.totalCount) docs in \(String(format: "%.1f", result.executionTimeMs))ms"
        } catch {
            self.isLoadingData = false
            self.queryError = error.localizedDescription
            self.statusMessage = "Query error: \(error.localizedDescription)"
        }
    }

    public func runAggregation() async {
        guard let db = selectedDatabase, let col = selectedCollection else { return }
        isRunningAggregation = true
        queryError = nil
        statusMessage = "Running aggregation pipeline..."

        do {
            let result = try await mongoService.aggregate(
                databaseName: db,
                collectionName: col,
                pipelineJson: aggregationPipelineText
            )
            self.aggregationResults = result.documents
            self.isRunningAggregation = false
            self.statusMessage = "Pipeline returned \(result.documents.count) documents in \(String(format: "%.1f", result.executionTimeMs))ms"
        } catch {
            self.isRunningAggregation = false
            self.queryError = "Aggregation failed: \(error.localizedDescription)"
            self.statusMessage = "Aggregation failed."
        }
    }

    public func insertNewDocument() async {
        guard let db = selectedDatabase, let col = selectedCollection else { return }
        do {
            try await mongoService.insertDocument(databaseName: db, collectionName: col, json: newDocJson)
            isShowingNewDocSheet = false
            newDocJson = "{\n  \n}"
            await executeQuery()
            statusMessage = "Document inserted."
        } catch {
            queryError = "Insert failed: \(error.localizedDescription)"
        }
    }

    public func saveEditedDocument() async {
        guard let db = selectedDatabase, let col = selectedCollection, let item = selectedDocItem else { return }
        do {
            try await mongoService.updateDocument(databaseName: db, collectionName: col, id: item.id, newJson: editingDocJson)
            isEditingDoc = false
            await executeQuery()
            statusMessage = "Document updated."
        } catch {
            queryError = "Update failed: \(error.localizedDescription)"
        }
    }

    public func deleteDocument(_ item: MongoDocItem) async {
        guard let db = selectedDatabase, let col = selectedCollection else { return }
        do {
            try await mongoService.deleteDocument(databaseName: db, collectionName: col, id: item.id)
            if selectedDocItem?.id == item.id {
                selectedDocItem = nil
            }
            await executeQuery()
            statusMessage = "Document deleted."
        } catch {
            queryError = "Delete failed: \(error.localizedDescription)"
        }
    }

    public func toggleExpandDatabase(_ dbName: String) {
        if expandedDatabases.contains(dbName) {
            expandedDatabases.remove(dbName)
        } else {
            expandedDatabases.insert(dbName)
        }
    }

    @discardableResult
    public func saveProfile(name: String, uri: String, id: UUID? = nil) -> ConnectionProfile {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URIResolver.deriveName(from: uri))
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUri = uri.trimmingCharacters(in: .whitespacesAndNewlines)

        let targetId = id ?? UUID()
        let profile = ConnectionProfile(id: targetId, name: trimmedName, uri: trimmedUri)

        if let index = savedProfiles.firstIndex(where: { $0.id == targetId }) {
            savedProfiles[index] = profile
        } else if let index = savedProfiles.firstIndex(where: { $0.uri == trimmedUri }) {
            savedProfiles[index].name = trimmedName
        } else {
            savedProfiles.append(profile)
        }
        saveProfilesToDisk()
        return profile
    }

    public func deleteProfile(id: UUID) {
        savedProfiles.removeAll(where: { $0.id == id })
        saveProfilesToDisk()
    }

    private func saveProfilesToDisk() {
        if let data = try? JSONEncoder().encode(savedProfiles) {
            UserDefaults.standard.set(data, forKey: "saved_mongo_profiles")
        }
    }

    private func loadSavedProfiles() {
        if let data = UserDefaults.standard.data(forKey: "saved_mongo_profiles"),
           let profiles = try? JSONDecoder().decode([ConnectionProfile].self, from: data) {
            self.savedProfiles = profiles
        }
    }
}
