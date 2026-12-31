import EnMaaSWidgetKit
import SwiftUI
import WidgetKit

struct PersonalDashboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: WidgetKind.personalDashboard.rawValue,
            provider: SnapshotProvider()
        ) { entry in
            PersonalDashboardWidgetView(entry: entry)
        }
        .configurationDisplayName("Personal Dashboard")
        .description("Spend, requests, tokens, model mix, and daily trend.")
        .supportedFamilies([.systemLarge])
    }
}

private struct PersonalDashboardWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(
            snapshot: entry.snapshot,
            kind: .personalDashboard
        )

        return Group {
            switch model.state {
            case .setup:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Open EnMaaS to sign in and see your usage."
                )
            case .noData:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Usage will appear after the next successful refresh."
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
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeaderView(title: "EnMaaS", periodText: model.periodText)

            if model.state == .stale {
                Text(model.stateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            } else if model.isPartial {
                Text(model.stateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.spendText)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color(red: 1.0, green: 0.70, blue: 0.18))
                    Text("Estimated spend · not billed")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.requestText)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color(red: 0.32, green: 0.64, blue: 1.0))
                        Text("Requests")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.tokenText)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color(red: 0.22, green: 0.84, blue: 0.50))
                        Text("Tokens")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            HStack {
                Text("Model mix")
                    .font(.callout.weight(.semibold))
                Spacer()
                Text(model.metricTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .center, spacing: 12) {
                WidgetDonutChart(
                    slices: model.slices,
                    totalText: model.spendText,
                    metricTitle: "EST. SPEND"
                )
                .frame(width: 92, height: 92)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(model.slices, id: \.id) { slice in
                        WidgetLegendRow(slice: slice)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack {
                Text("Daily spend")
                    .font(.callout.weight(.semibold))
                Spacer()
                Text(model.dailyTrend.totalText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            WidgetDailyTrendChart(trend: model.dailyTrend)
                .frame(height: 54)

            HStack {
                Text("Data through \(model.dataThroughText)")
                Spacer()
                Text("Last update \(model.lastUpdatedText)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            if model.dailyTrend.hasPartialDays {
                Text("Partial day is marked in orange.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
