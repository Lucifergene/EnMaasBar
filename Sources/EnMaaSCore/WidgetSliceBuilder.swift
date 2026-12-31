import Foundation

public struct WidgetSliceSource: Equatable, Sendable {
    public let name: String
    public let value: Decimal

    public init(name: String, value: Decimal) {
        self.name = name
        self.value = value
    }
}

public struct WidgetSlice: Equatable, Sendable {
    public let id: String
    public let label: String
    public let value: Decimal
    public let share: Decimal
    public let detail: String?
    public let colorIndex: Int

    public init(
        id: String,
        label: String,
        value: Decimal,
        share: Decimal,
        detail: String?,
        colorIndex: Int
    ) {
        self.id = id
        self.label = label
        self.value = value
        self.share = share
        self.detail = detail
        self.colorIndex = colorIndex
    }
}

public func makeWidgetSlices(
    from sources: [WidgetSliceSource],
    otherLabel: String = "Other models"
) -> [WidgetSlice] {
    guard !sources.isEmpty else { return [] }

    let total = sources.map(\.value).reduce(Decimal.zero, +)
    guard total > 0 else { return [] }

    let sortedSources = sources.sorted { $0.value > $1.value }
    let topSources = sortedSources.prefix(3)
    let otherSources = sortedSources.dropFirst(3)

    var slices = topSources.enumerated().map { index, source in
        WidgetSlice(
            id: source.name,
            label: source.name,
            value: source.value,
            share: source.value / total,
            detail: nil,
            colorIndex: index
        )
    }

    if !otherSources.isEmpty {
        let otherValue = otherSources.map(\.value).reduce(Decimal.zero, +)
        slices.append(
            WidgetSlice(
                id: "other-models",
                label: otherLabel,
                value: otherValue,
                share: otherValue / total,
                detail: "\(otherSources.count) models",
                colorIndex: 3
            )
        )
    }

    return slices
}
