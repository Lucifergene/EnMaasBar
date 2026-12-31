import Charts
import SwiftUI

struct DonutSlice: Identifiable, Equatable {
    let id: String
    let label: String
    let value: Decimal
    let formattedValue: String
    let fraction: Decimal
    let detail: String?
    let color: Color

    static let palette: [Color] = [
        Color(red: 0.32, green: 0.64, blue: 1.0),
        Color(red: 1.0, green: 0.70, blue: 0.18),
        Color(red: 0.67, green: 0.56, blue: 0.97),
        Color(red: 0.22, green: 0.84, blue: 0.50),
    ]

    static let otherColor = Color(red: 0.35, green: 0.42, blue: 0.51)
}

struct DonutView: View {
    let slices: [DonutSlice]
    let metricTitle: String
    let totalText: String
    let accessibilitySummary: String
    var diameter: CGFloat = 148

    var body: some View {
        if slices.isEmpty {
            ContentUnavailableView(
                "No model data",
                systemImage: "chart.pie",
                description: Text("No trustworthy model breakdown is available for this period.")
            )
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Chart {
                        ForEach(slices) { slice in
                            SectorMark(
                                angle: .value(
                                    slice.label,
                                    NSDecimalNumber(decimal: slice.value).doubleValue
                                ),
                                innerRadius: .ratio(0.58)
                            )
                            .foregroundStyle(slice.color)
                        }
                    }
                    .chartLegend(.hidden)
                    .frame(width: diameter, height: diameter)

                    VStack(spacing: 2) {
                        Text(totalText)
                        .font(.callout.weight(.semibold).monospacedDigit())
                        Text(metricTitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilitySummary)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(slices) { slice in
                        legendRow(slice)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func legendRow(_ slice: DonutSlice) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(slice.color)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text(slice.label)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if let detail = slice.detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text("\(slice.formattedValue) · \(percentText(slice.fraction))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(slice.label), \(slice.formattedValue), \(percentText(slice.fraction))"
                + (slice.detail.map { ", \($0)" } ?? "")
        )
    }

    private func percentText(_ fraction: Decimal) -> String {
        let percent = NSDecimalNumber(decimal: fraction * 100).doubleValue
        return String(format: "%.1f%%", percent)
    }
}
