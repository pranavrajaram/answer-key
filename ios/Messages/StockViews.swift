import Charts
import SwiftUI

/// "▲ 4.2%" in teal or "▼ 4.2%" in red.
struct ChangeLabel: View {
    let change: Double?

    var body: some View {
        if let change {
            let size = abs(change).formatted(.percent.precision(.fractionLength(1)))
            Text("\(change > 0 ? "▲ " : change < 0 ? "▼ " : "")\(size)")
                .foregroundStyle(change > 0 ? AnyShapeStyle(Color.accent) : change < 0 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .monospacedDigit()
                .accessibilityLabel("\(change < 0 ? "down" : "up") \(size)")
        }
    }
}

struct PriceChart: View {
    let history: [Stock.Point]

    var body: some View {
        let color: Color = (history.last?.price ?? 0) >= (history.first?.price ?? 0) ? .accent : .red
        let prices = history.map(\.price)
        let low = prices.min() ?? 0, high = prices.max() ?? 1
        let room = max((high - low) * 0.15, 0.5)
        Chart(Array(history.enumerated()), id: \.offset) { _, point in
            AreaMark(x: .value("Time", point.date), yStart: .value("Low", low - room), yEnd: .value("Price", point.price))
                .foregroundStyle(color.opacity(0.12))
            LineMark(x: .value("Time", point.date), y: .value("Price", point.price))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartYScale(domain: (low - room)...(high + room))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Price from \(priceText(low)) to \(priceText(high))")
    }
}

/// The plus and minus buttons inside a bubble, where there is no keyboard.
struct StepButton: View {
    let symbol: String
    let label: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }
            .buttonStyle(.bordered)
            .disabled(!isEnabled)
            .accessibilityLabel(label)
    }
}
