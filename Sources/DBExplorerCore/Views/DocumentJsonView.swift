import SwiftUI

public struct DocumentJsonView: View {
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
            List(vm.docItems) { item in
                let isSelected = vm.selectedDocItem?.id == item.id

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("_id: \(item.id)")
                            .font(.system(.caption, design: .monospaced))
                            .fontWeight(.semibold)
                            .foregroundColor(.purple)

                        Spacer()

                        Button("Inspect") {
                            vm.selectedDocItem = item
                            vm.isEditingDoc = false
                        }
                        .controlSize(.mini)
                    }

                    if vm.viewMode == .rawJson {
                        Text(item.rawJson)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.textBackgroundColor))
                            .cornerRadius(6)
                    } else {
                        // Key-value tree summary
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(item.keyValues, id: \.key) { kv in
                                HStack(spacing: 6) {
                                    Text(kv.key + ":")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundColor(.secondary)
                                    Text(kv.value)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.leading, 8)
                    }
                }
                .padding(8)
                .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                .cornerRadius(6)
                .contentShape(Rectangle())
                .onTapGesture {
                    vm.selectedDocItem = item
                    vm.isEditingDoc = false
                }
            }
        }
    }
}
