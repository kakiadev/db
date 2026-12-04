import Foundation
import DBExplorerCore
import MongoKitten
import MongoClient
import MongoCore
import BSON

guard let uri = ProcessInfo.processInfo.environment["KAKIA_DB_TEST_URI"] else {
    print("Set KAKIA_DB_TEST_URI to a MongoDB connection string")
    exit(1)
}
print("Testing URI: \(uri)")
let resolved = URIResolver.resolve(uri: uri)
print("Normalized URI: \(resolved.normalizedUri)")
print("Target DB: \(resolved.targetDatabase ?? "nil")")
print("Hosts: \(resolved.hosts)")

do {
    let service = MongoService.shared
    print("Connecting via MongoService...")
    try await service.connect(uri: uri)
    print("MongoService connected!")

    let dbs = try await service.listDatabases()
    print("Found databases: \(dbs.map { $0.name })")
    for db in dbs {
        print("DB: \(db.name) has collections: \(db.collections.map { $0.name })")
    }
} catch {
    print("CAUGHT ERROR: \(error)")
}
