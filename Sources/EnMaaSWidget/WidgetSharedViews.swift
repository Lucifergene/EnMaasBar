import Charts
import EnMaaSCore
import EnMaaSWidgetKit
import SwiftUI
import WidgetKit

enum WidgetColor {
    static let background = Color(red: 0.07, green: 0.10, blue: 0.15)
    static let spend = Color(red: 1, green: 0.70, blue: 0.18)
    static let requests = Color(red: 0.32, green: 0.64, blue: 1)
    static let tokens = Color(red: 0.22, green: 0.84, blue: 0.50)
}

struct UsageWidgetCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode

    let model: WidgetDisplayModel
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        Group {
            if model.hasUsage {
                content()
            } else {
                WidgetStateMessageView(title: title, model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, showsBackground && renderingMode == .fullColor ? .dark : colorScheme)
        .containerBackground(for: .widget) {
            WidgetColor.background
        }
        .widgetURL(model.deepLinkURL)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.accessibilitySummary)
        .privacySensitive(model.hasUsage)
    }
}

struct WidgetHeaderView: View {
    let title: String
    var compactTitle: String? = nil
    let periodText: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            header(title)
            header(compactTitle ?? title)
        }
        .layoutPriority(1)
    }

    private func header(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(text)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 0)
            WidgetCaption(text: periodText)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct WidgetCaption: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Color.primary.opacity(renderingMode == .fullColor ? 0.70 : 0.90))
            .lineLimit(1)
    }
}

struct WidgetFreshnessView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let model: WidgetDisplayModel
    var stacked = false

    private var coverage: String {
        "Through \(model.dataThroughText)"
    }

    private var status: String? {
        if model.state == .stale {
            return model.isPartial ? "Stale · Partial" : "Stale"
        }
        return model.isPartial ? "Partial" : nil
    }

    private var updated: some View {
        WidgetCaption(text: "Updated \(model.lastUpdatedText)")
    }

    private var coverageLine: some View {
        HStack(spacing: 4) {
            WidgetCaption(text: coverage)
            if let status {
                statusText("· \(status)")
            }
        }
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(renderingMode == .fullColor ? WidgetColor.spend : Color.primary)
            .lineLimit(1)
    }

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        coverageLine
                        VStack(alignment: .leading, spacing: 2) {
                            WidgetCaption(text: coverage)
                            if let status {
                                statusText(status)
                            }
                        }
                    }
                    updated
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        coverageLine
                        Spacer(minLength: 0)
                        updated
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        coverageLine
                        updated
                    }
                }
            }
        }
        .layoutPriority(1)
    }
}

private struct WidgetStateMessageView: View {
    let title: String
    let model: WidgetDisplayModel

    private var isSetup: Bool { model.state == .setup }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.state == .stale ? "No recent data" : model.stateLabel)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(isSetup ? "Open EnMaasBar to connect your account." : "Waiting for a refresh.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !isSetup {
                WidgetFreshnessView(model: model, stacked: true)
            }
        }
    }
}

struct WidgetMetricView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let value: String
    let title: String
    let color: Color
    var font: Font = .title2

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(font.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(renderingMode == .fullColor ? color : Color.primary)
            WidgetCaption(text: title)
        }
    }
}

struct WidgetCountMetrics: View {
    let model: WidgetDisplayModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            WidgetMetricView(value: model.requestText, title: "Requests", color: WidgetColor.requests, font: .callout)
            WidgetMetricView(value: model.tokenText, title: "Tokens", color: WidgetColor.tokens, font: .callout)
        }
    }
}

