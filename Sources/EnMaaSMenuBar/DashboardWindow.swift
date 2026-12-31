import EnMaaSCore
import SwiftUI

enum DashboardWindowID {
    static let id = "dashboard"
}

struct DashboardWindowOpener {
    let open: (String) -> Void

    func openFromPopover() {
        open(DashboardWindowID.id)
    }

    func openFromMenuBar() {
        open(DashboardWindowID.id)
    }
}

enum DashboardRangeChoice: String, CaseIterable, Identifiable {
    case today
    case last7Days
    case thisMonth
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .last7Days: "7d"
        case .thisMonth: "Month to date"
        case .custom: "Custom"
        }
    }

    func usageSelection(customStart: Date, customEnd: Date) -> UsageSelection {
        switch self {
        case .today:
            return UsageSelection.today
        case .last7Days:
            return UsageSelection.last7Days
        case .thisMonth:
            return UsageSelection.thisMonth
        case .custom:
            let start = min(customStart, customEnd)
            let end = max(customStart, customEnd)
            if let window = try? UsageWindow(start: start, end: end, now: Date()) {
                return .custom(window)
            }
            return .thisMonth
        }
    }

    static func initial(from selection: UsageSelection) -> Self {
        switch selection {
        case .today:
            .today
        case .last7Days:
            .last7Days
        case .thisMonth:
            .thisMonth
        case .last30Days, .last90Days, .last12Months, .maxWindow:
            .custom
        case .custom:
            .custom
        }
    }
}

enum DashboardDonutMetric: String, CaseIterable, Identifiable {
    case cost
    case tokens
    case requests

    var id: Self { self }

    var title: String {
        switch self {
        case .cost: "Cost"
        case .tokens: "Tokens"
        case .requests: "Requests"
        }
    }

    func value(for metrics: UsageMetrics) -> Decimal {
        switch self {
        case .cost:
            metrics.estimatedSpendUSD
        case .tokens:
            Decimal(metrics.totalTokens)
        case .requests:
            Decimal(metrics.requests)
        }
    }

    func format(_ value: Decimal) -> String {
        let integerValue = NSDecimalNumber(decimal: value).int64Value
        switch self {
        case .cost:
            return formatCompactUSD(value)
        case .tokens:
            return formatCompactTokenCount(integerValue)
        case .requests:
            return formatCompactRequestCount(integerValue)
        }
    }
}

struct DashboardKpiCard: Identifiable, Equatable {
    let title: String
    let value: String
    let sublabel: String
    let accent: Color

    var id: String { title }
}

struct PlatformSummaryRow: Identifiable, Equatable {
    let platform: UsagePlatform
    let stateLabel: String
    let valueText: String?

    var id: String { platform.rawValue }
}

struct DashboardWindowModel {
    let snapshot: UsageSnapshot?
    let overview: PersonalOverview?
    let selection: UsageSelection
    let state: UsageControllerState
    let isSynthetic: Bool
    let refreshedAt: Date

    init(
        snapshot: UsageSnapshot?,
        overview: PersonalOverview?,
        selection: UsageSelection,
        state: UsageControllerState,
        isSynthetic: Bool
    ) {
        self.snapshot = snapshot
        self.overview = overview
        self.selection = selection
        self.state = state
        self.isSynthetic = isSynthetic
        self.refreshedAt = overview?.refreshedAt ?? snapshot?.refreshedAt ?? Date()
    }

    var selectedPeriodText: String {
        formatPeriodHeading(for: selection, now: refreshedAt)
    }

    var dataThroughValue: String {
        snapshot?.source.completeThrough
            ?? overview?.enmaasMTD.source.completeThrough
            ?? "unavailable"
    }

