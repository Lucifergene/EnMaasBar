import Foundation
import Testing
@testable import EnMaaSMenuBar

struct DevKeyArgumentTests {
    @Test func absentFlagParsesNil() throws {
        #expect(try DevKeyArgument.parse(["EnMaaSMenuBar"]) == nil)
    }

    @Test func flagWithPathParsesFileURL() throws {
        let url = try DevKeyArgument.parse(["EnMaaSMenuBar", "--dev-key", "/tmp/reporting-key"])
        #expect(url == URL(fileURLWithPath: "/tmp/reporting-key"))
    }

    @Test func flagWithoutPathThrows() {
        #expect(throws: DevKeyArgumentError.missingPath.self) {
            _ = try DevKeyArgument.parse(["EnMaaSMenuBar", "--dev-key"])
        }
    }
}

extension DevKeyArgumentTests {
    @MainActor
    @Test func developmentAndSyntheticLaunchesDoNotSelectProductionWidgetStore() {
        let production = EnMaaSMenuBarApp.widgetStore(isSynthetic: false, devKeyURL: nil)
        #expect(production != nil)
        let development = EnMaaSMenuBarApp.widgetStore(
            isSynthetic: false, devKeyURL: URL(fileURLWithPath: "/tmp/synthetic-key")
        )
        let synthetic = EnMaaSMenuBarApp.widgetStore(isSynthetic: true, devKeyURL: nil)
        #expect(development?.fileURL != production?.fileURL)
        #expect(synthetic?.fileURL != production?.fileURL)
    }
}
