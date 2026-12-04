import SwiftUI
import AppKit

/// Virtualized results grid with sticky column headers, ported from veloxdb's ResultsGrid.
public struct ResultsGridView: View {
    let result: EngineQueryResult
    var foreignKeys: [ForeignKeyEdge] = []
    var tableSchema: String? = nil
    var tableName: String? = nil
    var onFollowRelationship: ((ForeignKeyEdge, String, Bool) -> Void)? = nil
    var initiallySelectFirstRow: Bool = false
    @State private var selectedRow: Int? = nil

    public init(
        result: EngineQueryResult,
        foreignKeys: [ForeignKeyEdge] = [],
        tableSchema: String? = nil,
        tableName: String? = nil,
        onFollowRelationship: ((ForeignKeyEdge, String, Bool) -> Void)? = nil,
        initiallySelectFirstRow: Bool = false
    ) {
        self.result = result
        self.foreignKeys = foreignKeys
        self.tableSchema = tableSchema
        self.tableName = tableName
        self.onFollowRelationship = onFollowRelationship
        self.initiallySelectFirstRow = initiallySelectFirstRow
    }

    private func outgoing(for column: String) -> [ForeignKeyEdge] {
        foreignKeys.filter { edge in
            guard edge.fromColumn == column else { return false }
            if let tableName, !tableName.isEmpty { return edge.fromTable == tableName }
            return true
        }
    }

    private func incoming(for column: String) -> [ForeignKeyEdge] {
        foreignKeys.filter { edge in
            guard edge.toColumn == column else { return false }
            if let tableName, !tableName.isEmpty { return edge.toTable == tableName }
            return true
        }
    }

    public var body: some View {
        if result.columns.isEmpty && result.rows.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: result.commandTag != nil ? "checkmark.circle" : "tray")
                    .font(.system(size: 28))
                    .foregroundColor(.secondary)
                if let tag = result.commandTag {
                    Text("OK — \(tag) row\(tag == 1 ? "" : "s") affected")
                        .foregroundColor(.secondary)
                } else {
                    Text("No rows")
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let index = selectedRow, index >= 0, index < result.rows.count {
            // Only split when a row is open — a single-child HSplitView on macOS
            // swallows clicks in the remaining pane.
            HSplitView {
                grid
                    .frame(minWidth: 200)
                RowInspectorView(
                    rowNumber: index + 1,
                    columns: result.columns,
                    values: result.rows[index],
                    outgoing: outgoing,
                    incoming: incoming,
                    onFollow: onFollowRelationship,
                    onClose: { selectedRow = nil }
                )
                .frame(minWidth: 260, idealWidth: 340)
            }
            .onChange(of: result.columns) { _ in selectedRow = nil }
            .onChange(of: result.rowCount) { _ in selectedRow = nil }
        } else {
            grid
                .onChange(of: result.columns) { _ in selectedRow = nil }
                .onChange(of: result.rowCount) { _ in selectedRow = nil }
        }
    }

    private var grid: some View {
        VirtualResultsTable(
            result: result,
            foreignKeys: foreignKeys,
            tableName: tableName,
            selectedRow: $selectedRow,
            onFollowRelationship: onFollowRelationship
        )
        .onAppear {
            if initiallySelectFirstRow, selectedRow == nil, !result.rows.isEmpty {
                selectedRow = 0
            }
        }
    }
}

/// Vertical key-value inspector for one result row (the missing single-row view).
struct RowInspectorView: View {
    let rowNumber: Int
    let columns: [String]
    let values: [String?]
    var outgoing: (String) -> [ForeignKeyEdge] = { _ in [] }
    var incoming: (String) -> [ForeignKeyEdge] = { _ in [] }
    var onFollow: ((ForeignKeyEdge, String, Bool) -> Void)? = nil
    let onClose: () -> Void
    @State private var copied: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Row \(rowNumber)")
                        .font(.headline)
                    Text("\(columns.count) fields")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(action: copyJSON) {
                    Label(copied ? "Copied" : "Copy JSON", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .controlSize(.small)
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close row view")
            }
            .padding(12)
            .background(Color(NSColor.controlBackgroundColor))

            Divider()

            List {
                ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                    let value = index < values.count ? values[index] : nil
                    let parents = outgoing(column)
                    let children = incoming(column)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(column)
                                .font(.system(.caption, design: .monospaced))
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)
                            if !parents.isEmpty {
                                Image(systemName: "arrow.right.circle")
                                    .font(.caption2)
                                    .foregroundColor(KakiaTheme.cyanAccent)
                            }
                        }
                        Text(value ?? "NULL")
                            .font(.system(.body, design: .monospaced))
                            .foregroundColor(value == nil ? .secondary : .primary)
                            .italic(value == nil)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let value {
                            ForEach(parents) { edge in
                                Button(action: { onFollow?(edge, value, true) }) {
                                    Label("Open \(edge.toTable).\(edge.toColumn)", systemImage: "arrow.up.right.square")
                                        .font(.caption)
                                        .foregroundColor(KakiaTheme.cyanAccent)
                                }
                                .buttonStyle(.plain)
                            }
                            ForEach(children) { edge in
                                Button(action: { onFollow?(edge, value, false) }) {
                                    Label("Open \(edge.fromTable) rows referencing this", systemImage: "arrow.down.right.square")
                                        .font(.caption)
                                        .foregroundColor(KakiaTheme.cyanAccent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .contextMenu {
                        Button("Copy value") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(value ?? "NULL", forType: .string)
                        }
                        Button("Copy field name") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(column, forType: .string)
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    private func copyJSON() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.json(columns: columns, values: values), forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }

    static func json(columns: [String], values: [String?]) -> String {
        var obj: [String: Any] = [:]
        for (i, col) in columns.enumerated() {
            if i < values.count, let value = values[i] {
                obj[col] = value
            } else {
                obj[col] = NSNull()
            }
        }
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
