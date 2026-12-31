import EnMaaSCore
import EnMaaSWidgetKit
import SwiftUI
import WidgetKit

@main
struct EnMaaSWidgetBundle: WidgetBundle {
    var body: some Widget {
        MyOverviewWidget()
        ModelMixWidget()
        DailyTrendWidget()
        PersonalDashboardWidget()
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

func loadSnapshot() -> WidgetSnapshot? {
    do {
        return try WidgetSnapshotStore.widgetReader.load()
    } catch {
        return nil
    }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: loadSnapshot())
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (SnapshotEntry) -> Void
    ) {
        completion(SnapshotEntry(date: Date(), snapshot: loadSnapshot()))
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<SnapshotEntry>) -> Void
    ) {
        let entry = SnapshotEntry(date: Date(), snapshot: loadSnapshot())
        let nextRefresh = Date().addingTimeInterval(15 * 60)
        completion(
            Timeline(entries: [entry], policy: .after(nextRefresh))
        )
    }
}
