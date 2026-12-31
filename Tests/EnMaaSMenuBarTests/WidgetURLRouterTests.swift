import Foundation
import EnMaaSWidgetKit
import Testing
@testable import EnMaaSMenuBar

@MainActor
struct WidgetURLRouterTests {
    @Test func coldActivationWaitsForTheSceneAndOpensOnce() {
        let router = WidgetURLRouter()
        router.receive(WidgetKind.dailyTrend.deepLinkURL)
        var received: [WidgetKind] = []
        router.attach { received.append($0) }
        router.attach { received.append($0) }
        #expect(received == [.dailyTrend])
    }

    @Test func warmActivationAcceptsOnlyExactRegisteredWidgetLinks() throws {
        let router = WidgetURLRouter()
        var received: [WidgetKind] = []
        router.attach { received.append($0) }
        for value in [
            "enmaas://widget/my-overview/", "enmaas://widget/not-a-kind",
            "enmaas://widget/my-overview?test=1", "enmaas://widget/my-overview#anchor",
            "enmaas://widget/%6dy-overview", "enmaas://user@widget/my-overview",
            "enmaas://widget:99/my-overview", "enmaas://other/my-overview",
            "https://widget/my-overview",
        ] {
            router.receive(try #require(URL(string: value)))
        }
        for kind in WidgetKind.allCases { router.receive(kind.deepLinkURL) }
        #expect(received == WidgetKind.allCases)
    }
}
