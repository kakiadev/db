# Kakia DB

A native macOS database client. Swift, AppKit, SwiftUI — not a web view in a wrapper.

![Kakia DB workspace: SQL editor, results grid and row inspector](docs/screenshots/workspace.png)

Kakia DB is one of several macOS apps we are building at [Kakia](https://kakia.dev). The through-line is the same for all of them: **high-quality, performant, native software that feels like it belongs on the Mac.**

That means real process and memory budgets, AppKit where SwiftUI would lie (results grids, text editing), talking to databases without a cloud proxy, and shipping a small binary. Electron is a non-goal. “It works in the browser” is a non-goal. The machine in front of you is the product surface.

---

## What it is

Kakia DB is a unified explorer for the databases you actually run: relational, document, cache, warehouse, and Cloudflare D1. Connect, browse schema, run queries, inspect a row, follow a foreign key, and open an ER diagram — locally, with credentials in the Keychain.

Supported engines:

| Engine | Notes |
|--------|--------|
| PostgreSQL | PostgresNIO |
| MySQL | MySQLNIO |
| SQLite | system libsqlite3 |
| MongoDB | MongoKitten; document table / tree / JSON / aggregation |
| Redis | RediStack |
| ClickHouse | HTTP `FORMAT JSON` |
| LibSQL / Turso | HTTP `/v2/pipeline` |
| Cloudflare D1 | REST query API; account ID + token from local Wrangler login |

SQL Server, Cassandra, and DuckDB are recognized in URIs but not implemented yet (no Swift driver we are willing to ship).

---

## How it behaves

- **Workspace** — multi-tab SQL (and Mongo/Redis) editor, command palette (`⌘P`), query history, CSV/JSON export.
- **Results** — recycled `NSTableView` cells, 500-row cap, `LIMIT` pushed into the database when you omit it. Click a row for a full-value inspector. FK values open the related row.
- **ER diagrams** — tables, PKs, FK edges, auto-layout, inspector. Columns load lazily; the canvas caps how many nodes it instantiates.
- **Connections** — URI or fields, TLS modes, Wrangler-aware D1, passwords in macOS Keychain — not in the saved URI.

macOS 13+, Swift 5.8 toolchain. Bundle with `./bundle.sh`.

---

## Screenshots

| | |
|---|---|
| ![ER diagram](docs/screenshots/er-diagram.png) | ![MongoDB documents](docs/screenshots/mongodb.png) |
| ER diagram with table inspector | MongoDB documents |
| ![Results chart](docs/screenshots/chart.png) | ![Command palette](docs/screenshots/command-palette.png) |
| Results as a chart | Command palette (`⌘P`) |
| ![Aggregation pipeline](docs/screenshots/aggregation.png) | ![Cloudflare D1 connection](docs/screenshots/d1.png) |
| MongoDB aggregation pipeline | Connecting to Cloudflare D1 |

<sub>These are design renders of the interface. Captures from the built app will replace them.</sub>

---

## Why native

We are not wrapping a web client and calling it Mac software. The workspace, ER diagrams, and command palette are Swift so the process, the scrollers, and the keychain are the platform’s.

If a screen has to stay smooth with a wide result set, it goes through AppKit. If a query would pull a million rows into RAM, the database is told `LIMIT` first. That is the bar for this app and for the ones that follow.

---

## Build

```bash
swift run DBExplorer    # development
./bundle.sh             # Kakia DB.app
./create_dmg.sh         # installer
```

## Contributing

**We only accept LLM-generated changes.** We do not accept human-written code, including tests.
See the [contribution guide](CONTRIBUTING.md) for the required authorship declaration and PR
checklist.

---

## License

[MIT](LICENSE)