    var refreshedText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: refreshedAt)
    }

    var statusText: String {
        formatControllerStateLabel(state)
    }

    var kpiCards: [DashboardKpiCard] {
        guard let metrics = overview?.enmaasMTD.metrics else {
            return [
                DashboardKpiCard(
                    title: "EST. SPEND",
                    value: "Unavailable",
                    sublabel: "EnMaaS · not billed",
                    accent: Color(red: 1.0, green: 0.70, blue: 0.18)
                ),
                DashboardKpiCard(
                    title: "REQUESTS",
                    value: "Unavailable",
                    sublabel: "in this period",
                    accent: Color(red: 0.32, green: 0.64, blue: 1.0)
                ),
                DashboardKpiCard(
                    title: "TOKENS",
                    value: "Unavailable",
                    sublabel: "input + output",
                    accent: Color(red: 0.22, green: 0.84, blue: 0.50)
                ),
            ]
        }

        return [
            DashboardKpiCard(
                title: "EST. SPEND",
                value: formatCompactUSD(metrics.estimatedSpendUSD),
                sublabel: "EnMaaS · not billed",
                accent: Color(red: 1.0, green: 0.70, blue: 0.18)
            ),
            DashboardKpiCard(
                title: "REQUESTS",
                value: formatCompactRequestCount(metrics.requests),
                sublabel: "in this period",
                accent: Color(red: 0.32, green: 0.64, blue: 1.0)
            ),
            DashboardKpiCard(
                title: "TOKENS",
                value: formatCompactTokenCount(metrics.totalTokens),
                sublabel: "input + output",
                accent: Color(red: 0.22, green: 0.84, blue: 0.50)
            ),
        ]
    }

    func donutSlices(for metric: DashboardDonutMetric) -> [DonutSlice] {
        guard let snapshot else { return [] }
        let rows = snapshot.modelRows
        guard !rows.isEmpty else { return [] }

        let measuredRows = rows.map { row in
            (row: row, value: metric.value(for: row.metrics))
        }
        let total = measuredRows.map(\.value).reduce(Decimal.zero, +)
        guard total > 0 else { return [] }

        let sortedRows = measuredRows.sorted { $0.value > $1.value }
        let topRows = sortedRows.prefix(3)
        let otherRows = sortedRows.dropFirst(3)
        let palette = DonutSlice.palette

        var slices = topRows.enumerated().map { index, measured in
            DonutSlice(
                id: measured.row.model,
                label: measured.row.model,
                value: measured.value,
                formattedValue: metric.format(measured.value),
                fraction: measured.value / total,
                detail: nil,
                color: palette[index % palette.count]
            )
        }

        if !otherRows.isEmpty {
            let otherValue = otherRows.map(\.value).reduce(Decimal.zero, +)
            slices.append(
                DonutSlice(
                    id: "other-models",
                    label: "Other models",
                    value: otherValue,
                    formattedValue: metric.format(otherValue),
                    fraction: otherValue / total,
                    detail: "\(otherRows.count) models",
                    color: DonutSlice.otherColor
                )
            )
        }

        return slices
    }

    func donutTotal(for metric: DashboardDonutMetric) -> Decimal {
        donutSlices(for: metric).map(\.value).reduce(Decimal.zero, +)
    }

    func donutTotalText(for metric: DashboardDonutMetric) -> String {
        let total = donutTotal(for: metric)
        guard total > 0 else { return "No data" }
        return metric.format(total)
    }

    func donutAccessibilitySummary(for metric: DashboardDonutMetric) -> String {
        let totalText = donutTotalText(for: metric)
        let sliceCount = donutSlices(for: metric).count
        return "Model share by \(metric.title.lowercased()). Total \(totalText). \(sliceCount) categories."
    }

    var allPlatformTotalText: String {
        guard let total = overview?.combinedSpendUSD else {
            return "Unavailable"
        }

        let formatted = formatCompactUSD(total)
        return overview?.combinedIsPartial == true ? "\(formatted)~" : formatted
    }

    var allPlatformCaveatText: String {
        overview?.combinedSpendCaveat ?? "Combined total unavailable"
    }

    var platformRows: [PlatformSummaryRow] {
        overview?.platforms.map { platform in
            PlatformSummaryRow(
                platform: platform.platform,
                stateLabel: Self.stateLabel(for: platform.state),
                valueText: platform.spendUSD.map(formatCompactUSD)
            )
        } ?? []
    }

    var budgetLine: String {
        guard let budget = overview?.budget, budget.monthlyBudget > 0 else {
            return "No budget configured"
        }
        return "Budget \(formatCompactUSD(budget.monthlyBudget))"
    }

    var deepDive: DeepDiveModel {
        DeepDiveModel(
            snapshot: snapshot,
            selection: selection,
            catalog: overview?.catalog ?? [],
            now: refreshedAt
        )
    }

    var freshness: FreshnessSectionModel {
        FreshnessSectionModel(
            overview: overview
        )
    }

    var monthOverMonthDelta: MonthOverMonthDelta {
        guard let monthOverMonth = overview?.monthOverMonth,
              let delta = monthOverMonth.deltaUSD else {
            return MonthOverMonthDelta(text: "MoM unavailable", direction: .unavailable)
        }

        let amountText = formatCompactUSD(abs(delta))
        let direction: FreshnessDeltaDirection
        let symbol: String
        if delta > 0 {
            direction = .up
            symbol = "↑"
        } else if delta < 0 {
            direction = .down
            symbol = "↓"
        } else {
            direction = .flat
            symbol = "→"
        }

        return MonthOverMonthDelta(
            text: "\(symbol) \(amountText) vs \(monthOverMonth.lastMonth)",
            direction: direction
        )
    }

    var allPlatformAccessibilityText: String {
        guard overview?.combinedSpendUSD != nil else {
            return "All-platform total unavailable. \(allPlatformCaveatText)"
        }

        let delta = monthOverMonthDelta
        guard delta.direction != .unavailable else {
            return "All-platform total \(allPlatformTotalText), month-over-month unavailable"
        }

        let directionText: String
        switch delta.direction {
        case .up:
            directionText = "up"
        case .down:
            directionText = "down"
        case .flat:
            directionText = "unchanged"
        case .unavailable:
            directionText = "unavailable"
        }

        let amountText = formatCompactUSD(abs(overview?.monthOverMonth?.deltaUSD ?? 0))
        let comparisonText = " vs \(overview?.monthOverMonth?.lastMonth ?? "last month")"

        return "All-platform total \(allPlatformTotalText), month-over-month \(directionText) \(amountText)\(comparisonText)"
    }

    var rangeChoices: [DashboardRangeChoice] {
        DashboardRangeChoice.allCases
    }

    private static func stateLabel(for state: PlatformDataState) -> String {
        switch state {
        case .ready:
            "Ready"
        case .partial:
            "Partial coverage"
        case .failed:
            "Failed"
        case .empty:
            "No data"
        case .disabled:
            "Not enabled"
        }
    }
}

