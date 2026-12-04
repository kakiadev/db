import SwiftUI

/// Multi-tab query workspace: editor + results + toolbar.
/// Ported from veloxdb's QueryWorkspace / SqlEditor / ResultsToolbar.
public struct QueryWorkspaceView: View {
    @ObservedObject var vm: WorkspaceViewModel
    @State private var resultsMode: ResultsMode = .table

    private enum ResultsMode: String {
        case table, chart
    }

    public init(vm: WorkspaceViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            if let tab = vm.activeTab {
                switch tab.kind {
                case .query:
                    queryPane(tab)
                case .mongoBrowse:
                    CollectionBrowserView(vm: vm.mongoVM)
                case .erDiagram:
                    ERDiagramView(vm: vm, profileId: tab.profileId)
                }
            } else {
                emptyState
            }
            Divider()
            statusBar
        }
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(vm.tabs) { tab in
                    HStack(spacing: 6) {
                        Image(systemName: icon(for: tab.kind))
                            .font(.caption2)
                        Text(tab.title)
                            .lineLimit(1)
                        Button(action: { vm.closeTab(tab.id) }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(vm.activeTabId == tab.id ? Color.accentColor.opacity(0.18) : Color.clear)
                    .overlay(Rectangle().frame(height: 2).foregroundColor(vm.activeTabId == tab.id ? KakiaTheme.cyanAccent : .clear), alignment: .bottom)
                    .onTapGesture { vm.activeTabId = tab.id }
                }
                Button(action: {
                    if let id = vm.activeTab?.profileId ?? vm.connectedIds.first ?? vm.savedProfiles.first?.id {
                        vm.newQueryTab(profileId: id)
                    }
                }) {
                    Image(systemName: "plus")
                        .font(.caption)
                        .padding(8)
                }
                .buttonStyle(.plain)
                .help("New query tab")
            }
        }
        .frame(height: 32)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private func queryPane(_ tab: QueryTab) -> some View {
        VSplitView {
            VStack(spacing: 0) {
                toolbar(tab)
                Divider()
                SqlEditorView(
                    text: Binding(
                        get: { vm.activeTab?.text ?? "" },
                        set: { vm.updateActiveText($0) }
                    ),
                    engine: vm.profile(for: tab.profileId)?.engine ?? .postgres,
                    onSubmit: { Task { await vm.runActiveTab(allowWrite: false) } }
                )
            }
            .frame(minHeight: 140)

            VStack(spacing: 0) {
                if let err = tab.error {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(KakiaTheme.amberWarning)
                        Text(err).font(.caption).foregroundColor(.secondary)
                        Spacer()
                        if tab.confirmWrite {
                            Button("Run write") { Task { await vm.confirmWriteAndRun() } }
                                .controlSize(.small)
                        }
                    }
                    .padding(8)
                    .background(KakiaTheme.amberWarning.opacity(0.12))
                }
                if tab.isRunning {
                    ProgressView("Running…").padding()
                    Spacer()
                } else if let result = tab.result {
                    if resultsMode == .chart {
                        ResultsChartView(result: result)
                    } else {
                        ResultsGridView(
                            result: result,
                            foreignKeys: vm.foreignKeys[tab.profileId] ?? [],
                            tableSchema: tab.database,
                            tableName: tab.collection,
                            onFollowRelationship: { edge, value, towardParent in
                                vm.openRelatedRow(profileId: tab.profileId, edge: edge, value: value, towardParent: towardParent)
                            },
                            initiallySelectFirstRow: tab.autoSelectFirstRow
                        )
                    }
                } else {
                    Text("Run a query to see results (⌘↩)")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minHeight: 160)
        }
    }

    private func toolbar(_ tab: QueryTab) -> some View {
        HStack(spacing: 8) {
            Button(action: { Task { await vm.runActiveTab(allowWrite: false) } }) {
                Label(tab.isRunning ? "Running" : "Run", systemImage: "play.fill")
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(tab.isRunning || !vm.isConnected(tab.profileId))

            Button("Explain") { Task { await vm.explainActiveTab() } }
                .disabled(tab.isRunning)

            Divider().frame(height: 16)

            Button(action: { vm.exportActive(asJSON: false) }) {
                Label("CSV", systemImage: "tablecells")
            }
            .disabled(tab.result == nil)
            Button(action: { vm.exportActive(asJSON: true) }) {
                Label("JSON", systemImage: "curlybraces")
            }
            .disabled(tab.result == nil)

            Button(action: { vm.isShowingHistory = true }) {
                Label("History", systemImage: "clock")
            }

            Picker("Results", selection: $resultsMode) {
                Label("Table", systemImage: "tablecells").tag(ResultsMode.table)
                Label("Chart", systemImage: "chart.bar.fill").tag(ResultsMode.chart)
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
            .disabled(tab.result == nil)

            Spacer()

            if let result = tab.result {
                Text("\(result.rowCount) rows")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(String(format: "%.1f ms", result.executionMs))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
                if result.truncated {
                    Text("truncated")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(KakiaTheme.amberWarning.opacity(0.2))
                        .cornerRadius(4)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Spacer()
            KakiaBrandLogo(size: 96)
            VStack(spacing: 6) {
                Text("Kakia DB")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                Text("The Unified Database Explorer")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
            }
            Text("Connect a database from the sidebar, then open a query tab or preview a table.")
                .font(.subheadline)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Button("New connection") {
                    vm.editingProfile = nil
                    vm.isShowingConnectionDialog = true
                }
                .buttonStyle(.borderedProminent)
                Button("Command palette") { vm.isShowingCommandPalette = true }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private var statusBar: some View {
        HStack {
            Text(vm.statusMessage)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
            Text("⌘P palette  ·  ⌘↩ run  ·  ⌘K connect")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private func icon(for kind: QueryTab.Kind) -> String {
        switch kind {
        case .query: return "chevron.left.forwardslash.chevron.right"
        case .mongoBrowse: return "leaf"
        case .erDiagram: return "point.3.connected.trianglepath.dotted"
        }
    }
}
