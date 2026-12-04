import SwiftUI

public struct NewDocumentSheet: View {
    @ObservedObject var vm: ExplorerViewModel
    @Environment(\.dismiss) private var dismiss

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 16) {
            HStack {
                Image(systemName: "plus.doc.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Insert New Document")
                        .font(.headline)
                    if let db = vm.selectedDatabase, let col = vm.selectedCollection {
                        Text("Into \(db).\(col)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Document JSON:")
                    .font(.caption)
                    .fontWeight(.semibold)

                TextEditor(text: $vm.newDocJson)
                    .font(.system(.body, design: .monospaced))
                    .padding(6)
                    .background(Color(NSColor.textBackgroundColor))
                    .cornerRadius(6)
            }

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
                .cornerRadius(6)
            }

            HStack {
                Button("Cancel") {
                    vm.isShowingNewDocSheet = false
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Insert Document") {
                    Task {
                        await vm.insertNewDocument()
                        if vm.queryError == nil {
                            dismiss()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 380)
    }
}
