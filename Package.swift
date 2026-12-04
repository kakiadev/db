// swift-tools-version:5.8
import PackageDescription

let package = Package(
    name: "DBExplorer",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "DBExplorer",
            targets: ["DBExplorer"]
        ),
        .executable(
            name: "TestRunner",
            targets: ["TestRunner"]
        ),
    ],
    dependencies: [
        // MongoKitten pure Swift MongoDB driver
        .package(url: "https://github.com/orlandos-nl/MongoKitten.git", exact: "7.2.2"),
        .package(url: "https://github.com/orlandos-nl/BSON.git", exact: "8.0.10"),
        // SQL & cache drivers for the VeloxDB multi-engine port
        // Pinned to the newest releases supporting the Swift 5.8 toolchain
        .package(url: "https://github.com/vapor/postgres-nio.git", exact: "1.22.1"),
        .package(url: "https://github.com/vapor/mysql-nio.git", exact: "1.7.3"),
        .package(url: "https://github.com/swift-server/RediStack.git", exact: "1.6.2"),
        // Transitive (via postgres-nio -> swift-service-lifecycle): newer releases require a newer toolchain
        .package(url: "https://github.com/apple/swift-async-algorithms.git", exact: "1.0.0"),
    ],
    targets: [
        .target(
            name: "DBExplorerCore",
            dependencies: [
                .product(name: "MongoKitten", package: "MongoKitten"),
                .product(name: "PostgresNIO", package: "postgres-nio"),
                .product(name: "MySQLNIO", package: "mysql-nio"),
                .product(name: "RediStack", package: "RediStack"),
            ],
            path: "Sources/DBExplorerCore"
        ),
        .executableTarget(
            name: "DBExplorer",
            dependencies: [
                "DBExplorerCore",
            ],
            path: "Sources/DBExplorer"
        ),
        .executableTarget(
            name: "TestRunner",
            dependencies: [
                "DBExplorerCore",
                .product(name: "MongoKitten", package: "MongoKitten"),
            ],
            path: "Sources/TestRunner"
        ),
    ]
)
