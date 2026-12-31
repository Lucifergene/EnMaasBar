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

struct DailyTrendWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .dailyTrend)
        let trend = model.dailyTrend

        UsageWidgetCard(model: model, title: "Daily spend") {
            VStack(alignment: .leading, spacing: 7) {
                WidgetHeaderView(
                    title: "Daily estimated spend", compactTitle: "Daily spend", periodText: trend.periodText
                )
                if trend.points.isEmpty {
                    WidgetDailyTrendChart(trend: trend)
                } else {
                    GeometryReader { geometry in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                WidgetMetricView(value: trend.totalText, title: "Period total", color: WidgetColor.spend)
                                VStack(alignment: .leading, spacing: 1) {
                                    WidgetCaption(text: trend.peakIsPartial ? "Peak so far" : "Peak day")
                                    Text("\(trend.peakDayText) · \(trend.peakValueText)")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                            }
                            .frame(width: geometry.size.width * 0.35, alignment: .leading)
                            WidgetDailyTrendChart(trend: trend)
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                WidgetFreshnessView(model: model)
            }
        }
    }
}
