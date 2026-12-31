import EnMaaSWidgetKit
import SwiftUI
import WidgetKit

struct MyOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.myOverview.rawValue, provider: SnapshotProvider()) { entry in
            MyOverviewWidgetView(entry: entry)
        }
        .configurationDisplayName("My Overview")
        .description("Spend, requests, tokens, and a recent daily trend.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct MyOverviewWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .myOverview)

        return Group {
            switch model.state {
            case .setup:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Open EnMaaS to sign in and start tracking usage."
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
        VStack(alignment: .leading, spacing: 8) {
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

            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.spendText)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color(red: 1.0, green: 0.70, blue: 0.18))
                    Text("Estimated spend")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Data through \(model.dataThroughText)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Last update \(model.lastUpdatedText)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.spendText)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color(red: 1.0, green: 0.70, blue: 0.18))
                        Text("Estimated spend")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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

                    WidgetDailyTrendChart(trend: model.dailyTrend)
                        .frame(maxWidth: .infinity)
                        .frame(height: 74)
                }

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
}
