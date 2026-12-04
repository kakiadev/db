import SwiftUI

public struct AggregationView: View {
    @ObservedObject var vm: ExplorerViewModel

    public init(vm: ExplorerViewModel) {
        self.vm = vm
    }

    public var body: some View {
        HSplitView {
            // Pipeline Editor
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "curlybraces")
                        .foregroundColor(.accentColor)
                    Text("Aggregation Pipeline")
                        .font(.headline)

                    Spacer()

                    Button(action: {
                        Task { await vm.runAggregation() }
                    }) {
                        if vm.isRunningAggregation {
                            HStack(spacing: 4) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Running...")
                            }
                        } else {
                            Label("Run Pipeline", systemImage: "play.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(vm.isRunningAggregation)
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                TextEditor(text: $vm.aggregationPipelineText)
                    .font(.system(.body, design: .monospaced))
                    .padding(6)
                    .background(Color(NSColor.textBackgroundColor))
                    .cornerRadius(6)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
            .frame(minWidth: 280)

            // Results View
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Pipeline Results (\(vm.aggregationResults.count))")
                        .font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                ZStack {
                    if vm.aggregationResults.isEmpty && !vm.isRunningAggregation {
                        VStack(spacing: 8) {
                            Spacer()
                            Image(systemName: "chart.xyaxis.line")
                                .font(.system(size: 32))
                                .foregroundColor(.secondary)
                            Text("Run a pipeline to see results")
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        List(Array(vm.aggregationResults.enumerated()), id: \.offset) { index, doc in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Result #\(index + 1)")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundColor(.secondary)

                                Text(BSONFormatter.documentToPrettyJson(doc))
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(NSColor.textBackgroundColor))
                                    .cornerRadius(6)
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    if vm.isRunningAggregation {
                        ZStack {
                            Color(NSColor.windowBackgroundColor).opacity(0.4)
                                .ignoresSafeArea()

                            VStack(spacing: 12) {
                                ProgressView()
                                    .controlSize(.regular)
                                Text("Executing aggregation pipeline...")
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
                    }
                }
            }
            .frame(minWidth: 320)
        }
    }
}
