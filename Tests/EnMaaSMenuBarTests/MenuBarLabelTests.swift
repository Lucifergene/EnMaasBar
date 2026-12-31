import EnMaaSCore
import Foundation
import Testing
@testable import EnMaaSMenuBar

private func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int = 0
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

private func makeOverview(
    spend: String = "592.63",
    totalTokens: Int64 = 3_800_000_000,
    platformState: PlatformDataState = .ready,
    costBasis: String = "estimate",
    reportingMode: String = "informational",
    includedInOverallTotals: Bool = false
) throws -> PersonalOverview {
    let now = utcDate(2026, 12, 31, hour: 12)
    let window = try UsageSelection.thisMonth.window(now: now)
    let metrics = UsageMetrics(
        requests: 20_000,
        inputTokens: 1_900_000_000,
        outputTokens: 1_900_000_000,
        totalTokens: totalTokens,
        cacheReadTokens: 1,
        cacheWriteTokens: 2,
        reasoningTokens: 3,
        estimatedSpendUSD: Decimal(string: spend)!
    )
    let source = UsageSourceMetadata(
        status: .ready,
        coverageStart: window.start,
        completeThrough: "2026-12-31",
        partialDayAsOf: nil,
        lastSuccessfulSync: now,
        reportingMode: reportingMode,
        costBasis: costBasis,
        includedInOverallTotals: includedInOverallTotals
    )
    let report = PersonalUsageResponse(metrics: metrics, source: source)
    let snapshot = UsageSnapshot(
        identity: AIRIdentity(username: "synthetic-user", appliedRole: "ic"),
        window: window,
        report: report,
        metrics: metrics,
        modelRows: [],
        providerRows: [],
        dailyRows: [],
        source: source,
        refreshedAt: now
    )
    let platform = PlatformActivitySnapshot(
        platform: .openai,
        period: PlatformPeriod(start: window.start, end: window.end),
        spendUSD: platformState == .ready ? Decimal(string: "7.37") : nil,
        requests: platformState == .ready ? 4 : nil,
        totalTokens: platformState == .ready ? 5 : nil,
        daysWithUsage: platformState == .ready ? 1 : nil,
        primaryModel: nil,
        coverage: nil,
        costBasis: .reportedUsageCharges,
        state: platformState
    )
    return PersonalOverview(
        enmaasMTD: snapshot,
        platforms: [platform],
        refreshedAt: now
    )
}

struct MenuBarLabelTests {
    @Test func unexpectedCostBasisShowsUnavailableWithoutHidingCounts() throws {
        let overview = try makeOverview(
            spend: "8.90",
            totalTokens: 4,
            costBasis: "charge",
            reportingMode: "billed",
            includedInOverallTotals: true
        )

        let spendLabel = menuBarLabel(overview: overview, state: .ready(overview))
        let tokenLabel = menuBarLabel(
            overview: overview,
            state: .ready(overview),
            metric: .compactTokens
        )

        #expect(spendLabel == .fresh("Unavailable"))
        #expect(tokenLabel == .fresh("4 tok"))
    }

    @Test func testDefaultMetricIsEnmaasMTDSpend() throws {
        let overview = try makeOverview()

        let label = menuBarLabel(overview: overview, state: .ready(overview))

        #expect(label == .fresh("$593"))
    }

    @Test func testAllPlatformMetricMarksPartial() throws {
        let overview = try makeOverview(platformState: .failed("Synthetic platform failure"))

        let label = menuBarLabel(
            overview: overview,
            state: .ready(overview),
            metric: .allPlatformMTDSpend
        )

        #expect(label == .fresh("$593~"))
    }

    @Test func testStatesRenderDistinctly() throws {
        let overview = try makeOverview()
        let states: [EngineState] = [
            .ready(overview),
            .stale(overview, reason: "Refresh failed"),
            .needsSetup,
            .failed("Refresh failed"),
        ]

        let labels = states.map { menuBarLabel(overview: overview, state: $0) }
        let compactLabels = labels.map(\.compactText)
        let iconOnlyLabels = labels.map(\.symbolName)

        #expect(compactLabels == [
            "$593",
            "⚠︎ $593",
            "Unavailable",
            "Error",
        ])
        #expect(iconOnlyLabels == [
            "checkmark.circle",
            "clock.badge.exclamationmark",
            "exclamationmark.triangle",
            "xmark.octagon",
        ])
    }

    @Test func testMissingOriginConfigurationRendersDistinctMenuBarState() {
        let label = menuBarLabel(
            overview: nil,
            state: .failed(UsageEngine.airOriginNotConfiguredMessage)
        )

        #expect(label == .configurationRequired)
        #expect(label.compactText == "Set AIR origin")
        #expect(label.symbolName == "gear.badge.questionmark")
    }

    @Test func testLegacyMetricMigrates() throws {
        let suiteName = "com.akundu.enmaas-menubar.tests.menu-bar-label.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("estimatedSpend", forKey: "menuMetric")
        #expect(AppPreferences(defaults: defaults).menuMetric == .enmaasMTDSpend)
        #expect(defaults.string(forKey: "menuMetric") == "enmaasMTDSpend")

        defaults.set("thisMonthSpend", forKey: "menuMetric")
        #expect(AppPreferences(defaults: defaults).menuMetric == .enmaasMTDSpend)
        #expect(defaults.string(forKey: "menuMetric") == "enmaasMTDSpend")

        defaults.set("compactTokens", forKey: "menuMetric")
        #expect(AppPreferences(defaults: defaults).menuMetric == .compactTokens)

        let overview = try makeOverview()
        let label = menuBarLabel(
            overview: overview,
            state: .ready(overview),
            metric: .compactTokens
        )
        #expect(label == .fresh("3.8B tok"))
    }

    @Test func testLabelStylePreferenceDefaultsToCompactAndPersists() {
        let suiteName = "com.akundu.enmaas-menubar.tests.menu-bar-label-style.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var preferences = AppPreferences(defaults: defaults)
        #expect(preferences.labelStyle == .compact)

        preferences.labelStyle = .iconOnly
        let reloadedPreferences = AppPreferences(defaults: defaults)
        #expect(reloadedPreferences.labelStyle == .iconOnly)
        #expect(defaults.string(forKey: "labelStyle") == "iconOnly")
    }
}
