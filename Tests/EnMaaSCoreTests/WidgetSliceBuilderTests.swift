import EnMaaSCore
import Foundation
import Testing

struct WidgetSliceBuilderTests {
    @Test func testShareComputationGroupsOtherModels() {
        let sources = [
            WidgetSliceSource(name: "Model alpha", value: Decimal(string: "64.20")!),
            WidgetSliceSource(name: "Model beta", value: Decimal(string: "32.10")!),
            WidgetSliceSource(name: "Model gamma", value: Decimal(string: "19.26")!),
            WidgetSliceSource(name: "Model delta", value: Decimal(string: "8.00")!),
            WidgetSliceSource(name: "Model epsilon", value: Decimal(string: "4.84")!),
        ]

        let slices = makeWidgetSlices(from: sources)

        #expect(slices.count == 4)
        #expect(slices.map(\.label) == [
            "Model alpha",
            "Model beta",
            "Model gamma",
            "Other models",
        ])
        #expect(slices.map(\.value) == [
            Decimal(string: "64.20")!,
            Decimal(string: "32.10")!,
            Decimal(string: "19.26")!,
            Decimal(string: "12.84")!,
        ])
        #expect(slices.last?.detail == "2 models")
        #expect(slices.last?.colorIndex == 3)

        let totalShare = slices.map(\.share).reduce(Decimal.zero, +)
        #expect(totalShare == Decimal(1))
    }

    @Test func testZeroTotalReturnsNoSlices() {
        let sources = [
            WidgetSliceSource(name: "Model alpha", value: .zero),
            WidgetSliceSource(name: "Model beta", value: .zero),
        ]

        let slices = makeWidgetSlices(from: sources)

        #expect(slices.isEmpty)
    }

    @Test func testFewerThanFourSourcesDoesNotCreateOther() {
        let sources = [
            WidgetSliceSource(name: "Model alpha", value: Decimal(string: "60.00")!),
            WidgetSliceSource(name: "Model beta", value: Decimal(string: "40.00")!),
        ]

        let slices = makeWidgetSlices(from: sources)

        #expect(slices.count == 2)
        #expect(slices.map(\.label) == ["Model alpha", "Model beta"])
        #expect(slices.allSatisfy { $0.detail == nil })
    }
}
