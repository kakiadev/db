import Foundation
import MongoKitten
import MongoClient
import MongoCore
import MongoKittenCore
import BSON

public struct CustomStage: AggregateBuilderStage {
    public var stage: Document
    public var minimalVersionRequired: WireVersion? = nil

    public init(stage: Document) {
        self.stage = stage
    }
}

public actor MongoService {
    public static let shared = MongoService()

    private var cluster: MongoCluster?
    private var currentResolvedURI: ResolvedMongoURI?

    public init() {}

    /// Connect to a MongoDB instance or Atlas cluster
    public func connect(uri: String) async throws {
        let resolved = URIResolver.resolve(uri: uri)
        self.currentResolvedURI = resolved

        let settings = try ConnectionSettings(resolved.normalizedUri)
        self.cluster = try await MongoCluster(connectingTo: settings)
    }

    /// Disconnect current session
    public func disconnect() async {
        if let cluster = self.cluster {
            _ = await cluster.disconnect()
            self.cluster = nil
            self.currentResolvedURI = nil
        }
    }

    public var isConnected: Bool {
        return cluster != nil
    }

    public var targetDatabase: String? {
        return currentResolvedURI?.targetDatabase
    }

    /// List all databases in the connected MongoDB cluster with instant collection listing
    public func listDatabases() async throws -> [DatabaseInfo] {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected to MongoDB"])
        }

        do {
            // Attempt cluster-wide listDatabases
            let databases = try await cluster.listDatabases()
            var dbInfos: [DatabaseInfo] = []

            for db in databases {
                var collections: [CollectionInfo] = []
                if let colList = try? await db.listCollections() {
                    collections = colList.map { col in
                        CollectionInfo(
                            databaseName: db.name,
                            name: col.name,
                            documentCount: nil
                        )
                    }.sorted { $0.name < $1.name }
                }

                dbInfos.append(DatabaseInfo(
                    name: db.name,
                    sizeOnDisk: nil,
                    empty: collections.isEmpty,
                    collections: collections
                ))
            }

            return dbInfos.sorted { $0.name < $1.name }
        } catch {
            // If cluster.listDatabases() failed (e.g. Atlas user lacks admin role),
            // fallback to the target database specified in the connection string
            if let targetDbName = currentResolvedURI?.targetDatabase, !targetDbName.isEmpty {
                let db = cluster[targetDbName]
                var collections: [CollectionInfo] = []
                if let colList = try? await db.listCollections() {
                    collections = colList.map { col in
                        CollectionInfo(
                            databaseName: targetDbName,
                            name: col.name,
                            documentCount: nil
                        )
                    }.sorted { $0.name < $1.name }
                }

                return [DatabaseInfo(
                    name: targetDbName,
                    sizeOnDisk: nil,
                    empty: collections.isEmpty,
                    collections: collections
                )]
            }

            throw error
        }
    }

    /// List collections for a single database (instant, no eager counting)
    public func listCollections(databaseName: String) async throws -> [CollectionInfo] {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected"])
        }

        let db = cluster[databaseName]
        let collections = try await db.listCollections()
        return collections.map { col in
            CollectionInfo(
                databaseName: databaseName,
                name: col.name,
                documentCount: nil
            )
        }.sorted { $0.name < $1.name }
    }

    /// Query documents from a collection with filter, sort, skip, and limit
    public func queryCollection(
        databaseName: String,
        collectionName: String,
        filterJson: String = "",
        sortJson: String = "",
        skip: Int = 0,
        limit: Int = 50
    ) async throws -> (documents: [Document], totalCount: Int, executionTimeMs: Double) {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected"])
        }

        let startTime = DispatchTime.now()
        let db = cluster[databaseName]
        let col = db[collectionName]

        // Parse filter JSON
        let filterDoc = try JSONToBSON.parse(filterJson)

        // Parse sort JSON
        var sortDoc: Document? = nil
        let cleanSort = sortJson.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanSort.isEmpty && cleanSort != "{}" {
            sortDoc = try? JSONToBSON.parse(cleanSort)
        }

        // Build query
        var query = col.find(filterDoc)
        if let sort = sortDoc {
            query = query.sort(sort)
        }
        let findQuery = query.skip(skip).limit(limit)

        // Execute query and count concurrently
        async let docsTask = findQuery.drain()
        async let countTask = col.count(filterDoc.isEmpty ? nil : filterDoc)

        let documents = try await docsTask
        let totalCount = try await countTask

        let endTime = DispatchTime.now()
        let nanoTime = endTime.uptimeNanoseconds - startTime.uptimeNanoseconds
        let ms = Double(nanoTime) / 1_000_000.0

        return (documents: documents, totalCount: totalCount, executionTimeMs: ms)
    }

    /// Run an aggregation pipeline
    public func aggregate(
        databaseName: String,
        collectionName: String,
        pipelineJson: String
    ) async throws -> (documents: [Document], executionTimeMs: Double) {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected"])
        }

        let startTime = DispatchTime.now()
        let db = cluster[databaseName]
        let col = db[collectionName]

        let stages = try JSONToBSON.parseArray(pipelineJson)
        let builderStages = stages.map { CustomStage(stage: $0) }
        let pipeline = AggregateBuilderPipeline(stages: builderStages, collection: col)

        let documents = try await pipeline.drain()
        let endTime = DispatchTime.now()
        let nanoTime = endTime.uptimeNanoseconds - startTime.uptimeNanoseconds
        let ms = Double(nanoTime) / 1_000_000.0

        return (documents: documents, executionTimeMs: ms)
    }

    /// Insert a new document
    public func insertDocument(databaseName: String, collectionName: String, json: String) async throws {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected"])
        }

        let db = cluster[databaseName]
        let col = db[collectionName]
        let doc = try JSONToBSON.parse(json)
        _ = try await col.insert(doc)
    }

    /// Update an existing document by its _id
    public func updateDocument(databaseName: String, collectionName: String, id: String, newJson: String) async throws {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected"])
        }

        let db = cluster[databaseName]
        let col = db[collectionName]
        let newDoc = try JSONToBSON.parse(newJson)

        var query = Document()
        if let oid = ObjectId(id) {
            query["_id"] = oid
        } else {
            query["_id"] = id
        }

        _ = try await col.updateOne(where: query, to: newDoc)
    }

    /// Delete a document by its _id
    public func deleteDocument(databaseName: String, collectionName: String, id: String) async throws {
        guard let cluster = self.cluster else {
            throw NSError(domain: "MongoService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not connected"])
        }

        let db = cluster[databaseName]
        let col = db[collectionName]

        var query = Document()
        if let oid = ObjectId(id) {
            query["_id"] = oid
        } else {
            query["_id"] = id
        }

        _ = try await col.deleteOne(where: query)
    }
}
