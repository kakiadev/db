import SwiftUI

/// Schema model workspace: ER canvas with PK/FK, relationship edges, catalog, inspector, auto-layout.
/// Ported in spirit from veloxdb's Model Workspace (ReactFlow + Dagre).
public struct ERDiagramView: View {
    @ObservedObject var vm: WorkspaceViewModel
    let profileId: UUID

    @State private var tables: [EngineTableInfo] = []
    @State private var columns: [String: [EngineColumnInfo]] = [:]
    @State private var edges: [ForeignKeyEdge] = []
    @State private var positions: [String: CGPoint] = [:]
    @State private var selectedId: String?
    @State private var loading = true
    @State private var error: String?
    @State private var scale: CGFloat = 1
    @State private var search: String = ""
    @State private var draggingId: String?
    @State private var dragOrigin: CGPoint = .zero
    @State private var schemaFilter: String = "All"

    private let nodeWidth: CGFloat = 240
    private let headerHeight: CGFloat = 28
    private let rowHeight: CGFloat = 18
    private let maxVisibleCols = 16

    public init(vm: WorkspaceViewModel, profileId: UUID) {
        self.vm = vm
        self.profileId = profileId
    }

    private var schemas: [String] {
        Array(Set(tables.map { $0.schema })).sorted()
    }

    private var visibleTables: [EngineTableInfo] {
        tables.filter { table in
            if schemaFilter != "All" && table.schema != schemaFilter { return false }
            if search.isEmpty { return true }
            return table.name.localizedCaseInsensitiveContains(search) || table.schema.localizedCaseInsensitiveContains(search)
        }
    }

    /// Cap canvas nodes so a huge catalog does not instantiate thousands of SwiftUI views.
    private var displayTables: [EngineTableInfo] {
        let vis = visibleTables
        if vis.count <= 80 { return vis }
        let edgeIds = Set(edges.flatMap { ["\($0.fromSchema).\($0.fromTable)", "\($0.toSchema).\($0.toTable)"] })
        var out = vis.filter { edgeIds.contains($0.id) }
        if out.count > 80 { return Array(out.prefix(80)) }
        for table in vis where !edgeIds.contains(table.id) {
            if out.count >= 80 { break }
            out.append(table)
        }
        return out
    }

    private var selectedTable: EngineTableInfo? {
        tables.first(where: { $0.id == selectedId })
    }

