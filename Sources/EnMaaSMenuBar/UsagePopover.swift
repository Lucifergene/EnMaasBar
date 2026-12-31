import AppKit
import Charts
import EnMaaSCore
import SwiftUI

enum PopoverState: Equatable, CaseIterable {
    case fresh
    case stale
    case unavailable
    case loading
    case empty
    case failed
    case configurationRequired
    case needsAuthentication

    var label: String {
        switch self {
        case .fresh:
            "Ready"
        case .stale:
            "Stale — showing last successful data"
        case .unavailable:
            "Usage unavailable"
        case .loading:
            "Loading…"
        case .empty:
            "No usage yet"
        case .failed:
            "Refresh failed"
        case .configurationRequired:
            UsageEngine.airOriginNotConfiguredMessage
        case .needsAuthentication:
            "Sign-in required"
        }
    }
}

struct PopoverKpiCard: Identifiable, Equatable {
    let title: String
    let value: String
    let sublabel: String
    let accent: Color

    var id: String { title }
}

enum PopoverTrendMetric: String, CaseIterable, Identifiable {
    case dollars
    case tokens

    var id: Self { self }

    var title: String {
        switch self {
        case .dollars: "Dollars"
        case .tokens: "Tokens"
        }
    }

    func value(for row: DailyUsageRow) -> Double {
        switch self {
        case .dollars:
            NSDecimalNumber(decimal: row.metrics.estimatedSpendUSD).doubleValue
        case .tokens:
            Double(row.metrics.totalTokens)
        }
    }
}

struct PopoverDailyTrend: Equatable {
    let title: String
    let metricTitle: String
    let periodText: String
    let rows: [DailyUsageRow]
}

struct PopoverSummaryModel {
    let snapshot: UsageSnapshot?
    let overview: PersonalOverview?
    let selection: UsageSelection
    let controllerState: UsageControllerState
    let lastError: String?
    let refreshedAt: Date
    let isSynthetic: Bool

    var state: PopoverState {
        switch controllerState {
        case .ready:
            guard let snapshot else { return .unavailable }
            if snapshot.metrics.requests == 0,
               snapshot.metrics.totalTokens == 0,
               snapshot.metrics.estimatedSpendUSD == 0 {
                return .empty
            }
            return .fresh
        case .stale:
            return PopoverState.stale
        case .loading:
            return PopoverState.loading
        case .needsSetup:
            return PopoverState.unavailable
        case .failed:
            guard lastError == UsageEngine.airOriginNotConfiguredMessage else {
                return PopoverState.failed
            }
            return PopoverState.configurationRequired
        case .configurationRequired:
            return PopoverState.configurationRequired
        case .unauthorized:
            return PopoverState.needsAuthentication
        }
    }

    var stateLabel: String {
        state.label
    }

    var headingTitle: String {
        "My usage"
    }

    var headingSubtitle: String {
        "\(formatPeriodHeading(for: selection, now: refreshedAt)) · data through \(dataThroughText)"
    }

    var dataThroughText: String {
        snapshot?.source.completeThrough
            ?? overview?.enmaasMTD.source.completeThrough
            ?? "unavailable"
    }

