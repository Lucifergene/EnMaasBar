import AppKit
import EnMaaSWidgetKit

@MainActor
final class WidgetURLRouter: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(receive)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        false
    }

    private var pending: WidgetKind?
    private var activate: ((WidgetKind) -> Void)?

    func receive(_ url: URL) {
        guard let kind = WidgetKind.allCases.first(where: { $0.deepLinkURL.absoluteString == url.absoluteString })
        else { return }

        if let activate {
            activate(kind)
        } else {
            pending = kind
        }
    }

    func attach(_ activate: @escaping (WidgetKind) -> Void) {
        self.activate = activate
        if let pending {
            self.pending = nil
            activate(pending)
        }
    }
}
