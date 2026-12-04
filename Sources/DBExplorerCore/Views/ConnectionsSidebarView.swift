import SwiftUI

/// Connections sidebar tree, ported from veloxdb's ConnectionsSidebarTree.
/// Built as a ScrollView of buttons (not List + nested DisclosureGroups) so
/// clicks actually reach the rows on macOS.
public struct ConnectionsSidebarView: View {
    @ObservedObject var vm: WorkspaceViewModel

    public init(vm: WorkspaceViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if vm.savedProfiles.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No connections")
                        .foregroundColor(.secondary)
                    Button("Add connection") {
                        vm.editingProfile = nil
                        vm.isShowingConnectionDialog = true
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(vm.savedProfiles) { profile in
                            profileBlock(profile)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Divider()
            footer
        }
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 10) {
            KakiaBrandLogo(size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Kakia DB")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text("\(vm.connectedIds.count) connected")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: {
                vm.editingProfile = nil
                vm.isShowingConnectionDialog = true
            }) {
                Image(systemName: "plus.circle.fill")
                    .foregroundColor(KakiaTheme.cyanAccent)
            }
            .buttonStyle(.plain)
            .help("New connection")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(KakiaTheme.headerBg)
    }

    private func profileBlock(_ profile: ConnectionProfile) -> some View {
        let pid = "profile.\(profile.id.uuidString)"
        let connected = vm.isConnected(profile.id)
        let connecting = vm.connectingIds.contains(profile.id)
        let open = vm.expandedNodes.contains(pid)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button(action: { vm.toggleExpanded(pid) }) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 12)
                }
                .buttonStyle(.plain)

                Button(action: {
                    if connected {
                        vm.toggleExpanded(pid)
                    } else {
                        Task { await vm.connect(profile) }
                    }
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: profile.engine.icon)
                            .foregroundColor(connected ? KakiaTheme.emeraldActive : .secondary)
                            .frame(width: 14)
                        Text(profile.name)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Spacer()
                        if connecting {
                            ProgressView().controlSize(.mini)
                        } else if connected {
                            Button(action: { vm.openERDiagram(profileId: profile.id) }) {
                                Image(systemName: "point.3.connected.trianglepath.dotted")
                                    .font(.caption)
                                    .foregroundColor(KakiaTheme.cyanAccent)
                            }
                            .buttonStyle(.plain)
                            .help("ER diagram")
                            Circle()
                                .fill(KakiaTheme.emeraldActive)
                                .frame(width: 7, height: 7)
                        } else {
                            Circle()
                                .fill(Color.secondary.opacity(0.4))
                                .frame(width: 7, height: 7)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contextMenu { profileMenu(profile, connected: connected) }

            if let err = vm.connectionErrors[profile.id], !connected {
                Text(err)
                    .font(.caption2)
                    .foregroundColor(KakiaTheme.rubyRed)
                    .lineLimit(3)
                    .padding(.leading, 32)
                    .padding(.trailing, 8)
                    .padding(.bottom, 4)
            }

            if open && connected, let nodes = vm.schemaTrees[profile.id] {
                ForEach(nodes) { node in
                    schemaBlock(node, profile: profile)
                }
            }
        }
    }

    private func schemaBlock(_ node: SchemaNode, profile: ConnectionProfile) -> some View {
        let open = vm.expandedNodes.contains(node.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: { vm.toggleExpanded(node.id) }) {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 12)
                    Image(systemName: "cylinder.split.1x2")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(node.name)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text("\(node.tables.count)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.leading, 22)
                .padding(.trailing, 10)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                ForEach(node.tables) { table in
                    tableBlock(table, node: node, profile: profile)
                }
            }
        }
    }

    private func tableBlock(_ table: EngineTableInfo, node: SchemaNode, profile: ConnectionProfile) -> some View {
        let colKey = "\(profile.id.uuidString).\(table.schema).\(table.name)"
        let open = vm.expandedNodes.contains(colKey)
        let columns = node.columnsByTable[table.name] ?? []

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button(action: {
                    vm.toggleExpanded(colKey)
                    Task { await vm.loadColumns(profileId: profile.id, schema: table.schema, table: table.name) }
                }) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 12)
                }
                .buttonStyle(.plain)

                Button(action: {
                    vm.openPreview(profileId: profile.id, table: table)
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: table.kind == "view" ? "eye" : (table.kind == "collection" ? "leaf" : "tablecells"))
                            .font(.caption)
                            .foregroundColor(KakiaTheme.cyanAccent.opacity(0.8))
                        Text(table.name)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 36)
            .padding(.trailing, 10)
            .padding(.vertical, 2)
            .contextMenu {
                Button("Preview") { vm.openPreview(profileId: profile.id, table: table) }
                if profile.engine == .mongodb {
                    Button("Browse documents") {
                        vm.openMongoBrowse(profileId: profile.id, database: table.schema, collection: table.name)
                    }
                }
                Button("New query on this table") {
                    vm.newQueryTab(profileId: profile.id, title: table.name, text: table.previewQuery, database: table.schema, collection: table.name)
                }
            }

            if open {
                ForEach(columns) { col in
                    HStack(spacing: 6) {
                        Image(systemName: "smallcircle.filled.circle")
                            .font(.system(size: 8))
                            .foregroundColor(.secondary)
                        Text(col.columnName)
                            .font(.system(.caption, design: .monospaced))
                        Text(col.dataType)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.leading, 56)
                    .padding(.trailing, 10)
                    .padding(.vertical, 1)
                }
            }
        }
    }

    @ViewBuilder
    private func profileMenu(_ profile: ConnectionProfile, connected: Bool) -> some View {
        if connected {
            Button("New query tab") { vm.newQueryTab(profileId: profile.id) }
            Button("Refresh schema") { Task { await vm.refreshSchema(profile.id) } }
            if profile.engine != .redis && profile.engine != .mongodb {
                Button("Open ER diagram") { vm.openERDiagram(profileId: profile.id) }
            }
            Divider()
            Button("Disconnect") { Task { await vm.disconnect(profile.id) } }
        } else {
            Button("Connect") { Task { await vm.connect(profile) } }
        }
        Button("Edit") {
            vm.editingProfile = profile
            vm.isShowingConnectionDialog = true
        }
        Button("Delete", role: .destructive) { vm.deleteProfile(profile.id) }
    }

    private var footer: some View {
        HStack {
            Text(vm.statusMessage)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}
