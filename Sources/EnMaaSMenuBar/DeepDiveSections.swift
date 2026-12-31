import Charts
import EnMaaSCore
import Foundation
import SwiftUI

enum DeepDiveChartMetric: String, CaseIterable, Identifiable {
    case dollars
    case tokens

    var id: Self { self }

    var title: String {
        switch self {
        case .dollars: "Dollars"
        case .tokens: "Tokens"
        }
    }

    var axisTitle: String {
        switch self {
        case .dollars: "Est. spend"
        case .tokens: "Tokens"
        }
    }

    func value(for metrics: UsageMetrics) -> Decimal {
        switch self {
        case .dollars:
            metrics.estimatedSpendUSD
        case .tokens:
            Decimal(metrics.totalTokens)
        }
    }

    func format(_ value: Decimal) -> String {
        switch self {
        case .dollars:
            formatCompactUSD(value)
        case .tokens:
            formatTokenCount(NSDecimalNumber(decimal: value).int64Value)
        }
    }
}
enum DeepDiveModelSortKey {
    case model
    case requests
    case tokens
    case spend
    case share
}

struct DeepDiveDailyPoint: Equatable, Identifiable {
    let id: String
    let date: Date
    let value: Decimal?
    let formattedValue: String
    let isPartial: Bool
    let isMissing: Bool
}

struct DeepDiveTokenCategory: Equatable, Identifiable {
    let label: String
    let valueText: String

    var id: String { label }
}

struct DeepDiveModelRow: Equatable, Identifiable {
    let model: String
    let provider: String
    let requests: Int64
    let tokens: Int64
    let spend: Decimal?
    let share: Decimal?
    let requestsText: String
    let tokensText: String
    let spendText: String
    let shareText: String
    let categories: [DeepDiveTokenCategory]

    var id: String { model }
}

struct DeepDiveProviderRow: Equatable, Identifiable {
    let provider: String
    let requests: Int64
    let tokens: Int64
    let spend: Decimal?
    let requestsText: String
    let tokensText: String
    let spendText: String

    var id: String { provider }
}

struct DeepDiveCatalogRow: Equatable, Identifiable {
    let id: String
    let ownedBy: String
    let providersText: String
    let routingText: String
}

struct DeepDiveModel {
    static let maximumInclusiveDays = 730

    let snapshot: UsageSnapshot?
    let selection: UsageSelection
    let catalog: [ModelCatalogEntry]
    let now: Date

    var costAvailable: Bool {
        snapshot?.report.canDisplayEstimatedUSD ?? false
    }

    private var window: UsageWindow? {
        try? selection.window(now: now)
    }

    var dailyPeriodText: String {
        guard let window else { return "Invalid range" }
        return "\(formatUTCDate(window.start)) to \(formatUTCDate(window.end)) UTC"
    }

    var axisDates: [Date] {
        guard let window else { return [] }
        let allDates = Self.dates(in: window)
        guard allDates.count > 5 else { return allDates }

        let lastIndex = allDates.count - 1
        let labelIndices = Set([
            0,
            lastIndex / 4,
            lastIndex / 2,
            3 * lastIndex / 4,
            lastIndex,
        ]).sorted()
        return labelIndices.map { allDates[$0] }
    }

    var axisLabels: [String] {
        axisDates.map(formatUTCDate)
    }

    func subtitle(for metric: DeepDiveChartMetric) -> String {
        switch metric {
        case .dollars:
            "EnMaaS · estimated spend per day"
        case .tokens:
            "EnMaaS · tokens per day"
        }
    }

    var historyWindows: [UsageWindow] {
        window?.split(maxInclusiveDays: Self.maximumInclusiveDays) ?? []
    }

    var areBreakdownsAvailable: Bool {
        guard let window else { return false }
        return window.inclusiveDayCount <= Self.maximumInclusiveDays
    }

    var breakdownAvailabilityText: String {
        guard window != nil else {
            return "Deep-dive breakdowns are unavailable for an invalid range."
        }
        guard areBreakdownsAvailable else {
            return "Model, provider, and daily breakdowns are unavailable for ranges longer than 730 days."
        }
        guard snapshot != nil else {
            return "Deep-dive data is not available yet."
        }
        return "Model, provider, and daily breakdowns are available for this range."
    }

