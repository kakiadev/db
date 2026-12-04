import AppKit
import SwiftUI

/// AppKit table so only on-screen cells exist. SwiftUI LazyVStack still held every
/// column view for each visible row and could not recycle cells.
struct VirtualResultsTable: NSViewRepresentable {
    let result: EngineQueryResult
    var foreignKeys: [ForeignKeyEdge] = []
    var tableName: String? = nil
    @Binding var selectedRow: Int?
    var onFollowRelationship: ((ForeignKeyEdge, String, Bool) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let table = NSTableView()
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.headerView = NSTableHeaderView()
        table.usesAlternatingRowBackgroundColors = true
        table.allowsColumnReordering = true
        table.allowsColumnSelection = false
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .sequentialColumnAutoresizingStyle
        table.rowHeight = 22
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.style = .plain
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked(_:))
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu

        scroll.documentView = table
        context.coordinator.tableView = table
        context.coordinator.parent = self
        context.coordinator.rebuildColumns(result: result)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let table = context.coordinator.tableView else { return }
        let columnsChanged = context.coordinator.result.columns != result.columns
        context.coordinator.result = result
        context.coordinator.foreignKeys = foreignKeys
        context.coordinator.tableName = tableName
        if columnsChanged {
            context.coordinator.rebuildColumns(result: result)
        } else {
            table.reloadData()
        }
        if let selectedRow, selectedRow >= 0, selectedRow < result.rows.count {
            table.selectRowIndexes(IndexSet(integer: selectedRow), byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource, NSMenuDelegate {
        var parent: VirtualResultsTable?
        var result = EngineQueryResult.empty()
        var foreignKeys: [ForeignKeyEdge] = []
        var tableName: String?
        weak var tableView: NSTableView?
        private let cellID = NSUserInterfaceItemIdentifier("kakia.db.cell")

        func rebuildColumns(result: EngineQueryResult) {
            guard let table = tableView else { return }
            while table.tableColumns.count > 0 {
                table.removeTableColumn(table.tableColumns[0])
            }
            let hashCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("#"))
            hashCol.title = "#"
            hashCol.width = 48
            hashCol.minWidth = 40
            hashCol.maxWidth = 64
            table.addTableColumn(hashCol)
            for (i, name) in result.columns.enumerated() {
                let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("c\(i)"))
                col.title = name
                col.width = Self.columnWidth(for: name, rows: result.rows, index: i)
                col.minWidth = 64
                table.addTableColumn(col)
            }
            table.reloadData()
        }

        func numberOfRows(in tableView: NSTableView) -> Int { result.rows.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let view: NSTableCellView
            if let reused = tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView {
                view = reused
            } else {
                view = NSTableCellView()
                view.identifier = cellID
                let field = NSTextField(labelWithString: "")
                field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
                field.lineBreakMode = .byTruncatingTail
                field.drawsBackground = false
                field.isBordered = false
                field.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(field)
                view.textField = field
                NSLayoutConstraint.activate([
                    field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
                    field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
                    field.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                ])
            }
            guard row < result.rows.count else { return view }
            let ident = tableColumn?.identifier.rawValue ?? ""
            if ident == "#" {
                view.textField?.stringValue = "\(row + 1)"
                view.textField?.textColor = .secondaryLabelColor
                view.textField?.toolTip = nil
                return view
            }
            let colIndex = Int(ident.dropFirst()) ?? 0
            let value = colIndex < result.rows[row].count ? result.rows[row][colIndex] : nil
            view.textField?.stringValue = value ?? "NULL"
            view.textField?.toolTip = value ?? "NULL"
            let colName = colIndex < result.columns.count ? result.columns[colIndex] : ""
            let isFK = isForeignKey(colName)
            if value == nil {
                view.textField?.textColor = .secondaryLabelColor
            } else if isFK {
                view.textField?.textColor = NSColor(KakiaTheme.cyanAccent)
            } else {
                view.textField?.textColor = .labelColor
            }
            return view
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table = tableView else { return }
            let row = table.selectedRow
            parent?.selectedRow = row >= 0 ? row : nil
        }

        @objc func doubleClicked(_ sender: Any?) {
            guard let table = tableView, table.clickedRow >= 0 else { return }
            parent?.selectedRow = table.clickedRow
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            NSTableRowView()
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table = tableView else { return }
            let row = table.clickedRow
            guard row >= 0, row < result.rows.count else { return }
            let viewItem = NSMenuItem(title: "View row", action: #selector(viewRow(_:)), keyEquivalent: "")
            viewItem.target = self
            menu.addItem(viewItem)
            let values = result.rows[row]
            for (i, col) in result.columns.enumerated() {
                guard i < values.count, let value = values[i], !value.isEmpty else { continue }
                for edge in outgoing(col) {
                    let item = NSMenuItem(title: "Open \(edge.toTable) (\(edge.toColumn)=\(value))", action: #selector(follow(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = Follow(edge: edge, value: value, towardParent: true, row: row)
                    menu.addItem(item)
                }
                for edge in incoming(col) {
                    let item = NSMenuItem(title: "Open \(edge.fromTable) referencing \(value)", action: #selector(follow(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = Follow(edge: edge, value: value, towardParent: false, row: row)
                    menu.addItem(item)
                }
            }
        }

        @objc func viewRow(_ sender: Any?) {
            guard let table = tableView, table.clickedRow >= 0 else { return }
            parent?.selectedRow = table.clickedRow
        }

        @objc func follow(_ sender: NSMenuItem) {
            guard let follow = sender.representedObject as? Follow else { return }
            parent?.selectedRow = follow.row
            parent?.onFollowRelationship?(follow.edge, follow.value, follow.towardParent)
        }

        private struct Follow {
            let edge: ForeignKeyEdge
            let value: String
            let towardParent: Bool
            let row: Int
        }

        private func isForeignKey(_ column: String) -> Bool {
            !outgoing(column).isEmpty || !incoming(column).isEmpty
        }

        private func outgoing(_ column: String) -> [ForeignKeyEdge] {
            foreignKeys.filter { edge in
                guard edge.fromColumn == column else { return false }
                if let tableName, !tableName.isEmpty { return edge.fromTable == tableName }
                return true
            }
        }

        private func incoming(_ column: String) -> [ForeignKeyEdge] {
            foreignKeys.filter { edge in
                guard edge.toColumn == column else { return false }
                if let tableName, !tableName.isEmpty { return edge.toTable == tableName }
                return true
            }
        }

        static func columnWidth(for name: String, rows: [[String?]], index: Int) -> CGFloat {
            var longest = name.count
            for row in rows.prefix(30) {
                if index < row.count {
                    longest = max(longest, (row[index] ?? "NULL").count)
                }
            }
            return CGFloat(min(max(longest, 8), 40) * 8 + 16)
        }
    }
}
