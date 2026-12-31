import Charts
import EnMaaSCore
import EnMaaSWidgetKit
import SwiftUI

let widgetPalette: [Color] = [
    Color(red: 0.32, green: 0.64, blue: 1.0),
    Color(red: 1.0, green: 0.70, blue: 0.18),
    Color(red: 0.67, green: 0.56, blue: 0.97),
    Color(red: 0.35, green: 0.42, blue: 0.51),
]

func widgetColor(for index: Int) -> Color {
    widgetPalette[index % widgetPalette.count]
}

struct WidgetHeaderView: View {
    let title: String
    let periodText: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.headline)
            Spacer()
            Text(periodText)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct WidgetStateMessageView: View {
    let stateLabel: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "exclamationmark.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(stateLabel)
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WidgetDailyTrendChart: View {
    let trend: DailyTrendSummary

    var body: some View {
        if trend.points.isEmpty {
            Text("No daily history")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart {
                ForEach(trend.points, id: \.day) { point in
                    BarMark(
                        x: .value("Day", point.day),
                        y: .value("Spend", NSDecimalNumber(decimal: point.spendUSD).doubleValue)
                    )
                    .foregroundStyle(
                        point.isPartial
                            ? Color.orange
                            : Color(red: 0.32, green: 0.64, blue: 1.0)
                    )
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
        }
    }
}

struct WidgetDonutChart: View {
    let slices: [WidgetSlice]
    let totalText: String
    let metricTitle: String

    var body: some View {
        if slices.isEmpty {
            Text("No model data")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ZStack {
                Chart {
                    ForEach(slices, id: \.id) { slice in
                        SectorMark(
                            angle: .value(
                                slice.label,
                                NSDecimalNumber(decimal: slice.value).doubleValue
                            ),
                            innerRadius: .ratio(0.60)
                        )
                        .foregroundStyle(widgetColor(for: slice.colorIndex))
                    }
                }
                .chartLegend(.hidden)

                VStack(spacing: 1) {
                    Text(totalText)
                        .font(.headline.monospacedDigit())
                    Text(metricTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }
}

struct WidgetLegendRow: View {
    let slice: WidgetSlice

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(widgetColor(for: slice.colorIndex))
                .frame(width: 7, height: 7)

            Text(slice.label)
                .font(.caption)
                .lineLimit(1)

            Spacer()

            Text(percentText(slice.share))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(slice.label), \(percentText(slice.share))"
                + (slice.detail.map { ", \($0)" } ?? "")
        )
    }

    private func percentText(_ fraction: Decimal) -> String {
        let percent = NSDecimalNumber(decimal: fraction * 100).doubleValue
        return String(format: "%.0f%%", percent)
    }
}
