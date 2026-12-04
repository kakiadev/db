import SwiftUI

public struct DocumentTableView: View {
    @ObservedObject var vm: ExplorerViewModel

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        if vm.docItems.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray")
                    .font(.system(size: 32))
                    .foregroundColor(.secondary)
                Text("No documents found")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        // Data Rows
                        ForEach(Array(vm.docItems.enumerated()), id: \.element.id) { index, item in
                            let isSelected = vm.selectedDocItem?.id == item.id

                            HStack(spacing: 0) {
                                Text("\((vm.currentPage - 1) * vm.pageSize + index + 1)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .frame(width: 40, alignment: .center)

                                Divider().frame(height: 20)

                                ForEach(vm.tableColumns, id: \.self) { col in
                                    let val = item.keyValues.first(where: { $0.key == col })?.value ?? ""
                                    Text(val)
                                        .font(.system(.body, design: .monospaced))
                                        .foregroundColor(col == "_id" ? .purple : .primary)
                                        .frame(width: columnWidth(for: col), alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .lineLimit(1)
                                        .truncationMode(.tail)

                                    Divider().frame(height: 20)
                                }
                            }
                            .padding(.vertical, 4)
                            .background(isSelected ? Color.accentColor.opacity(0.2) : (index % 2 == 0 ? Color.clear : Color.gray.opacity(0.04)))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vm.selectedDocItem = item
                                vm.isEditingDoc = false
                            }

                            Divider()
                        }
                    } header: {
                        // Table Header Row (pinned to top while scrolling vertically)
                        VStack(spacing: 0) {
                            HStack(spacing: 0) {
                                Text("#")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.secondary)
                                    .frame(width: 40, alignment: .center)
                                    .padding(.vertical, 8)
                                    .background(Color(NSColor.controlBackgroundColor))

                                Divider().frame(height: 24)

                                ForEach(vm.tableColumns, id: \.self) { col in
                                    Text(col)
                                        .font(.system(.caption, design: .monospaced))
                                        .fontWeight(.bold)
                                        .frame(width: columnWidth(for: col), alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 8)
                                        .lineLimit(1)
                                        .background(Color(NSColor.controlBackgroundColor))

                                    Divider().frame(height: 24)
                                }
                            }
                            .background(Color(NSColor.controlBackgroundColor))

                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func columnWidth(for col: String) -> CGFloat {
        if col == "_id" {
            return 220
        }
        return 160
    }
}