    var providerDisclosureTitle: String {
        "Providers · EnMaaS · selected period"
    }

    var catalogDisclosureTitle: String {
        "Model catalog"
    }

    var dailyRows: [DailyUsageRow] {
        guard areBreakdownsAvailable else { return [] }
        return snapshot?.dailyRows ?? []
    }

    var modelRows: [DeepDiveModelRow] {
        modelRows(sortedBy: .spend, ascending: false)
    }

    var providerRows: [DeepDiveProviderRow] {
        guard areBreakdownsAvailable else { return [] }
        let rows = (snapshot?.providerRows ?? []).map { Self.providerRow($0, costAvailable: costAvailable) }
        return rows.sorted { left, right in
            if costAvailable {
                return (left.spend ?? .zero) > (right.spend ?? .zero)
            }
            return left.requests > right.requests
        }
    }

    var catalogRows: [DeepDiveCatalogRow] {
        catalog.map(Self.catalogRow).sorted { $0.id < $1.id }
    }

    func dailyPoints(for metric: DeepDiveChartMetric) -> [DeepDiveDailyPoint] {
        guard areBreakdownsAvailable,
              let window,
              let snapshot else {
            return []
        }

        let rowsByDay = Dictionary(uniqueKeysWithValues: snapshot.dailyRows.map { ($0.day, $0) })
        return Self.dates(in: window).map { date in
            let day = formatUTCDate(date)
            guard let row = rowsByDay[day] else {
                return DeepDiveDailyPoint(
                    id: day,
                    date: date,
                    value: .zero,
                    formattedValue: "Missing",
                    isPartial: false,
                    isMissing: true
                )
            }

            let value = metric.value(for: row.metrics)
            let displayable = metric != .dollars || costAvailable
            return DeepDiveDailyPoint(
                id: day,
                date: date,
                value: displayable ? value : nil,
                formattedValue: displayable ? metric.format(value) : "Unavailable",
                isPartial: row.partial,
                isMissing: false
            )
        }
    }

    func modelRows(sortedBy key: DeepDiveModelSortKey, ascending: Bool) -> [DeepDiveModelRow] {
        guard areBreakdownsAvailable else { return [] }
        let sourceRows = snapshot?.modelRows ?? []
        let totalSpend = costAvailable ? Self.totalSpend(in: sourceRows) : nil
        let rows = sourceRows.map { Self.modelRow($0, totalSpend: totalSpend) }
        let effectiveKey: DeepDiveModelSortKey
        if !costAvailable, key == .spend || key == .share {
            effectiveKey = .requests
        } else {
            effectiveKey = key
        }

        return rows.sorted { left, right in
            let ordered: Bool
            switch effectiveKey {
            case .model:
                ordered = left.model.localizedStandardCompare(right.model) == .orderedAscending
            case .requests:
                ordered = left.requests < right.requests
            case .tokens:
                ordered = left.tokens < right.tokens
            case .spend:
                ordered = (left.spend ?? .zero) < (right.spend ?? .zero)
            case .share:
                ordered = (left.share ?? .zero) < (right.share ?? .zero)
            }
            return ascending ? ordered : !ordered
        }
    }

    private static func dates(in window: UsageWindow) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var dates: [Date] = []
        var current = window.start
        while current <= window.end {
            dates.append(current)
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return dates
    }

