import SwiftUI
import Charts

/// Chart visualization of a query result set (bar / line / area / pie).
public struct ResultsChartView: View {
    let result: EngineQueryResult

    @State private var kind: Kind = .bar
    @State private var categoryIndex: Int = 0
    @State private var selectedSeries: Set<Int> = []

    public enum Kind: String, CaseIterable, Identifiable {
        case bar, line, area, pie
        public var id: String { rawValue }
        var icon: String {
            switch self {
            case .bar: return "chart.bar.fill"
            case .line: return "chart.xyaxis.line"
            case .area: return "chart.line.uptrend.xyaxis"
            case .pie: return "chart.pie.fill"
            }
        }
    }

    public init(result: EngineQueryResult) {
        self.result = result
    }

    private var numericIndices: [Int] {
        result.columns.indices.filter { col in
            var seen = 0
            var numeric = 0
            for row in result.rows.prefix(80) {
                guard col < row.count, let raw = row[col], !raw.isEmpty else { continue }
                seen += 1
                if Double(raw.replacingOccurrences(of: ",", with: "")) != nil { numeric += 1 }
            }
            return seen > 0 && numeric * 2 >= seen
        }
    }

    private var categoryCandidates: [Int] {
        let nums = Set(numericIndices)
        let rest = result.columns.indices.filter { !nums.contains($0) }
        return rest.isEmpty ? Array(result.columns.indices) : rest
    }

    private var activeSeries: [Int] {
        let nums = numericIndices
        if selectedSeries.isEmpty { return Array(nums.prefix(kind == .pie ? 1 : 6)) }
        return nums.filter { selectedSeries.contains($0) }
    }

    private var points: [Point] {
        let cat = min(max(categoryIndex, 0), max(result.columns.count - 1, 0))
        let series = activeSeries
        var out: [Point] = []
        let cap = kind == .pie ? 24 : 200
        for (rowIndex, row) in result.rows.prefix(cap).enumerated() {
            let label: String
            if cat < row.count, let raw = row[cat], !raw.isEmpty {
                label = raw
            } else {
                label = "#\(rowIndex + 1)"
            }
            for s in series {
                let raw = s < row.count ? row[s] : nil
                let value = raw.flatMap { Double($0.replacingOccurrences(of: ",", with: "")) } ?? 0
                out.append(Point(
                    id: "\(rowIndex).\(s)",
                    label: label,
                    series: result.columns.indices.contains(s) ? result.columns[s] : "value",
                    value: value
                ))
            }
        }
        return out
    }

    public var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            if numericIndices.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 28))
                        .foregroundColor(.secondary)
                    Text("No numeric columns to chart")
                        .foregroundColor(.secondary)
                    Text("Run a query that returns numbers (counts, amounts, timestamps as unix, …).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                chart
                    .padding(16)
            }
        }
        .onAppear { bootstrapSelection() }
        .onChange(of: result.columns) { _ in bootstrapSelection() }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("Type", selection: $kind) {
                ForEach(Kind.allCases) { item in
                    Label(item.rawValue.capitalized, systemImage: item.icon).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            if !categoryCandidates.isEmpty {
                Picker("Category", selection: $categoryIndex) {
                    ForEach(categoryCandidates, id: \.self) { i in
                        Text(result.columns[i]).tag(i)
                    }
                }
                .frame(maxWidth: 180)
            }

            if kind != .pie && numericIndices.count > 1 {
                Menu("Series") {
                    ForEach(numericIndices, id: \.self) { i in
                        Button(action: { toggleSeries(i) }) {
                            HStack {
                                Text(result.columns[i])
                                if selectedSeries.contains(i) || (selectedSeries.isEmpty && activeSeries.contains(i)) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }

            Spacer()
            Text("\(min(result.rowCount, kind == .pie ? 24 : 200)) of \(result.rowCount) rows")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(NSColor.controlBackgroundColor))
    }

    @ViewBuilder
    private var chart: some View {
        let data = points
        switch kind {
        case .bar:
            Chart(data) { point in
                BarMark(
                    x: .value("Category", point.label),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(by: .value("Series", point.series))
            }
        case .line:
            Chart(data) { point in
                LineMark(
                    x: .value("Category", point.label),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(by: .value("Series", point.series))
                PointMark(
                    x: .value("Category", point.label),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(by: .value("Series", point.series))
            }
        case .area:
            Chart(data) { point in
                AreaMark(
                    x: .value("Category", point.label),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(by: .value("Series", point.series))
            }
        case .pie:
            pieChart(pieSlices(from: data))
        }
    }

    @ViewBuilder
    private func pieChart(_ slices: [Point]) -> some View {
        // SectorMark needs macOS 14; this SDK is 13, so pie is a ranked horizontal bar.
        Chart(slices) { slice in
            BarMark(
                x: .value("Value", slice.value),
                y: .value("Label", slice.label)
            )
            .foregroundStyle(by: .value("Label", slice.label))
        }
    }

    private func pieSlices(from data: [Point]) -> [Point] {
        let grouped = Dictionary(grouping: data, by: { $0.label })
        var slices = grouped.map { key, items in
            Point(id: key, label: key, series: items.first?.series ?? "value", value: items.reduce(0) { $0 + $1.value })
        }
        .sorted { $0.value > $1.value }
        if slices.count > 12 {
            let head = Array(slices.prefix(11))
            let rest = slices.dropFirst(11).reduce(0) { $0 + $1.value }
            slices = head + [Point(id: "__other", label: "Other", series: head.first?.series ?? "value", value: rest)]
        }
        return slices
    }

    private func bootstrapSelection() {
        if let firstCat = categoryCandidates.first {
            categoryIndex = firstCat
        }
        selectedSeries = Set(numericIndices.prefix(kind == .pie ? 1 : 3))
    }

    private func toggleSeries(_ index: Int) {
        if selectedSeries.contains(index) {
            selectedSeries.remove(index)
        } else {
            selectedSeries.insert(index)
        }
        if selectedSeries.isEmpty, let first = numericIndices.first {
            selectedSeries.insert(first)
        }
    }

    struct Point: Identifiable {
        let id: String
        let label: String
        let series: String
        let value: Double
    }
}
