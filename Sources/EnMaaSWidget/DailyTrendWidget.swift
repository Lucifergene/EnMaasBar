import EnMaaSWidgetKit
import SwiftUI
import WidgetKit

struct DailyTrendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.dailyTrend.rawValue, provider: SnapshotProvider()) { entry in
            DailyTrendWidgetView(entry: entry)
        }
        .configurationDisplayName("Daily Trend")
        .description("Daily estimated spend with total and peak day.")
        .supportedFamilies([.systemMedium])
    }
}

private struct DailyTrendWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .dailyTrend)

        return Group {
            switch model.state {
            case .setup:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Open EnMaaS to sign in and see daily usage."
                )
            case .noData:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Daily usage will appear after the next refresh."
                )
            case .stale, .ready:
                content(model)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(model.deepLinkURL)
        .accessibilityLabel(model.accessibilitySummary)
    }

    @ViewBuilder
    private func content(_ model: WidgetDisplayModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeaderView(title: "Daily estimated spend", periodText: model.periodText)

            if model.state == .stale {
                Text(model.stateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.dailyTrend.totalText)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color(red: 1.0, green: 0.70, blue: 0.18))
                    Text("Total")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Peak day")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(model.dailyTrend.peakDayText) · \(model.dailyTrend.peakValueText)")
                        .font(.caption.weight(.semibold))
                }

                WidgetDailyTrendChart(trend: model.dailyTrend)
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
            }

            HStack {
                Text("Data through \(model.dataThroughText)")
                Spacer()
                Text("Last update \(model.lastUpdatedText)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            if model.dailyTrend.hasPartialDays {
                Text("Partial day is marked in orange and is not a complete day.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