    var refreshedText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: refreshedAt)
    }

    var kpiCards: [PopoverKpiCard] {
        if state == .configurationRequired {
            return [
                PopoverKpiCard(
                    title: "EST. SPEND",
                    value: "Unavailable",
                    sublabel: "EnMaaS · not billed",
                    accent: Color(red: 1.0, green: 0.70, blue: 0.18)
                ),
                PopoverKpiCard(
                    title: "REQUESTS",
                    value: "Unavailable",
                    sublabel: "in this period",
                    accent: Color(red: 0.32, green: 0.64, blue: 1.0)
                ),
                PopoverKpiCard(
                    title: "TOKENS",
                    value: "Unavailable",
                    sublabel: "input + output",
                    accent: Color(red: 0.22, green: 0.84, blue: 0.50)
                )
            ]
        }
        guard let metrics = overview?.enmaasMTD.metrics else {
            return [
                PopoverKpiCard(
                    title: "EST. SPEND",
                    value: "Unavailable",
                    sublabel: "EnMaaS · not billed",
                    accent: Color(red: 1.0, green: 0.70, blue: 0.18)
                ),
                PopoverKpiCard(
                    title: "REQUESTS",
                    value: "Unavailable",
                    sublabel: "in this period",
                    accent: Color(red: 0.32, green: 0.64, blue: 1.0)
                ),
                PopoverKpiCard(
                    title: "TOKENS",
                    value: "Unavailable",
                    sublabel: "input + output",
                    accent: Color(red: 0.22, green: 0.84, blue: 0.50)
                ),
            ]
        }

        return [
            PopoverKpiCard(
                title: "EST. SPEND",
                value: formatCompactUSD(metrics.estimatedSpendUSD),
                sublabel: "EnMaaS · not billed",
                accent: Color(red: 1.0, green: 0.70, blue: 0.18)
            ),
            PopoverKpiCard(
                title: "REQUESTS",
                value: formatCompactRequestCount(metrics.requests),
                sublabel: "in this period",
                accent: Color(red: 0.32, green: 0.64, blue: 1.0)
            ),
            PopoverKpiCard(
                title: "TOKENS",
                value: formatCompactTokenCount(metrics.totalTokens),
                sublabel: "input + output",
                accent: Color(red: 0.22, green: 0.84, blue: 0.50)
            ),
        ]
    }

    func donutSlices(for metric: DashboardDonutMetric) -> [DonutSlice] {
        guard let snapshot else { return [] }
        return makeDonutSlices(rows: snapshot.modelRows, metric: metric)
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

    func dailyTrend(for metric: PopoverTrendMetric) -> PopoverDailyTrend {
        PopoverDailyTrend(
            title: "Daily usage",
            metricTitle: metric.title,
            periodText: formatRangeLabel(for: selection, now: refreshedAt),
            rows: snapshot?.dailyRows ?? []
        )
    }

    var allPlatformTitle: String {
        "All platforms · MTD"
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

    var refreshLabel: String {
        controllerState == .loading ? "Refreshing…" : "Refresh"
    }

    var isRefreshEnabled: Bool {
        controllerState != .loading
    }

    func openWindow(using opener: DashboardWindowOpener) {
        opener.openFromPopover()
    }
}

struct UsagePopover: View {
    @ObservedObject var controller: UsageController
    @StateObject private var model: UsagePopoverModel
    private let isSynthetic: Bool
    @Environment(\.openWindow) private var openWindow

    init(controller: UsageController, isSynthetic: Bool) {
        self.controller = controller
        _model = StateObject(
            wrappedValue: UsagePopoverModel(initialSelection: controller.selection)
        )
        self.isSynthetic = isSynthetic
    }

    var body: some View {
        let summary = PopoverSummaryModel(
            snapshot: controller.snapshot,
            overview: controller.overview,
            selection: controller.selection,
            controllerState: controller.state,
            lastError: controller.lastError,
            refreshedAt: controller.snapshot?.refreshedAt ?? controller.overview?.refreshedAt ?? Date(),
            isSynthetic: isSynthetic
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header(summary)

                if summary.isSynthetic {
                    Label("Synthetic preview data", systemImage: "testtube.2")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                statusLabel(summary)
                kpiSection(summary)
                donutSection(summary)
                dailyTrendSection(summary)
                allPlatformsSection(summary)
                footer(summary)
            }
            .padding(16)
            .frame(width: 430)
        }
        .frame(height: 540)
        .background(Color(red: 0.04, green: 0.06, blue: 0.09))
        .preferredColorScheme(.dark)
        .task {
            await controller.refreshIfDue(now: Date())
        }
        .onChange(of: model.rangeChoice) { _, choice in
            controller.selection = choice.usageSelection(
                customStart: model.customStart,
                customEnd: model.customEnd
            )
        }
        .onChange(of: model.customStart) { _, newValue in
            updateCustomRange(start: newValue, end: model.customEnd)
        }
        .onChange(of: model.customEnd) { _, newValue in
            updateCustomRange(start: model.customStart, end: newValue)
        }
    }

    private func header(_ summary: PopoverSummaryModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("EnMaaS / personal usage")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(red: 0.32, green: 0.64, blue: 1.0))
                    Text(summary.headingTitle)
                        .font(.title3.weight(.bold))
                    Text(summary.headingSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Period", selection: $model.rangeChoice) {
                    ForEach(RangeChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Selected period")
            }

            if model.rangeChoice == .custom {
                HStack {
                    DatePicker(
                        "Start",
                        selection: $model.customStart,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    DatePicker(
                        "End",
                        selection: $model.customEnd,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                }
                .font(.caption2)
            }
        }
    }

    private func statusLabel(_ summary: PopoverSummaryModel) -> some View {
        HStack(spacing: 6) {
            Image(systemName: stateSymbol(for: summary.state))
                .foregroundStyle(stateColor(for: summary.state))
            Text(summary.stateLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.stateLabel)
    }

    private func kpiSection(_ summary: PopoverSummaryModel) -> some View {
        HStack(spacing: 8) {
            ForEach(summary.kpiCards) { card in
                PopoverKpiCardView(card: card)
            }
        }
    }

    private func donutSection(_ summary: PopoverSummaryModel) -> some View {
        PopoverSectionCard(
            title: "Spend by model",
            titleAccessory: AnyView(
                Picker("Metric", selection: $model.donutMetric) {
                    ForEach(DashboardDonutMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Donut metric")
                .frame(width: 230)
            )
        ) {
            DonutView(
                slices: summary.donutSlices(for: model.donutMetric),
                metricTitle: model.donutMetric.title,
                totalText: summary.donutTotalText(for: model.donutMetric),
                accessibilitySummary: summary.donutAccessibilitySummary(for: model.donutMetric)
            )
        }
    }

    private func dailyTrendSection(_ summary: PopoverSummaryModel) -> some View {
        let trend = summary.dailyTrend(for: model.trendMetric)

        return PopoverSectionCard(
            title: trend.title,
            titleAccessory: AnyView(
                Picker("Metric", selection: $model.trendMetric) {
                    ForEach(PopoverTrendMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Daily trend metric")
                .frame(width: 174)
            )
        ) {
            Text("\(trend.metricTitle) · \(trend.periodText)")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if trend.rows.isEmpty {
                ContentUnavailableView(
                    "No daily history",
                    systemImage: "chart.bar",
                    description: Text("No trustworthy daily history is available for this period.")
                )
                .frame(height: 90)
            } else {
                Chart {
                    ForEach(trend.rows, id: \.day) { row in
                        BarMark(
                            x: .value("Day", row.day),
                            y: .value(
                                trend.metricTitle,
                                model.trendMetric.value(for: row)
                            )
                        )
                        .foregroundStyle(
                            row.partial
                                ? Color.orange
                                : Color(red: 0.32, green: 0.64, blue: 1.0)
                        )
                    }
                }
                .chartYAxisLabel(trend.metricTitle)
                .frame(height: 90)

                if trend.rows.contains(where: \.partial) {
                    Text("Partial days are marked in orange.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func allPlatformsSection(_ summary: PopoverSummaryModel) -> some View {
        PopoverSectionCard(title: summary.allPlatformTitle) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.allPlatformCaveatText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(summary.allPlatformTotalText)
                    .font(.headline.monospacedDigit())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(summary.allPlatformTitle), \(summary.allPlatformTotalText), \(summary.allPlatformCaveatText)"
            )
        }
    }

    private func footer(_ summary: PopoverSummaryModel) -> some View {
        HStack {
            Text("Refreshed \(summary.refreshedText) · AIR reporting")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer()

            Button(summary.refreshLabel) {
                Task {
                    await controller.refresh()
                }
            }
            .disabled(!summary.isRefreshEnabled)

            Button("Open Window") {
                let opener = DashboardWindowOpener { windowID in
                    openWindow(id: windowID)
                }
                summary.openWindow(using: opener)
            }

            SettingsLink {
                Text("Settings")
            }

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
        .buttonStyle(.link)
    }

    private func updateCustomRange(start: Date, end: Date) {
        let sortedStart = min(start, end)
        let sortedEnd = max(start, end)
        model.customStart = sortedStart
        model.customEnd = sortedEnd

        if model.rangeChoice == .custom,
           let window = try? UsageWindow(start: sortedStart, end: sortedEnd, now: Date()) {
            controller.selection = .custom(window)
        }
    }

    private func stateSymbol(for state: PopoverState) -> String {
        switch state {
        case .fresh: "checkmark.circle"
        case .stale: "clock.badge.exclamationmark"
        case .unavailable: "exclamationmark.triangle"
        case .loading: "hourglass"
        case .empty: "tray"
        case .failed: "xmark.octagon"
        case .configurationRequired: "gear.badge.questionmark"
        case .needsAuthentication: "person.crop.circle.badge.exclamationmark"
        }
    }

    private func stateColor(for state: PopoverState) -> Color {
        switch state {
        case .fresh: .green
        case .stale: .orange
        case .unavailable, .failed, .needsAuthentication: .red
        case .configurationRequired: .orange
        case .loading: .blue
        case .empty: .secondary
        }
    }
}

private struct PopoverKpiCardView: View {
    let card: PopoverKpiCard

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(card.value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(card.accent)
            Text(card.sublabel)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
        .padding(10)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(card.accent)
                .frame(width: 3)
                .padding(.vertical, 8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.title), \(card.value), \(card.sublabel)")
    }
}

private struct PopoverSectionCard<Content: View>: View {
    let title: String
    let titleAccessory: AnyView
    @ViewBuilder let content: Content

    init(
        title: String,
        titleAccessory: AnyView = AnyView(EmptyView()),
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.titleAccessory = titleAccessory
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .layoutPriority(1)
                Spacer(minLength: 0)
                titleAccessory
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
    }
}

private enum RangeChoice: Hashable, CaseIterable, Identifiable {
    case today
    case thisMonth
    case last7Days
    case last30Days
    case last90Days
    case last12Months
    case maxWindow
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .today: return "Today"
        case .thisMonth: return "Month to date"
        case .last7Days: return "Last 7 Days"
        case .last30Days: return "Last 30 Days"
        case .last90Days: return "Last 90 Days"
        case .last12Months: return "Last 12 Months"
        case .maxWindow: return "Max Window"
        case .custom: return "Custom Date Range"
        }
    }

    func usageSelection(customStart: Date, customEnd: Date) -> UsageSelection {
        switch self {
        case .today: return .today
        case .thisMonth: return .thisMonth
        case .last7Days: return .last7Days
        case .last30Days: return .last30Days
        case .last90Days: return .last90Days
        case .last12Months: return .last12Months
        case .maxWindow: return .maxWindow
        case .custom:
            let start = min(customStart, customEnd)
            let end = max(customStart, customEnd)
            if let window = try? UsageWindow(start: start, end: end, now: Date()) {
                return .custom(window)
            }
            return .today
        }
    }
}

private final class UsagePopoverModel: ObservableObject {
    @Published var rangeChoice: RangeChoice
    @Published var customStart = Date()
    @Published var customEnd = Date()
    @Published var donutMetric: DashboardDonutMetric = .cost
    @Published var trendMetric: PopoverTrendMetric = .dollars

    init(initialSelection: UsageSelection) {
        switch initialSelection {
        case .today:
            rangeChoice = .today
        case .thisMonth:
            rangeChoice = .thisMonth
        case .last7Days:
            rangeChoice = .last7Days
        case .last30Days:
            rangeChoice = .last30Days
        case .last90Days:
            rangeChoice = .last90Days
        case .last12Months:
            rangeChoice = .last12Months
        case .maxWindow:
            rangeChoice = .maxWindow
        case .custom:
            rangeChoice = .custom
        }
    }
}
