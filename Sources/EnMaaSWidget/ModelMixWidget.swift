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

private struct ModelMixWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let model = WidgetDisplayModel(snapshot: entry.snapshot, kind: .modelMix)

        return Group {
            switch model.state {
            case .setup:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Open EnMaaS to sign in and see model usage."
                )
            case .noData:
                WidgetStateMessageView(
                    stateLabel: model.stateLabel,
                    message: "Model usage will appear after the next refresh."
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
            WidgetHeaderView(title: "Spend by model", periodText: model.periodText)

            if model.state == .stale {
                Text(model.stateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            HStack(alignment: .center, spacing: 12) {
                WidgetDonutChart(
                    slices: model.slices,
                    totalText: model.spendText,
                    metricTitle: "EST. SPEND"
                )
                .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(model.slices, id: \.id) { slice in
                        WidgetLegendRow(slice: slice)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text(model.metricTitle)
                Spacer()
                Text("Through \(model.dataThroughText)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            Text("Last update \(model.lastUpdatedText)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