    private static func modelRow(
        _ row: ModelUsageRow,
        totalSpend: Decimal?
    ) -> DeepDiveModelRow {
        let metrics = row.metrics
        let spend: Decimal? = totalSpend == nil ? nil : metrics.estimatedSpendUSD
        let share: Decimal?
        let shareText: String
        if let totalSpend, totalSpend > 0 {
            let shareValue = metrics.estimatedSpendUSD / totalSpend
            share = shareValue
            shareText = percentText(shareValue)
        } else if totalSpend == nil {
            share = .zero
            shareText = "Unavailable"
        } else {
            share = .zero
            shareText = "0.0%"
        }
        return DeepDiveModelRow(
            model: row.model,
            provider: row.provider,
            requests: metrics.requests,
            tokens: metrics.totalTokens,
            spend: spend,
            share: share,
            requestsText: String(metrics.requests),
            tokensText: String(metrics.totalTokens),
            spendText: spend.map(formatCompactUSD) ?? "Unavailable",
            shareText: shareText,
            categories: [
                DeepDiveTokenCategory(label: "Requests", valueText: String(metrics.requests)),
                DeepDiveTokenCategory(label: "Input tokens", valueText: String(metrics.inputTokens)),
                DeepDiveTokenCategory(label: "Output tokens", valueText: String(metrics.outputTokens)),
                DeepDiveTokenCategory(label: "Total tokens", valueText: String(metrics.totalTokens)),
                DeepDiveTokenCategory(label: "Cache read", valueText: String(metrics.cacheReadTokens)),
                DeepDiveTokenCategory(label: "Cache write", valueText: String(metrics.cacheWriteTokens)),
                DeepDiveTokenCategory(label: "Reasoning", valueText: String(metrics.reasoningTokens)),
            ]
        )
    }

    private static func totalSpend(in rows: [ModelUsageRow]) -> Decimal? {
        var total = Decimal.zero
        for row in rows {
            var sum = Decimal()
            var spend = row.metrics.estimatedSpendUSD
            guard NSDecimalAdd(&sum, &total, &spend, .plain) == .noError else {
                return nil
            }
            total = sum
        }
        return total
    }

    private static func percentText(_ fraction: Decimal) -> String {
        let percent = NSDecimalNumber(decimal: fraction * 100).doubleValue
        return String(format: "%.1f%%", percent)
    }

    private static func providerRow(
        _ row: ProviderUsageRow,
        costAvailable: Bool
    ) -> DeepDiveProviderRow {
        let spend: Decimal? = costAvailable ? row.metrics.estimatedSpendUSD : nil
        return DeepDiveProviderRow(
            provider: row.provider,
            requests: row.metrics.requests,
            tokens: row.metrics.totalTokens,
            spend: spend,
            requestsText: String(row.metrics.requests),
            tokensText: String(row.metrics.totalTokens),
            spendText: spend.map(formatCompactUSD) ?? "Unavailable"
        )
    }

    private static func catalogRow(_ entry: ModelCatalogEntry) -> DeepDiveCatalogRow {
        let providersText = entry.providers.joined(separator: ", ")
        return DeepDiveCatalogRow(
            id: entry.id,
            ownedBy: entry.ownedBy,
            providersText: providersText,
            routingText: "\(entry.id) · owned by \(entry.ownedBy) · providers: \(providersText)"
        )
    }
}

struct DeepDiveSectionsView: View {
    let model: DeepDiveModel
    @ObservedObject var stateModel: DashboardWindowStateModel

    var body: some View {
        modelCard
    }

