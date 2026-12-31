#if os(macOS)
import Foundation
import Testing

struct ReleaseMetadataTests {
  @Test func metadataKeepsNumericBundleVersionsAndRecordsProvenance() throws {
    let testFile = URL(fileURLWithPath: #filePath)
    let repository = testFile.deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    let sourceAppPlist = repository
      .appending(path: "Resources/Info.plist")
    let sourceWidgetPlist = repository
      .appending(path: "Sources/EnMaaSWidget/Info.plist")
    let script = repository
      .appending(path: "scripts/release-metadata.sh")
    let temporaryDirectory = FileManager.default.temporaryDirectory
      .appending(path: "enmaas-release-metadata-\(UUID().uuidString)")

    try FileManager.default.createDirectory(
      at: temporaryDirectory,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

    let appPlist = temporaryDirectory.appending(path: "app.plist")
    let widgetPlist = temporaryDirectory.appending(path: "widget.plist")
    try FileManager.default.copyItem(at: sourceAppPlist, to: appPlist)
    try FileManager.default.copyItem(at: sourceWidgetPlist, to: widgetPlist)

    var environment = ProcessInfo.processInfo.environment
    environment["RELEASE_VERSION"] = "1.2.3-rc.1"
    environment["SOURCE_REVISION"] = "0123456789abcdef0123456789abcdef01234567"
    environment["TOOLCHAIN_DESCRIPTION"] = "Swift 6.4.4 test toolchain"
    environment["GITHUB_REPOSITORY"] = "example/enmaas"

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path, appPlist.path, widgetPlist.path]
    process.environment = environment
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)

    let expectedProvenance: [String: String] = [
      "EnMaaSBuildVersion": "1.2.3-rc.1",
      "EnMaaSSourceRevision": "0123456789abcdef0123456789abcdef01234567",
      "EnMaaSToolchain": "Swift 6.4.4 test toolchain",
      "EnMaaSReleaseRepository": "example/enmaas",
    ]

    for plist in [appPlist, widgetPlist] {
      let data = try Data(contentsOf: plist)
      let dictionary = try XCTUnwrapCompat(
        PropertyListSerialization.propertyList(
          from: data,
          options: [],
          format: nil
        ) as? [String: Any]
      )
      #expect(dictionary["CFBundleShortVersionString"] as? String == "1.2.3")
      #expect(dictionary["CFBundleVersion"] as? String == "1.2.3")
      for (key, value) in expectedProvenance {
        #expect(dictionary[key] as? String == value)
      }
    }
  }
}

private func XCTUnwrapCompat<T>(_ value: T?) throws -> T {
  guard let value else {
    throw CocoaError(.fileReadCorruptFile)
  }
  return value
}
#endif