struct DashboardWindow: View {
    @ObservedObject var controller: UsageController
    private let isSynthetic: Bool

    @StateObject private var stateModel: DashboardWindowStateModel

    init(controller: UsageController, isSynthetic: Bool) {
        self.controller = controller
        self.isSynthetic = isSynthetic

        _stateModel = StateObject(
            wrappedValue: DashboardWindowStateModel(
                initialSelection: controller.selection
            )
        )
    }

    var body: some View {
        let modelSelection = stateModel.rangeChoice.usageSelection(
            customStart: stateModel.customStart,
            customEnd: stateModel.customEnd
        )
        let model = DashboardWindowModel(
            snapshot: controller.snapshot,
            overview: controller.overview,
            selection: modelSelection,
            state: controller.state,
            isSynthetic: isSynthetic
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(model)
                kpiSection(model)
                HStack(alignment: .top, spacing: 14) {
                    donutSection(model)
                    DeepDiveDailySectionView(model: model.deepDive, stateModel: stateModel)
                }
                allPlatformsSection(model)
                deepDiveSection(model)
                freshnessSection(model)
                footer(model)
            }
            .padding(18)
            .frame(maxWidth: 780, alignment: .leading)
        }
        .frame(minWidth: 720, minHeight: 560)
        .background(Color(red: 0.04, green: 0.06, blue: 0.09))
        .preferredColorScheme(.dark)
        .task {
            controller.selection = modelSelection
            await controller.refresh()
        }
        .onChange(of: stateModel.rangeChoice) { _, newValue in
            controller.selection = newValue.usageSelection(
                customStart: stateModel.customStart,
                customEnd: stateModel.customEnd
            )
        }
        .onChange(of: stateModel.customStart) { _, newValue in
            updateCustomRange(start: newValue, end: stateModel.customEnd)
        }
        .onChange(of: stateModel.customEnd) { _, newValue in
            updateCustomRange(start: stateModel.customStart, end: newValue)
        }
    }

    private func header(_ model: DashboardWindowModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("EnMaaS / personal usage")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(red: 0.32, green: 0.64, blue: 1.0))
                    Text("My usage")
                        .font(.title2.weight(.bold))
                    Text("\(model.selectedPeriodText) · data through \(model.dataThroughValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(model.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Period", selection: $stateModel.rangeChoice) {
                    ForEach(model.rangeChoices) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Selected period")
            }

            if stateModel.rangeChoice == .custom {
                HStack {
                    DatePicker(
                        "Start",
                        selection: $stateModel.customStart,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    DatePicker(
                        "End",
                        selection: $stateModel.customEnd,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                }
            }

            if model.isSynthetic {
                Label("Synthetic preview data", systemImage: "testtube.2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
    }

    private func kpiSection(_ model: DashboardWindowModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ForEach(model.kpiCards) { card in
                    KpiCardView(card: card)
                }
            }

            Text(model.budgetLine)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func donutSection(_ model: DashboardWindowModel) -> some View {
        DashboardCard(
            title: "Spend by model",
            minHeight: 190,
            titleAccessory: AnyView(
                Picker("Metric", selection: $stateModel.donutMetric) {
                    ForEach(DashboardDonutMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Donut metric")
                .frame(width: 190)
            )
        ) {
            DonutView(
                slices: model.donutSlices(for: stateModel.donutMetric),
                metricTitle: stateModel.donutMetric.title,
                totalText: model.donutTotalText(for: stateModel.donutMetric),
                accessibilitySummary: model.donutAccessibilitySummary(for: stateModel.donutMetric),
                diameter: 104
            )
        }
    }

    private func allPlatformsSection(_ model: DashboardWindowModel) -> some View {
        DashboardCard(title: "All platforms · month to date") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.allPlatformCaveatText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 3) {
                        Text(model.allPlatformTotalText)
                            .font(.title3.weight(.semibold))
                        Text(model.monthOverMonthDelta.text)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(deltaColor(model.monthOverMonthDelta.direction))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(model.allPlatformAccessibilityText)
                }

                DisclosureGroup("Platform details") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.platformRows) { row in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.platform.rawValue)
                                        .font(.callout.weight(.medium))
                                    Text(row.stateLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if let valueText = row.valueText {
                                    Text(valueText)
                                        .font(.callout.monospacedDigit())
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(
                                "\(row.platform.rawValue), \(row.stateLabel)\(row.valueText.map { ", \($0)" } ?? "")"
                            )
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    private func deepDiveSection(_ model: DashboardWindowModel) -> some View {
        DeepDiveSectionsView(model: model.deepDive, stateModel: stateModel)
    }

    private func freshnessSection(_ model: DashboardWindowModel) -> some View {
        FreshnessSectionView(model: model.freshness)
    }

    private func deltaColor(_ direction: FreshnessDeltaDirection) -> Color {
        switch direction {
        case .up:
            Color(red: 1.0, green: 0.70, blue: 0.18)
        case .down:
            Color(red: 0.22, green: 0.84, blue: 0.50)
        case .flat:
            Color.secondary
        case .unavailable:
            Color.secondary
        }
    }

    private func footer(_ model: DashboardWindowModel) -> some View {
        HStack {
            Text("Refreshed \(model.refreshedText) · AIR reporting")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Refresh") {
                Task {
                    await controller.refresh()
                }
            }

            SettingsLink {
                Text("Settings")
            }
        }
        .buttonStyle(.link)
    }

    private func updateCustomRange(start: Date, end: Date) {
        let sortedStart = min(start, end)
        let sortedEnd = max(start, end)
        stateModel.customStart = sortedStart
        stateModel.customEnd = sortedEnd

        if stateModel.rangeChoice == .custom,
           let window = try? UsageWindow(start: sortedStart, end: sortedEnd, now: Date()) {
            controller.selection = .custom(window)
        }
    }
}

final class DashboardWindowStateModel: ObservableObject {
    @Published var rangeChoice: DashboardRangeChoice
    @Published var customStart: Date
    @Published var customEnd: Date
    @Published var donutMetric: DashboardDonutMetric = .cost
    @Published var deepDiveChartMetric: DeepDiveChartMetric = .dollars
    @Published var modelSortKey: DeepDiveModelSortKey = .spend
    @Published var modelSortAscending = false
    @Published var expandedModelIDs: Set<String> = []

    init(initialSelection: UsageSelection) {
        rangeChoice = DashboardRangeChoice.initial(from: initialSelection)

        if let window = try? initialSelection.window(now: Date()) {
            customStart = window.start
            customEnd = window.end
        } else {
            customStart = Date()
            customEnd = Date()
        }
    }
}

private struct KpiCardView: View {
    let card: DashboardKpiCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(card.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(card.value)
                .font(.title2.weight(.bold))
                .foregroundStyle(card.accent)
            Text(card.sublabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .padding(12)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(card.accent)
                .frame(width: 3)
                .padding(.vertical, 10)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.title), \(card.value), \(card.sublabel)")
    }
}

private struct DashboardCard<Content: View>: View {
    let title: String
    let minHeight: CGFloat
    let titleAccessory: AnyView
    @ViewBuilder let content: Content

    init(
        title: String,
        minHeight: CGFloat = 0,
        titleAccessory: AnyView = AnyView(EmptyView()),
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.minHeight = minHeight
        self.titleAccessory = titleAccessory
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.headline.weight(.semibold))
                    .layoutPriority(1)
                Spacer(minLength: 0)
                titleAccessory
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .padding(14)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
    }
}
