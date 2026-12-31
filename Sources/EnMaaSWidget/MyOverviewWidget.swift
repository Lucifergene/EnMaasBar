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

struct MyOverviewWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .myOverview)

        UsageWidgetCard(model: model, title: "EnMaaS") {
            VStack(alignment: .leading, spacing: 7) {
                WidgetHeaderView(title: "EnMaaS", periodText: model.periodText)
                if family == .systemSmall {
                    WidgetMetricView(
                        value: model.spendText, title: "Estimated spend", color: WidgetColor.spend, font: .largeTitle
                    )
                    .frame(maxHeight: .infinity, alignment: .leading)
                    WidgetFreshnessView(model: model, stacked: true)
                } else {
                    GeometryReader { geometry in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                WidgetMetricView(
                                    value: model.spendText, title: "Estimated spend", color: WidgetColor.spend
                                )
                                WidgetCountMetrics(model: model)
                            }
                            .frame(width: geometry.size.width * 0.42, alignment: .leading)
                            WidgetDailyTrendChart(trend: model.dailyTrend, showsPeriod: true)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    WidgetFreshnessView(model: model)
                }
            }
        }
    }
}
