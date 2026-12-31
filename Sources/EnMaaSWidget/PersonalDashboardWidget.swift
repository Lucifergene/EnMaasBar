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

struct PersonalDashboardWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .personalDashboard)

        UsageWidgetCard(model: model, title: "EnMaaS · Personal usage") {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeaderView(
                    title: "EnMaaS · Personal usage", compactTitle: "EnMaaS", periodText: model.periodText
                )
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    WidgetMetricView(
                        value: model.spendText, title: "Estimated spend", color: WidgetColor.spend, font: .largeTitle
                    )
                    Spacer(minLength: 0)
                    WidgetCountMetrics(model: model)
                }
                .layoutPriority(1)
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Model mix")
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    WidgetCaption(text: model.metricTitle)
                }
                .layoutPriority(1)
                WidgetModelBreakdown(model: model)
                Divider()
                WidgetDailyTrendChart(trend: model.dailyTrend, showsPeriod: true, showsTotal: true)
                WidgetFreshnessView(model: model)
            }
        }
    }
}
