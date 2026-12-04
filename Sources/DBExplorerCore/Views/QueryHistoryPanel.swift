import SwiftUI

/// Searchable query history + favorites, ported from veloxdb's QueryHistoryPanel.
public struct QueryHistoryPanel: View {
    @ObservedObject var vm: WorkspaceViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var search: String = ""
    @State private var favoritesOnly: Bool = false

    public init(vm: WorkspaceViewModel) {
        self.vm = vm
    }

    private var filtered: [QueryHistoryEntry] {
        vm.history.entries.filter { entry in
            if favoritesOnly && !entry.isFavorite { return false }
            if search.isEmpty { return true }
            return entry.text.localizedCaseInsensitiveContains(search)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Query history").font(.headline)
                Spacer()
                Toggle("Favorites", isOn: $favoritesOnly).toggleStyle(.checkbox)
                Button("Clear") { vm.history.clear() }
            }
            .padding()
            TextField("Search queries", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
            List(filtered) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: entry.engine.icon).foregroundColor(.secondary)
                        Text(entry.engine.displayName).font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Text(entry.executedAt, style: .relative)
                            .font(.caption2).foregroundColor(.secondary)
                        Button(action: { vm.history.toggleFavorite(entry) }) {
                            Image(systemName: entry.isFavorite ? "star.fill" : "star")
                                .foregroundColor(entry.isFavorite ? KakiaTheme.amberWarning : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(entry.text)
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(4)
                    HStack {
                        if entry.isError {
                            Text("error").font(.caption2).foregroundColor(KakiaTheme.rubyRed)
                        } else {
                            Text("\(entry.rowCount) rows · \(String(format: "%.1f", entry.executionMs))ms")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Insert") { vm.insertHistory(entry); dismiss() }
                            .controlSize(.small)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(width: 560, height: 480)
    }
}
