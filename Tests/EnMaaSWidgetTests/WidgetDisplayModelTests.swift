import EnMaaSCore
import EnMaaSWidgetKit
import Foundation
import Testing

private func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int = 0,
    minute: Int = 0
) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: components)!
}

private func makeModelShare(
    name: String,
    spend: String,
    requests: Int64,
    tokens: Int64
) -> WidgetSnapshot.ModelShare {
    WidgetSnapshot.ModelShare(
        name: name,
        spendUSD: Decimal(string: spend)!,
        requests: requests,
        totalTokens: tokens,
        spendShare: 0,
        requestShare: 0,
        tokenShare: 0
    )
}

private func makeDailyPoint(
    day: Date,
    spend: String,
    isPartial: Bool
) -> WidgetSnapshot.DailyPoint {
    WidgetSnapshot.DailyPoint(
        day: day,
        spendUSD: Decimal(string: spend)!,
        requests: 10,
        totalTokens: 100,
        isPartial: isPartial
    )
}

private func makeSnapshot(
    state: WidgetSnapshot.State = .ready,
    isEmpty: Bool = false,
    spend: String = "128.40"
) -> WidgetSnapshot {
    WidgetSnapshot(
        period: WidgetSnapshot.Period(
            start: utcDate(2026, 12, 1),
            end: utcDate(2026, 12, 31)
        ),
        dataThrough: "2026-12-30",
        metrics: WidgetSnapshot.Metrics(
            spendUSD: isEmpty ? .zero : Decimal(string: spend)!,
            requests: isEmpty ? 0 : 8_400,
            totalTokens: isEmpty ? 0 : 1_200_000_000
        ),
        modelShares: isEmpty ? [] : [
            makeModelShare(name: "Model alpha", spend: "64.20", requests: 2_400, tokens: 410_000_000),
            makeModelShare(name: "Model beta", spend: "32.10", requests: 1_800, tokens: 310_000_000),
            makeModelShare(name: "Model gamma", spend: "19.26", requests: 1_200, tokens: 220_000_000),
            makeModelShare(name: "Model delta", spend: "8.00", requests: 700, tokens: 100_000_000),
            makeModelShare(name: "Model epsilon", spend: "4.84", requests: 300, tokens: 50_000_000),
        ],
        dailySeries: isEmpty ? [] : [
            makeDailyPoint(day: utcDate(2026, 12, 25), spend: "6.00", isPartial: false),
            makeDailyPoint(day: utcDate(2026, 12, 26), spend: "7.00", isPartial: false),
            makeDailyPoint(day: utcDate(2026, 12, 27), spend: "8.00", isPartial: false),
            makeDailyPoint(day: utcDate(2026, 12, 28), spend: "9.20", isPartial: false),
            makeDailyPoint(day: utcDate(2026, 12, 29), spend: "7.50", isPartial: false),
            makeDailyPoint(day: utcDate(2026, 12, 30), spend: "8.10", isPartial: false),
            makeDailyPoint(day: utcDate(2026, 12, 31), spend: "3.10", isPartial: true),
        ],
        refreshedAt: utcDate(2026, 12, 31, hour: 10, minute: 8),
        state: state,
        staleReason: state == .stale ? "Refresh failed" : nil
    )
}

struct WidgetDisplayModelTests {
    @Test func testDisplayModelLoadsReadySnapshotFromFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = WidgetSnapshotStore(
            fileURL: directory.appendingPathComponent("widget-snapshot.json")
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        try store.save(makeSnapshot(state: .ready))
        let snapshot = try store.load()
        let model = WidgetDisplayModel(snapshot: snapshot, kind: .myOverview)

        #expect(model.state == .ready)
        #expect(model.spendText == "$128")
        #expect(model.stateLabel == "Ready")
    }

    @Test func testSubDollarSpendRemainsVisibleAsCents() {
        let model = WidgetDisplayModel(
            snapshot: makeSnapshot(spend: "0.16"),
            kind: .myOverview
        )

        #expect(model.spendText == "$0.16")
    }

    @Test func testDisplayModelLoadsStaleSnapshotFromFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = WidgetSnapshotStore(
            fileURL: directory.appendingPathComponent("widget-snapshot.json")
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        try store.save(makeSnapshot(state: .stale))
        let snapshot = try store.load()
        let model = WidgetDisplayModel(snapshot: snapshot, kind: .myOverview)

        #expect(model.state == .stale)
        #expect(model.stateLabel == "Stale data")
    }