    private var modelCard: some View {
        DeepDiveCard(
            title: "Model detail",
            subtitle: "EnMaaS · selected period",
            period: model.dailyPeriodText
        ) {
            if !model.areBreakdownsAvailable {
                Text(model.breakdownAvailabilityText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if model.modelRows.isEmpty {
                Text("No model breakdown is available for this period.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                modelTable
            }

            providerDisclosure
            catalogDisclosure
        }
    }

    private var modelTable: some View {
        let rows = model.modelRows(
            sortedBy: stateModel.modelSortKey,
            ascending: stateModel.modelSortAscending
        )

        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                sortHeader("MODEL", key: .model)
                    .frame(maxWidth: .infinity, alignment: .leading)
                sortHeader("REQUESTS", key: .requests)
                    .frame(minWidth: 70, alignment: .trailing)
                sortHeader("TOKENS", key: .tokens)
                    .frame(minWidth: 70, alignment: .trailing)
                sortHeader("EST. SPEND", key: .spend)
                    .frame(minWidth: 85, alignment: .trailing)
                sortHeader("SHARE", key: .share)
                    .frame(minWidth: 60, alignment: .trailing)
            }

            ForEach(rows) { row in
                GridRow {
                    DisclosureGroup(isExpanded: expansion(for: row.id)) {
                        tokenCategoryGrid(row)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.model)
                                .font(.callout.weight(.medium))
                            Text(row.provider)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Text(row.requestsText)
                        .font(.callout.monospacedDigit())
                        .frame(minWidth: 70, alignment: .trailing)
                    Text(row.tokensText)
                        .font(.callout.monospacedDigit())
                        .frame(minWidth: 70, alignment: .trailing)
                    Text(row.spendText)
                        .font(.callout.monospacedDigit())
                        .frame(minWidth: 85, alignment: .trailing)
                    Text(row.shareText)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 60, alignment: .trailing)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(
                    "\(row.model), \(row.requestsText) requests, \(row.tokensText) tokens, estimated spend \(row.spendText), share \(row.shareText)"
                )
            }
        }
    }

    private func sortHeader(_ title: String, key: DeepDiveModelSortKey) -> some View {
        Button {
            if stateModel.modelSortKey == key {
                stateModel.modelSortAscending.toggle()
            } else {
                stateModel.modelSortKey = key
                stateModel.modelSortAscending = false
            }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                if stateModel.modelSortKey == key {
                    Image(
                        systemName: stateModel.modelSortAscending
                            ? "arrow.up" : "arrow.down"
                    )
                        .font(.caption2)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.link)
        .accessibilityLabel(
            "Sort by \(title), currently \(stateModel.modelSortAscending ? "ascending" : "descending")"
        )
    }

    private func expansion(for modelID: String) -> Binding<Bool> {
        Binding(
            get: { stateModel.expandedModelIDs.contains(modelID) },
            set: { isExpanded in
                if isExpanded {
                    stateModel.expandedModelIDs.insert(modelID)
                } else {
                    stateModel.expandedModelIDs.remove(modelID)
                }
            }
        )
    }

    private func tokenCategoryGrid(_ row: DeepDiveModelRow) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            ForEach(row.categories) { category in
                GridRow {
                    Text(category.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(category.valueText)
                        .font(.caption.monospacedDigit())
                }
            }
        }
        .padding(.leading, 18)
        .padding(.vertical, 4)
    }

    private var providerDisclosure: some View {
        DisclosureGroup(model.providerDisclosureTitle) {
            if !model.areBreakdownsAvailable {
                Text(model.breakdownAvailabilityText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if model.providerRows.isEmpty {
                Text("No provider breakdown is available for this period.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        providerHeaderText("PROVIDER")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        providerHeaderText("REQUESTS")
                            .frame(minWidth: 70, alignment: .trailing)
                        providerHeaderText("TOKENS")
                            .frame(minWidth: 70, alignment: .trailing)
                        providerHeaderText("EST. SPEND")
                            .frame(minWidth: 85, alignment: .trailing)
                    }

                    ForEach(model.providerRows) { row in
                        GridRow {
                            Text(row.provider)
                                .font(.callout.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(row.requestsText)
                                .font(.callout.monospacedDigit())
                                .frame(minWidth: 70, alignment: .trailing)
                            Text(row.tokensText)
                                .font(.callout.monospacedDigit())
                                .frame(minWidth: 70, alignment: .trailing)
                            Text(row.spendText)
                                .font(.callout.monospacedDigit())
                                .frame(minWidth: 85, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            "\(row.provider), \(row.requestsText) requests, \(row.tokensText) tokens, estimated spend \(row.spendText)"
                        )
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.top, 4)
    }

    private var catalogDisclosure: some View {
        DisclosureGroup(model.catalogDisclosureTitle) {
            if model.catalogRows.isEmpty {
                Text("No catalog entries are available.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.catalogRows) { row in
                        Text(row.routingText)
                            .font(.callout)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(row.routingText)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.top, 4)
    }

    private func providerHeaderText(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

struct DeepDiveDailySectionView: View {
    let model: DeepDiveModel
    @ObservedObject var stateModel: DashboardWindowStateModel

    var body: some View {
        dailyCard
    }

    private var dailyCard: some View {
        DeepDiveCard(
            title: "Daily usage",
            subtitle: model.subtitle(for: stateModel.deepDiveChartMetric),
            period: formatPeriodHeading(for: model.selection, now: model.now),
            minimumHeight: 190,
            titleAccessory: AnyView(
                Picker("Daily metric", selection: $stateModel.deepDiveChartMetric) {
                    ForEach(DeepDiveChartMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Daily chart metric")
                .frame(width: 184)
            )
        ) {
            if !model.areBreakdownsAvailable || model.snapshot == nil {
                Text(model.breakdownAvailabilityText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                DailyChartView(
                    points: model.dailyPoints(for: stateModel.deepDiveChartMetric),
                    metric: stateModel.deepDiveChartMetric,
                    axisDates: model.axisDates,
                    periodText: model.dailyPeriodText
                )

                DailyLegendView()
            }
        }
    }
}

private struct DailyChartView: View {
    let points: [DeepDiveDailyPoint]
    let metric: DeepDiveChartMetric
    let axisDates: [Date]
    let periodText: String

    private let completeColor = Color(red: 0.32, green: 0.64, blue: 1.0)
    private let partialColor = Color(red: 1.0, green: 0.70, blue: 0.18)
    private let missingColor = Color(red: 0.35, green: 0.42, blue: 0.51)

    var body: some View {
        Chart {
            ForEach(points.filter { !$0.isMissing && $0.value.map { $0 > 0 } == true }) { point in
                BarMark(
                    x: .value("Day", point.date),
                    y: .value(metric.title, NSDecimalNumber(decimal: point.value ?? .zero).doubleValue)
                )
                .foregroundStyle(point.isPartial ? partialColor : completeColor)
            }

            ForEach(points.filter { !$0.isMissing && $0.value.map { $0 == 0 } == true }) { point in
                PointMark(
                    x: .value("Day", point.date),
                    y: .value(metric.title, 0)
                )
                .foregroundStyle(point.isPartial ? partialColor : completeColor)
            }

            ForEach(points.filter(\.isMissing)) { point in
                PointMark(
                    x: .value("Day", point.date),
                    y: .value(metric.title, 0)
                )
                .foregroundStyle(missingColor)
                .annotation(position: .bottom, spacing: 2) {
                    Text("Missing")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartXScale(domain: axisDates.first!...axisDates.last!)
        .chartXAxis {
            AxisMarks(values: axisDates) { value in
                if let date = value.as(Date.self) {
                    AxisValueLabel(formatUTCDate(date))
                }
            }
        }
        .chartYAxisLabel(metric.axisTitle)
        .frame(height: 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        let partialCount = points.filter(\.isPartial).count
        let missingCount = points.filter(\.isMissing).count
        return "Daily \(metric.title.lowercased()) for \(periodText). \(points.count) days, including \(partialCount) partial and \(missingCount) missing."
    }
}

private struct DailyLegendView: View {
    var body: some View {
        HStack(spacing: 12) {
            legendItem(
                color: Color(red: 0.32, green: 0.64, blue: 1.0),
                label: "Complete"
            )
            legendItem(
                color: Color(red: 1.0, green: 0.70, blue: 0.18),
                label: "Partial"
            )
            legendItem(
                color: Color(red: 0.35, green: 0.42, blue: 0.51),
                label: "Missing"
            )
        }
        .font(.caption2)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

private struct DeepDiveCard<Content: View>: View {
    let title: String
    let subtitle: String
    let period: String
    let minimumHeight: CGFloat
    let titleAccessory: AnyView
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String,
        period: String,
        minimumHeight: CGFloat = 0,
        titleAccessory: AnyView = AnyView(EmptyView()),
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.period = period
        self.minimumHeight = minimumHeight
        self.titleAccessory = titleAccessory
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    titleAccessory
                }
                Text("\(subtitle) · \(period)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
        .padding(14)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
    }
}