struct WidgetDailyTrendChart: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let trend: DailyTrendSummary
    var showsPeriod = false
    var showsTotal = false

    private var barColor: Color {
        renderingMode == .fullColor ? WidgetColor.requests : .primary
    }

    var body: some View {
        if trend.points.isEmpty {
            Text("No daily history")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if showsPeriod {
                    HStack(spacing: 4) {
                        Text(showsTotal ? "Daily spend · \(trend.totalText)" : "Daily spend")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        WidgetCaption(text: trend.periodText)
                    }
                    .layoutPriority(1)
                }
                GeometryReader { geometry in
                    plot(size: geometry.size)
                }
                if trend.hasPartialDays || trend.days.contains(where: { $0.point == nil }) {
                    HStack(spacing: 8) {
                        if trend.hasPartialDays {
                            HStack(spacing: 4) {
                                PartialDayHatch()
                                    .stroke(barColor, lineWidth: 1)
                                    .frame(width: 10, height: 8)
                                    .clipped()
                                WidgetCaption(text: "Partial day")
                            }
                        }
                        if trend.days.contains(where: { $0.point == nil }) {
                            WidgetCaption(text: "Gaps: no data")
                        }
                    }
                    .layoutPriority(1)
                }
            }
        }
    }

    private func plot(size: CGSize) -> some View {
        let values = trend.points.map { NSDecimalNumber(decimal: $0.spendUSD).doubleValue }
        let minimum = min(values.min() ?? 0, 0)
        let maximum = max(values.max() ?? 0, 0)
        let range = max(maximum - minimum, .leastNonzeroMagnitude)
        let height = max(size.height - 2, 0)
        let baseline = maximum == 0 && minimum == 0 ? height : CGFloat(maximum / range) * height
        let slotWidth = size.width / CGFloat(max(trend.days.count, 1))
        let barWidth = min(slotWidth * 0.63, 34)

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.secondary.opacity(0.35))
                .frame(height: 1)
                .offset(y: baseline)
            ForEach(Array(trend.days.enumerated()), id: \.element.id) { index, day in
                if let point = day.point {
                    let spend = NSDecimalNumber(decimal: point.spendUSD).doubleValue
                    let barHeight = min(max(CGFloat(abs(spend) / range) * height, 1), height)
                    let markHeight = max(barHeight, point.isPartial ? min(3, height) : 0)
                    let y = spend < 0 ? baseline : max(baseline - markHeight, 0)

                    bar(partial: point.isPartial, height: barHeight)
                        .frame(width: barWidth, height: markHeight)
                        .offset(x: (CGFloat(index) + 0.5) * slotWidth - barWidth / 2, y: y)
                }
            }
        }.frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func bar(partial: Bool, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(2, height / 2))
        if partial {
            shape.fill(barColor.opacity(0.18))
                .overlay {
                    PartialDayHatch()
                        .stroke(barColor, lineWidth: 1.5)
                        .clipShape(shape)
                }
        } else {
            shape.fill(barColor)
        }
    }
}

private struct PartialDayHatch: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in stride(from: -rect.height, through: rect.width, by: 5) {
                path.move(to: CGPoint(x: x, y: rect.height))
                path.addLine(to: CGPoint(x: x + rect.height, y: 0))
            }
        }
    }
}

struct WidgetModelBreakdown: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let model: WidgetDisplayModel

    var body: some View {
        if model.slices.isEmpty {
            Text("No model spend")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ModelBreakdownLayout {
                GeometryReader { geometry in
                    let diameter = min(geometry.size.width, geometry.size.height)
                    donut(diameter: diameter)
                        .frame(width: diameter, height: diameter)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.slices, id: \.id) { slice in
                        legendRow(slice)
                    }
                }
            }
        }
    }

    private func donut(diameter: CGFloat) -> some View {
        Chart(model.slices, id: \.id) { slice in
            SectorMark(
                angle: .value("Model spend", NSDecimalNumber(decimal: slice.value).doubleValue),
                innerRadius: .ratio(0.72)
            )
            .foregroundStyle(segmentColor(slice.colorIndex))
        }
        .chartLegend(.hidden)
        .overlay {
            Text(model.modelSpendText)
                .font(.headline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: diameter * 0.67)
        }
    }

    private func legendRow(_ slice: WidgetSlice) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(segmentColor(slice.colorIndex))
                .frame(width: 8, height: 8)
            Text(slice.label)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(WidgetDisplayModel.shareText(slice.share))
                .font(.callout.weight(.medium).monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func segmentColor(_ index: Int) -> Color {
        let colors = [
            WidgetColor.requests, WidgetColor.spend,
            Color(red: 0.67, green: 0.56, blue: 0.97),
            Color(red: 0.55, green: 0.62, blue: 0.71),
        ]
        let shades = [1.0, 0.70, 0.48, 0.30]
        return renderingMode == .fullColor ? colors[index] : .primary.opacity(shades[index])
    }
}

private struct ModelBreakdownLayout: Layout {
    private let spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealLegend = subviews[1].sizeThatFits(.unspecified)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? idealLegend.width + idealLegend.height + spacing
        let proposedHeight = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? idealLegend.height
        let chartWidth = min(width * 0.35, proposedHeight)
        let legendWidth = max(width - chartWidth - spacing, 0)
        let legendHeight = subviews[1].sizeThatFits(ProposedViewSize(width: legendWidth, height: nil)).height
        return CGSize(width: width, height: max(proposedHeight, legendHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let chartWidth = min(bounds.width * 0.35, bounds.height)
        let legendWidth = max(bounds.width - chartWidth - spacing, 0)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: chartWidth, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + chartWidth + spacing, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: legendWidth, height: bounds.height)
        )
    }
}
