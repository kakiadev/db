import SwiftUI

public struct DocumentDetailView: View {
    @ObservedObject var vm: ExplorerViewModel
    @State private var copied: Bool = false

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Document Inspector")
                        .font(.headline)
                    if let item = vm.selectedDocItem {
                        Text("_id: \(item.id)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if let item = vm.selectedDocItem {
                    Button(action: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.rawJson, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copied = false
                        }
                    }) {
                        Label(copied ? "Copied!" : "Copy JSON", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                    }
                    .controlSize(.small)

                    Button(action: {
                        vm.editingDocJson = item.rawJson
                        vm.isEditingDoc = true
                    }) {
                        Label("Edit", systemImage: "pencil")
                            .font(.caption)
                    }
                    .controlSize(.small)

                    Button(role: .destructive, action: {
                        Task { await vm.deleteDocument(item) }
                    }) {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }
                    .controlSize(.small)
                }

                Button(action: {
                    vm.selectedDocItem = nil
                    vm.isEditingDoc = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(Color(NSColor.controlBackgroundColor))

            Divider()

            if let item = vm.selectedDocItem {
                if vm.isEditingDoc {
                    // Editing Mode
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Edit Document JSON:")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.top, 8)
                            .padding(.horizontal, 12)

                        TextEditor(text: $vm.editingDocJson)
                            .font(.system(.body, design: .monospaced))
                            .padding(4)
                            .background(Color(NSColor.textBackgroundColor))
                            .cornerRadius(6)
                            .padding(.horizontal, 12)

                        HStack {
                            Button("Cancel") {
                                vm.isEditingDoc = false
                            }
                            .controlSize(.small)

                            Spacer()

                            Button("Save Changes") {
                                Task { await vm.saveEditedDocument() }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        .padding(12)
                    }
                } else {
                    // Read-only / Key-Value Tree Mode
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(item.keyValues, id: \.key) { kv in
                                HStack(alignment: .top) {
                                    Text(kv.key)
                                        .font(.system(.body, design: .monospaced))
                                        .fontWeight(.semibold)
                                        .foregroundColor(.purple)
                                        .frame(minWidth: 100, alignment: .leading)

                                    Text(kv.type)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.gray.opacity(0.15))
                                        .cornerRadius(4)

                                    Spacer()

                                    Text(kv.value)
                                        .font(.system(.body, design: .monospaced))
                                        .foregroundColor(.primary)
                                        .multilineTextAlignment(.trailing)
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 12)

                                Divider()
                            }

                            // Raw JSON preview section
                            VStack(alignment: .leading, spacing: 6) {
                                Text("RAW JSON")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.secondary)
                                    .padding(.top, 12)

                                Text(item.rawJson)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(NSColor.textBackgroundColor))
                                    .cornerRadius(6)
                            }
                            .padding(12)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 320, idealWidth: 380)
        .background(Color(NSColor.windowBackgroundColor))
    }
}
