import SwiftUI

public struct SidebarView: View {
    @ObservedObject var vm: ExplorerViewModel

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Kakia DB Brand & Connection Header Banner
            HStack(spacing: 10) {
                KakiaBrandLogo(size: 28)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Kakia DB")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                        Circle()
                            .fill(vm.isConnected ? KakiaTheme.emeraldActive : (vm.isConnecting ? KakiaTheme.amberWarning : KakiaTheme.rubyRed))
                            .frame(width: 7, height: 7)
                            .shadow(color: (vm.isConnected ? KakiaTheme.emeraldActive : Color.clear).opacity(0.6), radius: 3)
                    }

                    Text(vm.isConnected ? vm.currentUri : "No active connection")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if vm.isConnected {
                    Button(action: {
                        Task { await vm.disconnect() }
                    }) {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(KakiaTheme.rubyRed)
                    }
                    .buttonStyle(.plain)
                    .help("Disconnect from cluster")
                } else {
                    Button(action: {
                        vm.isShowingConnectionSheet = true
                    }) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(KakiaTheme.cyanAccent)
                    }
                    .buttonStyle(.plain)
                    .help("New Connection")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(KakiaTheme.headerBg)

            Divider()

            if vm.databases.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    if vm.isConnecting {
                        ProgressView()
                            .controlSize(.small)
                        Text("Connecting to cluster...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else if vm.isConnected {
                        Text("No databases found")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("Not connected")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Button("Connect") {
                            vm.isShowingConnectionSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List {
                    Section(header: Text("DATABASES").font(.system(size: 10, weight: .bold)).foregroundColor(.secondary)) {
                        ForEach(vm.databases) { db in
                            DatabaseRow(vm: vm, db: db)
                        }
                    }
                }
                .listStyle(.sidebar)
            }

            Divider()

            // Footer Status
            HStack {
                Text(vm.statusMessage)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                if vm.isConnected {
                    Button(action: {
                        Task { await vm.refreshDatabases() }
                    }) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .help("Refresh Databases")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(KakiaTheme.headerBg)
        }
    }
}

private struct DatabaseRow: View {
    @ObservedObject var vm: ExplorerViewModel
    let db: DatabaseInfo

    var isExpanded: Bool {
        vm.expandedDatabases.contains(db.name)
    }

    var body: some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { isExpanded },
                set: { _ in vm.toggleExpandDatabase(db.name) }
            )
        ) {
            ForEach(db.collections) { col in
                CollectionRow(vm: vm, db: db, col: col)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "cylinder.split.1x2.fill")
                    .foregroundColor(KakiaTheme.cyanAccent)
                    .font(.system(size: 12))
                Text(db.name)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(db.collections.count)")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.12))
                    .cornerRadius(4)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
        }
    }
}

private struct CollectionRow: View {
    @ObservedObject var vm: ExplorerViewModel
    let db: DatabaseInfo
    let col: CollectionInfo

    var isSelected: Bool {
        vm.selectedDatabase == db.name && vm.selectedCollection == col.name
    }

    var body: some View {
        Button(action: {
            Task {
                await vm.selectCollection(database: db.name, collection: col.name)
            }
        }) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text.fill")
                    .foregroundColor(isSelected ? KakiaTheme.cyanAccent : .secondary)
                    .font(.system(size: 11))
                Text(col.name)
                    .font(.system(size: 11.5))
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                Spacer()
                if isSelected && vm.isLoadingData {
                    ProgressView()
                        .controlSize(.mini)
                }
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isSelected ? KakiaTheme.cyanAccent.opacity(0.15) : Color.clear)
            .cornerRadius(5)
        }
        .buttonStyle(.plain)
    }
}
