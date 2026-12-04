import SwiftUI

public struct CollectionBrowserView: View {
    @ObservedObject var vm: ExplorerViewModel

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                // Top Toolbar / Query Filter Bar
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        // Collection Title
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill")
                                .foregroundColor(.accentColor)
                            Text(vm.selectedDatabase ?? "")
                                .fontWeight(.semibold)
                            Text("/")
                                .foregroundColor(.secondary)
                            Text(vm.selectedCollection ?? "")
                                .fontWeight(.bold)

                            if vm.isLoadingData {
                                ProgressView()
                                    .controlSize(.mini)
                                    .padding(.leading, 4)
                            }
                        }
                        .font(.title3)

                        Spacer()

                        // View Mode Switcher
                        Picker("View Mode", selection: $vm.viewMode) {
                            ForEach(ViewMode.allCases) { mode in
                                Label(mode.rawValue, systemImage: mode.icon).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 280)

                        // New Document Button
                        Button(action: {
                            vm.newDocJson = "{\n  \"createdAt\": \"\(ISO8601DateFormatter().string(from: Date()))\"\n}"
                            vm.isShowingNewDocSheet = true
                        }) {
                            Label("Insert Document", systemImage: "plus")
                        }
                        .controlSize(.small)
                    }

                    if vm.viewMode != .aggregate {
                        // Filter & Sort Bar
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text("Filter:")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.secondary)
                                TextField("{ \"status\": \"active\" }", text: $vm.filterText)
                                    .font(.system(.body, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit {
                                        Task { await vm.executeQuery() }
                                    }
                            }

                            HStack(spacing: 4) {
                                Text("Sort:")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.secondary)
                                TextField("{ \"_id\": -1 }", text: $vm.sortText)
                                    .font(.system(.body, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 160)
                                    .onSubmit {
                                        Task { await vm.executeQuery() }
                                    }
                            }

                            Button(action: {
                                Task { await vm.executeQuery() }
                            }) {
                                if vm.isLoadingData {
                                    ProgressView()
                                        .controlSize(.small)
                                        .padding(.horizontal, 4)
                                } else {
                                    Label("Find", systemImage: "magnifyingglass")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(vm.isLoadingData)
                        }
                    }
                }
                .padding(12)
                .background(Color(NSColor.controlBackgroundColor))

                Divider()

                if let err = vm.queryError {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                        Spacer()
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.1))
                }

                // Main Content View
                ZStack {
                    switch vm.viewMode {
                    case .table:
                        DocumentTableView(vm: vm)
                    case .jsonTree, .rawJson:
                        DocumentJsonView(vm: vm)
                    case .aggregate:
                        AggregationView(vm: vm)
                    }

                    if vm.isLoadingData {
                        ZStack {
                            Color(NSColor.windowBackgroundColor).opacity(0.4)
                                .ignoresSafeArea()

                            VStack(spacing: 12) {
                                ProgressView()
                                    .controlSize(.regular)
                                Text("Loading documents from \(vm.selectedCollection ?? "")...")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(.primary)
                            }
                            .padding(20)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(NSColor.windowBackgroundColor).opacity(0.95))
                                    .shadow(color: Color.black.opacity(0.15), radius: 10, x: 0, y: 4)
                            )
                        }
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // Status Bar & Pagination
                HStack {
                    if vm.isLoadingData {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Loading...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Text(vm.statusMessage)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if vm.viewMode != .aggregate && vm.totalDocumentCount > 0 {
                        HStack(spacing: 8) {
                            let totalPages = max(1, Int(ceil(Double(vm.totalDocumentCount) / Double(vm.pageSize))))

                            Button(action: {
                                if vm.currentPage > 1 {
                                    vm.currentPage -= 1
                                    Task { await vm.executeQuery() }
                                }
                            }) {
                                Image(systemName: "chevron.left")
                            }
                            .disabled(vm.currentPage <= 1 || vm.isLoadingData)
                            .controlSize(.small)

                            Text("Page \(vm.currentPage) of \(totalPages)")
                                .font(.caption)

                            Button(action: {
                                if vm.currentPage < totalPages {
                                    vm.currentPage += 1
                                    Task { await vm.executeQuery() }
                                }
                            }) {
                                Image(systemName: "chevron.right")
                            }
                            .disabled(vm.currentPage >= totalPages || vm.isLoadingData)
                            .controlSize(.small)

                            Picker("", selection: $vm.pageSize) {
                                Text("20").tag(20)
                                Text("50").tag(50)
                                Text("100").tag(100)
                            }
                            .frame(width: 70)
                            .controlSize(.small)
                            .onChange(of: vm.pageSize) { _ in
                                vm.currentPage = 1
                                Task { await vm.executeQuery() }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(NSColor.controlBackgroundColor))
            }

            // Document Detail Inspector (Right Drawer)
            if vm.selectedDocItem != nil {
                DocumentDetailView(vm: vm)
                    .frame(minWidth: 300, idealWidth: 350, maxWidth: 500)
            }
        }
    }
}