    @Test func testDisplayModelLoadsEmptySnapshotAsNoData() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = WidgetSnapshotStore(
            fileURL: directory.appendingPathComponent("widget-snapshot.json")
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        try store.save(makeSnapshot(isEmpty: true))
        let snapshot = try store.load()
        let model = WidgetDisplayModel(snapshot: snapshot, kind: .myOverview)

        #expect(model.state == .noData)
        #expect(model.stateLabel == "No data yet")
    }

    @Test func testDisplayStateSelection() {
        #expect(WidgetDisplayModel(snapshot: nil, kind: .myOverview).state == .setup)
        #expect(
            WidgetDisplayModel(
                snapshot: makeSnapshot(isEmpty: true),
                kind: .myOverview
            ).state == .noData
        )
        #expect(
            WidgetDisplayModel(
                snapshot: makeSnapshot(state: .stale),
                kind: .myOverview
            ).state == .stale
        )

        let readyModel = WidgetDisplayModel(
            snapshot: makeSnapshot(state: .ready),
            kind: .myOverview
        )
        #expect(readyModel.state == .ready)
        #expect(readyModel.isPartial == false)

        let partialModel = WidgetDisplayModel(
            snapshot: makeSnapshot(state: .partial),
            kind: .myOverview
        )
        #expect(partialModel.state == .ready)
        #expect(partialModel.isPartial == true)
    }

    @Test func testFormattedOverviewAndAccessibilitySummary() {
        let model = WidgetDisplayModel(
            snapshot: makeSnapshot(),
            kind: .myOverview
        )

        #expect(model.spendText == "$128")
        #expect(model.requestText == "8.4K")
        #expect(model.tokenText == "1.2B")
        #expect(model.periodText == "Dec 1–31")
        #expect(model.dataThroughText == "Dec 30")
        #expect(model.lastUpdatedText == "10:08")
        #expect(model.stateLabel == "Ready")
        #expect(model.accessibilitySummary.contains("Spend $128"))
        #expect(model.accessibilitySummary.contains("Requests 8.4K"))
        #expect(model.accessibilitySummary.contains("Tokens 1.2B"))
        #expect(model.accessibilitySummary.contains("Data through Dec 30"))
        #expect(model.accessibilitySummary.contains("Last update 10:08"))
    }

    @Test func testPartialDayIsDistinctFromCompleteAndMissingDays() {
        let model = WidgetDisplayModel(
            snapshot: makeSnapshot(),
            kind: .dailyTrend
        )
        let trend = model.dailyTrend

        #expect(trend.points.count == 7)
        #expect(trend.partialDayCount == 1)
        #expect(trend.points.last?.isPartial == true)
        #expect(trend.totalText == "$49")
        #expect(trend.peakDayText == "Dec 28")
        #expect(trend.peakValueText == "$9")
        #expect(trend.hasPartialDays == true)
        #expect(model.accessibilitySummary.contains("1 partial day"))
    }

    @Test func testDeepLinkURLs() {
        let kinds: [WidgetKind] = [
            .myOverview,
            .modelMix,
            .dailyTrend,
            .personalDashboard,
        ]
        let urls = kinds.map(\.deepLinkURL)

        #expect(urls == [
            URL(string: "enmaas://widget/my-overview")!,
            URL(string: "enmaas://widget/model-mix")!,
            URL(string: "enmaas://widget/daily-trend")!,
            URL(string: "enmaas://widget/personal-dashboard")!,
        ])
        #expect(Set(urls.map(\.absoluteString)).count == kinds.count)
    }

    @Test func testModelMixUsesSpendSharesWithDirectLabels() {
        let model = WidgetDisplayModel(
            snapshot: makeSnapshot(),
            kind: .modelMix
        )

        #expect(model.slices.count == 4)
        #expect(model.slices.map(\.label) == [
            "Model alpha",
            "Model beta",
            "Model gamma",
            "Other",
        ])
        #expect(model.slices.map(\.share) == [
            Decimal(string: "0.50")!,
            Decimal(string: "0.25")!,
            Decimal(string: "0.15")!,
            Decimal(string: "0.10")!,
        ])
        #expect(model.slices.last?.detail == "2 models")
        #expect(model.metricTitle == "Share of estimated spend")
    }
}
