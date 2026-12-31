import EnMaaSWidgetKit
import SwiftUI
import WidgetKit

struct ModelMixWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.modelMix.rawValue, provider: SnapshotProvider()) { entry in
            ModelMixWidgetView(entry: entry)
        }
        .configurationDisplayName("Model Mix")
        .description("Share of estimated spend by model.")
        .supportedFamilies([.systemMedium])
    }
}

struct ModelMixWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .modelMix)

        UsageWidgetCard(model: model, title: "Estimated spend by model") {
            VStack(alignment: .leading, spacing: 7) {
                WidgetHeaderView(
                    title: "Estimated spend by model", compactTitle: "Est. spend by model", periodText: model.periodText
                )
                WidgetModelBreakdown(model: model)
                WidgetFreshnessView(model: model)
            }
        }
    }
}