    private var fkColumns: Set<String> {
        Set(edges.map { "\($0.fromSchema).\($0.fromTable).\($0.fromColumn)" })
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if loading {
                ProgressView("Introspecting schema…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                Text(error).foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    catalog
                        .frame(minWidth: 180, idealWidth: 220, maxWidth: 280)
                    canvas
                        .frame(minWidth: 360)
                    inspector
                        .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
                }
            }
        }
        .task { await load() }
        .onChange(of: selectedId) { id in
            guard let id, let table = tables.first(where: { $0.id == id }) else { return }
            Task { await loadColumns(for: table) }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Label("ER diagram", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.headline)
            Text(displayTables.count < visibleTables.count
                 ? "\(displayTables.count) of \(visibleTables.count) tables  ·  \(edges.count) relationships (filter to focus)"
                 : "\(visibleTables.count) tables  ·  \(edges.count) relationships")
                .font(.caption)
                .foregroundColor(.secondary)
            if schemas.count > 1 {
                Picker("Schema", selection: $schemaFilter) {
                    Text("All").tag("All")
                    ForEach(schemas, id: \.self) { Text($0).tag($0) }
                }
                .frame(maxWidth: 160)
            }
            Spacer()
            Button("Auto-layout") { autoLayout() }
            Button("Fit") { scale = 0.85 }
            Slider(value: $scale, in: 0.4...1.4)
                .frame(width: 120)
            Button(action: { Task { await load() } }) {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh schema")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var catalog: some View {
        VStack(spacing: 0) {
            TextField("Filter tables", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(8)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(visibleTables) { table in
                        Button(action: { selectedId = table.id }) {
                            HStack(spacing: 6) {
                                Image(systemName: table.kind == "view" ? "eye" : "tablecells")
                                    .foregroundColor(KakiaTheme.cyanAccent)
                                    .font(.caption)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(table.name).font(.system(size: 12, weight: .medium, design: .monospaced))
                                    if schemaFilter == "All" {
                                        Text(table.schema).font(.caption2).foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                                let n = (columns[table.id] ?? []).count
                                if n > 0 {
                                    Text("\(n)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selectedId == table.id ? Color.accentColor.opacity(0.18) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var canvas: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                // Subtle grid
                canvasBackground
                edgesLayer
                ForEach(edges) { edge in
                    if let mid = edgeMidpoint(edge) {
                        Button(action: {
                            selectedId = "\(edge.fromSchema).\(edge.fromTable)"
                            vm.openRelationship(profileId: profileId, edge: edge)
                        }) {
                            Text("\(edge.fromColumn) → \(edge.toTable)")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(KakiaTheme.slateSurface)
                                .foregroundColor(KakiaTheme.cyanAccent)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(KakiaTheme.cyanAccent.opacity(0.5), lineWidth: 1))
                                .cornerRadius(4)
                        }
                        .buttonStyle(.plain)
                        .help("Open related rows: \(edge.fromTable).\(edge.fromColumn) → \(edge.toTable).\(edge.toColumn)")
                        .offset(x: mid.x - 50, y: mid.y - 10)
                    }
                }
                ForEach(displayTables) { table in
                    node(table)
                        .offset(x: positions[table.id]?.x ?? 40, y: positions[table.id]?.y ?? 40)
                        .gesture(nodeDrag(table.id))
                        .onTapGesture { selectedId = table.id }
                }
            }
            .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: canvasSize.width * scale, height: canvasSize.height * scale, alignment: .topLeading)
        }
        .background(Color(NSColor.textBackgroundColor))
    }

    private var canvasBackground: some View {
        Canvas { ctx, size in
            let step: CGFloat = 24
            var grid = Path()
            var x: CGFloat = 0
            while x < size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y < size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.stroke(grid, with: .color(Color.secondary.opacity(0.08)), lineWidth: 1)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }

    private var edgesLayer: some View {
        Canvas { ctx, _ in
            for edge in edges {
                let fromId = "\(edge.fromSchema).\(edge.fromTable)"
                let toId = "\(edge.toSchema).\(edge.toTable)"
                guard let fromPos = positions[fromId], let toPos = positions[toId] else { continue }
                let fromCols = columns[fromId] ?? []
                let toCols = columns[toId] ?? []
                let fi = fromCols.firstIndex(where: { $0.columnName == edge.fromColumn }) ?? 0
                let ti = toCols.firstIndex(where: { $0.columnName == edge.toColumn }) ?? 0
                let start = CGPoint(
                    x: fromPos.x + nodeWidth,
                    y: fromPos.y + headerHeight + CGFloat(min(fi, maxVisibleCols - 1)) * rowHeight + rowHeight / 2
                )
                let end = CGPoint(
                    x: toPos.x,
                    y: toPos.y + headerHeight + CGFloat(min(ti, maxVisibleCols - 1)) * rowHeight + rowHeight / 2
                )
                let related = selectedId == fromId || selectedId == toId || selectedId == nil
                let color = related ? KakiaTheme.cyanAccent.opacity(selectedId == nil ? 0.55 : 0.95) : Color.secondary.opacity(0.15)
                var path = Path()
                let dx = max(48, abs(end.x - start.x) * 0.4)
                path.move(to: start)
                path.addCurve(
                    to: end,
                    control1: CGPoint(x: start.x + dx, y: start.y),
                    control2: CGPoint(x: end.x - dx, y: end.y)
                )
                ctx.stroke(path, with: .color(color), lineWidth: related && selectedId != nil ? 2 : 1.2)
                var arrow = Path()
                arrow.move(to: end)
                arrow.addLine(to: CGPoint(x: end.x - 8, y: end.y - 4))
                arrow.move(to: end)
                arrow.addLine(to: CGPoint(x: end.x - 8, y: end.y + 4))
                ctx.stroke(arrow, with: .color(color), lineWidth: 1.2)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .allowsHitTesting(false)
    }

    private func node(_ table: EngineTableInfo) -> some View {
        let cols = columns[table.id] ?? []
        let shown = Array(cols.prefix(maxVisibleCols))
        let isSel = selectedId == table.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: table.kind == "view" ? "eye" : "tablecells")
                    .font(.caption2)
                Text(table.name)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                Text(table.schema)
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: headerHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSel ? KakiaTheme.cyanAccent.opacity(0.28) : KakiaTheme.slateSurface)
            .foregroundColor(isSel ? .primary : KakiaTheme.cyanAccent)

            ForEach(shown) { col in
                HStack(spacing: 4) {
                    if col.isPrimaryKey {
                        Image(systemName: "key.fill")
                            .font(.system(size: 8))
                            .foregroundColor(KakiaTheme.amberWarning)
                    } else if fkColumns.contains(col.id) {
                        Image(systemName: "arrow.right.circle")
                            .font(.system(size: 8))
                            .foregroundColor(KakiaTheme.cyanAccent)
                    } else {
                        Image(systemName: "circle")
                            .font(.system(size: 6))
                            .foregroundColor(.secondary.opacity(0.4))
                    }
                    Text(col.columnName)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    Text(shortType(col.dataType))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(height: rowHeight)
                .background(col.isPrimaryKey ? KakiaTheme.amberWarning.opacity(0.08) : Color.clear)
            }
            if cols.count > maxVisibleCols {
                Text("+\(cols.count - maxVisibleCols) more columns")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
            }
        }
        .frame(width: nodeWidth, alignment: .topLeading)
        .background(Color(NSColor.controlBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(isSel ? KakiaTheme.cyanAccent : KakiaTheme.subtleBorder, lineWidth: isSel ? 2 : 1)
        )
        .cornerRadius(7)
        .shadow(color: .black.opacity(isSel ? 0.22 : 0.1), radius: isSel ? 8 : 3, y: 2)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Inspector")
                .font(.headline)
                .padding(12)
            Divider()
            if let table = selectedTable {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(table.name)
                                .font(.system(.title3, design: .monospaced))
                                .fontWeight(.bold)
                            Text("\(table.schema)  ·  \(table.kind)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Button("Preview data") {
                            vm.openPreview(profileId: profileId, table: table)
                        }
                        .controlSize(.small)

                        inspectorSection("Columns") {
                            let cols = columns[table.id] ?? []
                            ForEach(cols) { col in
                                HStack(alignment: .top, spacing: 6) {
                                    if col.isPrimaryKey {
                                        Image(systemName: "key.fill").foregroundColor(KakiaTheme.amberWarning).font(.caption2)
                                    } else if fkColumns.contains(col.id) {
                                        Image(systemName: "arrow.right.circle").foregroundColor(KakiaTheme.cyanAccent).font(.caption2)
                                    } else {
                                        Image(systemName: "circle").foregroundColor(.secondary.opacity(0.4)).font(.system(size: 6))
                                    }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(col.columnName).font(.system(.body, design: .monospaced))
                                        Text(col.dataType + (col.isNullable ? "  nullable" : "  not null"))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                        }

                        let outgoing = edges.filter { $0.fromSchema == table.schema && $0.fromTable == table.name }
                        if !outgoing.isEmpty {
                            inspectorSection("Foreign keys") {
                                ForEach(outgoing) { edge in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Button(action: { selectedId = "\(edge.toSchema).\(edge.toTable)" }) {
                                            Text("\(edge.fromColumn)  →  \(edge.toTable).\(edge.toColumn)")
                                                .font(.system(.caption, design: .monospaced))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        Button("Open related rows") {
                                            vm.openRelationship(profileId: profileId, edge: edge)
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                            }
                        }

                        let incoming = edges.filter { $0.toSchema == table.schema && $0.toTable == table.name }
                        if !incoming.isEmpty {
                            inspectorSection("Referenced by") {
                                ForEach(incoming) { edge in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Button(action: { selectedId = "\(edge.fromSchema).\(edge.fromTable)" }) {
                                            Text("\(edge.fromTable).\(edge.fromColumn)  →  \(edge.toColumn)")
                                                .font(.system(.caption, design: .monospaced))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        Button("Open related rows") {
                                            vm.openRelationship(profileId: profileId, edge: edge)
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                }
            } else {
                Text("Select a table to inspect columns and relationships.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(12)
                Spacer()
            }
        }
        .background(Color(NSColor.controlBackgroundColor))
    }

    private func inspectorSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.secondary)
            content()
        }
    }

    private func nodeDrag(_ id: String) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if draggingId != id {
                    draggingId = id
                    dragOrigin = positions[id] ?? .zero
                }
                positions[id] = CGPoint(
                    x: dragOrigin.x + value.translation.width / scale,
                    y: dragOrigin.y + value.translation.height / scale
                )
            }
            .onEnded { _ in
                draggingId = nil
            }
    }

    private var canvasSize: CGSize {
        var maxX: CGFloat = 900
        var maxY: CGFloat = 640
        for table in tables {
            let p = positions[table.id] ?? .zero
            maxX = max(maxX, p.x + nodeWidth + 80)
            maxY = max(maxY, p.y + nodeHeight(table) + 80)
        }
        return CGSize(width: maxX, height: maxY)
    }

    private func edgeMidpoint(_ edge: ForeignKeyEdge) -> CGPoint? {
        let fromId = "\(edge.fromSchema).\(edge.fromTable)"
        let toId = "\(edge.toSchema).\(edge.toTable)"
        guard let fromPos = positions[fromId], let toPos = positions[toId] else { return nil }
        let fromCols = columns[fromId] ?? []
        let toCols = columns[toId] ?? []
        let fi = fromCols.firstIndex(where: { $0.columnName == edge.fromColumn }) ?? 0
        let ti = toCols.firstIndex(where: { $0.columnName == edge.toColumn }) ?? 0
        let start = CGPoint(
            x: fromPos.x + nodeWidth,
            y: fromPos.y + headerHeight + CGFloat(min(fi, maxVisibleCols - 1)) * rowHeight + rowHeight / 2
        )
        let end = CGPoint(
            x: toPos.x,
            y: toPos.y + headerHeight + CGFloat(min(ti, maxVisibleCols - 1)) * rowHeight + rowHeight / 2
        )
        return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
    }

    private func nodeHeight(_ table: EngineTableInfo) -> CGFloat {
        let count = columns[table.id]?.count ?? 0
        let shown = min(count, maxVisibleCols)
        return headerHeight + CGFloat(shown) * rowHeight + (count > maxVisibleCols ? 18 : 4)
    }

    private func shortType(_ type: String) -> String {
        let t = type.lowercased()
        if t.contains("timestamp") { return "ts" }
        if t.hasPrefix("character varying") || t.hasPrefix("varchar") { return "varchar" }
        if t.hasPrefix("double") { return "float" }
        if t.count > 12 { return String(type.prefix(10)) + "…" }
        return type
    }

    private func loadColumns(for table: EngineTableInfo) async {
        if let existing = columns[table.id], !existing.isEmpty { return }
        guard let engine = await ConnectionManager.shared.engine(for: profileId) else { return }
        let cols = (try? await engine.listColumns(schema: table.schema, table: table.name)) ?? []
        columns[table.id] = cols
    }

    private func load() async {
        loading = true
        error = nil
        guard let engine = await ConnectionManager.shared.engine(for: profileId) else {
            error = "Not connected. Connect this profile from the sidebar first."
            loading = false
            return
        }
        do {
            let schemaNames = try await engine.listSchemas()
            var allTables: [EngineTableInfo] = []
            for schema in schemaNames {
                let ts = try await engine.listTables(schema: schema)
                allTables.append(contentsOf: ts.filter { $0.kind != "keyspace" && $0.kind != "key" && $0.kind != "collection" })
            }
            tables = allTables
            edges = (try? await engine.foreignKeys()) ?? []
            var cols: [String: [EngineColumnInfo]] = [:]
            let edgeIds = Set(edges.flatMap { ["\($0.fromSchema).\($0.fromTable)", "\($0.toSchema).\($0.toTable)"] })
            var loaded = 0
            for table in allTables where edgeIds.contains(table.id) {
                if loaded >= 60 { break }
                cols[table.id] = (try? await engine.listColumns(schema: table.schema, table: table.name)) ?? []
                loaded += 1
            }
            columns = cols
            if tables.isEmpty {
                error = "No relational tables found on this connection. ER diagrams need SQL tables with (ideally) foreign keys."
            } else {
                autoLayout()
                if selectedId == nil {
                    selectedId = tables.first?.id
                }
            }
            loading = false
        } catch {
            self.error = error.localizedDescription
            loading = false
        }
    }

    private func autoLayout() {
        var incoming: [String: Int] = [:]
        var outgoing: [String: [String]] = [:]
        for table in tables {
            incoming[table.id] = 0
            outgoing[table.id] = []
        }
        let known = Set(tables.map { $0.id })
        for edge in edges {
            let from = "\(edge.fromSchema).\(edge.fromTable)"
            let to = "\(edge.toSchema).\(edge.toTable)"
            if from != to, known.contains(from), known.contains(to) {
                outgoing[from, default: []].append(to)
                incoming[to, default: 0] += 1
            }
        }
        var remaining = incoming
        var layers: [[String]] = []
        var placed = Set<String>()
        while placed.count < tables.count {
            var layer = remaining.keys.filter { remaining[$0] == 0 && !placed.contains($0) }
            if layer.isEmpty {
                if let next = tables.map({ $0.id }).first(where: { !placed.contains($0) }) {
                    layer = [next]
                } else {
                    break
                }
            }
            layer.sort()
            layers.append(layer)
            for id in layer {
                placed.insert(id)
                remaining[id] = -1
                for dest in outgoing[id] ?? [] {
                    remaining[dest, default: 0] -= 1
                }
            }
        }
        var next: [String: CGPoint] = [:]
        let colGap: CGFloat = 300
        for (li, layer) in layers.enumerated() {
            var y: CGFloat = 36
            for id in layer {
                next[id] = CGPoint(x: 36 + CGFloat(li) * colGap, y: y)
                if let table = tables.first(where: { $0.id == id }) {
                    y += nodeHeight(table) + 28
                } else {
                    y += 120
                }
            }
        }
        positions = next
    }
}
