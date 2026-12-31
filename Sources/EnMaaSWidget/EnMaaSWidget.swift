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
        SnapshotEntry(date: Date(), snapshot: WidgetSnapshotPresentation.snapshot(isPreview: true, load: loadSnapshot))
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (SnapshotEntry) -> Void
    ) {
        completion(SnapshotEntry(date: Date(), snapshot: WidgetSnapshotPresentation.snapshot(isPreview: context.isPreview, load: loadSnapshot)))
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<SnapshotEntry>) -> Void
    ) {
        let now = Date()
        let snapshot = loadSnapshot()
        var entries = [SnapshotEntry(date: now, snapshot: snapshot)]
        if let snapshot, snapshot.state != .stale {
            let staleAt = WidgetSnapshotPresentation.staleDate(for: snapshot)
            if staleAt > now {
                entries.append(SnapshotEntry(date: staleAt, snapshot: snapshot))
            }
        }
        completion(Timeline(
            entries: entries,
            policy: .after(max(entries.last?.date ?? now, now.addingTimeInterval(WidgetSnapshotPresentation.refreshInterval)))
        ))
    }
}
