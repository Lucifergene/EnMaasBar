import EnMaaSCore
import SwiftUI

func makeDonutSlices(
    rows: [ModelUsageRow],
    metric: DashboardDonutMetric
) -> [DonutSlice] {
    let sources = rows.map { row in
        WidgetSliceSource(
            name: row.model,
            value: metric.value(for: row.metrics)
        )
    }

    return makeWidgetSlices(from: sources).map { slice in
        DonutSlice(
            id: slice.id,
            label: slice.label,
            value: slice.value,
            formattedValue: metric.format(slice.value),
            fraction: slice.share,
            detail: slice.detail,
            color: DonutSlice.palette[slice.colorIndex]
        )
    }
}
