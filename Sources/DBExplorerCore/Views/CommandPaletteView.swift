import SwiftUI

/// Command palette (⌘P), ported from veloxdb's CommandPalette.
public struct CommandPaletteView: View {
    @ObservedObject var vm: WorkspaceViewModel
    @State private var query: String = ""
    @State private var selected: Int = 0
    @FocusState private var focused: Bool

    public init(vm: WorkspaceViewModel) {
        self.vm = vm
    }

    private var actions: [WorkspaceViewModel.PaletteAction] {
        let all = vm.paletteActions()
        if query.isEmpty { return all }
        return all.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.subtitle.localizedCaseInsensitiveContains(query)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Run a command…", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { runSelected() }
            }
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                            HStack(spacing: 10) {
                                Image(systemName: action.icon)
                                    .frame(width: 18)
                                    .foregroundColor(KakiaTheme.cyanAccent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(action.title).font(.system(size: 13, weight: .medium))
                                    Text(action.subtitle).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(index == selected ? Color.accentColor.opacity(0.18) : Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { action.run() }
                            .id(index)
                        }
                    }
                }
                .onChange(of: selected) { value in
                    proxy.scrollTo(value, anchor: .center)
                }
            }
        }
        .frame(width: 520, height: 380)
        .background(.regularMaterial)
        .cornerRadius(12)
        .shadow(radius: 24)
        .onAppear {
            focused = true
            selected = 0
        }
        .onChange(of: query) { _ in selected = 0 }
        .onExitCommand { vm.isShowingCommandPalette = false }
    }

    private func runSelected() {
        let list = actions
        guard !list.isEmpty else { return }
        let idx = min(max(selected, 0), list.count - 1)
        list[idx].run()
    }
}
