import AppKit
import ApplicationServices

// UI smoke for the packaged EnMaaS menu-bar app during development.
//
//   swift scripts/ui-smoke.swift            report current state only
//   swift scripts/ui-smoke.swift --open     click the status item, require a ready panel
//   swift scripts/ui-smoke.swift --window   open the dashboard window from the panel
//   swift scripts/ui-smoke.swift --refresh  press Refresh, require a completed refresh
//
// Exits 0 only on verified markers; 1 on failure, timeout, or when zero or
// multiple app instances are running (the checks assume exactly one).
// Requires the Accessibility permission for the invoking terminal and never
// reads credentials.
//
// Verification notes: the controller and the source metadata can both render
// the string "Ready", so --refresh requires observing the controller's
// "Loading…" state after the press before accepting any terminal state; a
// refresh that fails with retained data shows "Stale — showing last
// successful data" and fails the check.

private func value(_ object: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(object, name as CFString, &result) == .success ? result : nil
}

private func elements(_ object: AXUIElement, _ name: String) -> [AXUIElement] {
    value(object, name) as? [AXUIElement] ?? []
}

private func walk(_ object: AXUIElement, depth: Int) -> [AXUIElement] {
    [object] + (depth > 0 ? elements(object, kAXChildrenAttribute).flatMap { walk($0, depth: depth - 1) } : [])
}

private let panelMarker = "My usage"
private let windowMarker = "EnMaaS Usage"
private let requiredMarkers = ["EST. SPEND"]
private let errorMarkers = [
    "Refresh failed", "Credential access failed", "Unexpected response",
    "Sign-in required", "Setup required", "Access denied", "Service unavailable",
    "Stale — showing last successful data",
]
private let loadingMarker = "Loading…"

private struct PanelState {
    var panelPresent = false
    var windowPresent = false
    var readyCount = 0
    var loading = false
    var errors: [String] = []
    var required: [String] = []
    var windowCount = 0
    var heights: [Int] = []
}

private func panelState(ax: AXUIElement, pid: pid_t) -> PanelState {
    let windows = elements(ax, kAXWindowsAttribute)
    let texts = windows.flatMap { walk($0, depth: 12) }.flatMap { node in
        [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute]
            .compactMap { value(node, $0) as? String }
    }
    func occurrences(_ needle: String) -> Int {
        texts.filter { $0.localizedCaseInsensitiveContains(needle) }.count
    }
    let heights = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
        .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid }
        .compactMap { bounds -> Int? in
            guard let bounds = bounds[kCGWindowBounds as String] as? [String: Any] else { return nil }
            return bounds["Height"] as? Int
        }
    var state = PanelState()
    state.panelPresent = occurrences(panelMarker) > 0
    state.windowPresent = occurrences(windowMarker) > 0
    state.readyCount = occurrences("Ready")
    state.loading = occurrences(loadingMarker) > 0
    state.errors = errorMarkers.filter { occurrences($0) > 0 }
    state.required = requiredMarkers.filter { occurrences($0) > 0 }
    state.windowCount = windows.count
    state.heights = heights
    return state
}

private func run() -> Int32 {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.akundu.enmaas-menubar")
    guard apps.count == 1, let app = apps.first else {
        if apps.isEmpty {
            print("ui_smoke=unverified reason=app_not_running")
        } else {
            print("ui_smoke=unverified reason=multiple_instances")
        }
        return 1
    }

    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 1)

    var extra: CFTypeRef?
    let menuStatus = AXUIElementCopyAttributeValue(ax, "AXExtrasMenuBar" as CFString, &extra)
    let menuItems = extra.map { walk($0 as! AXUIElement, depth: 3) } ?? []
    let menu = menuItems.first {
        let role = value($0, kAXRoleAttribute) as? String
        let subrole = value($0, kAXSubroleAttribute) as? String
        return role == "AXMenuExtra" || subrole == "AXMenuExtra" || role == "AXMenuBarItem"
    }
    guard menuStatus == .success, let menu else {
        print("ui_smoke=unverified reason=status_item_not_found")
        return 1
    }

    func summary(_ state: PanelState) -> String {
        "panel=\(state.panelPresent) window=\(state.windowPresent) ready=\(state.readyCount) required=\(state.required.joined(separator: "|")) errors=\(state.errors.joined(separator: "|")) windows=\(state.windowCount) heights=\(state.heights.map(String.init).joined(separator: ","))"
    }

    func wait(until deadline: Date, requireLoadingFirst: Bool, verifiedLabel: String) -> Int32 {
        var loadingSeen = false
        while Date() < deadline {
            let state = panelState(ax: ax, pid: app.processIdentifier)
            if !state.errors.isEmpty {
                print("ui_smoke=unverified \(summary(state))")
                return 1
            }
            if state.loading { loadingSeen = true }
            let terminalSuccess = state.panelPresent && state.readyCount >= 1
                && state.required.count == requiredMarkers.count
            if requireLoadingFirst {
                if loadingSeen, !state.loading, terminalSuccess {
                    print("ui_smoke=verified \(verifiedLabel) \(summary(state))")
                    return 0
                }
                if loadingSeen, !state.loading {
                    print("ui_smoke=unverified \(summary(state))")
                    return 1
                }
            } else if terminalSuccess {
                print("ui_smoke=verified \(verifiedLabel) \(summary(state))")
                return 0
            }
            RunLoop.current.run(until: Date().addingTimeInterval(requireLoadingFirst ? 0.1 : 0.4))
        }
        let final = panelState(ax: ax, pid: app.processIdentifier)
        let reason = requireLoadingFirst && !final.loading ? "loading_not_observed" : "timeout"
        print("ui_smoke=unverified reason=\(reason) \(summary(final))")
        return 1
    }

    let arguments = Set(CommandLine.arguments.dropFirst())
    if arguments.contains("--open") {
        if !panelState(ax: ax, pid: app.processIdentifier).panelPresent {
            AXUIElementPerformAction(menu, kAXPressAction as CFString)
        }
        return wait(until: Date().addingTimeInterval(25), requireLoadingFirst: false, verifiedLabel: "open")
    }

    if arguments.contains("--refresh") {
        let openDeadline = Date().addingTimeInterval(10)
        while !panelState(ax: ax, pid: app.processIdentifier).panelPresent, Date() < openDeadline {
            AXUIElementPerformAction(menu, kAXPressAction as CFString)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        let buttons = elements(ax, kAXWindowsAttribute).flatMap { walk($0, depth: 12) }
        guard let refresh = buttons.first(where: { node in
            [kAXTitleAttribute, kAXDescriptionAttribute].contains {
                (value(node, $0) as? String) == "Refresh"
            }
        }) else {
            print("ui_smoke=unverified reason=refresh_control_not_found_or_panel_closed")
            return 1
        }
        guard AXUIElementPerformAction(refresh, kAXPressAction as CFString) == .success else {
            print("ui_smoke=unverified reason=refresh_press_failed")
            return 1
        }
        return wait(until: Date().addingTimeInterval(30), requireLoadingFirst: true, verifiedLabel: "refresh")
    }

    if arguments.contains("--window") {
        let openDeadline = Date().addingTimeInterval(10)
        while !panelState(ax: ax, pid: app.processIdentifier).panelPresent, Date() < openDeadline {
            AXUIElementPerformAction(menu, kAXPressAction as CFString)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        let controls = elements(ax, kAXWindowsAttribute).flatMap { walk($0, depth: 12) }
        guard let openWindow = controls.first(where: { node in
            [kAXTitleAttribute, kAXDescriptionAttribute].contains {
                (value(node, $0) as? String) == "Open Window"
            }
        }) else {
            print("ui_smoke=unverified reason=open_window_control_not_found_or_panel_closed")
            return 1
        }
        guard AXUIElementPerformAction(openWindow, kAXPressAction as CFString) == .success else {
            print("ui_smoke=unverified reason=open_window_press_failed")
            return 1
        }

        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline {
            let state = panelState(ax: ax, pid: app.processIdentifier)
            if !state.errors.isEmpty {
                print("ui_smoke=unverified \(summary(state))")
                return 1
            }
            if state.windowPresent, state.required.count == requiredMarkers.count {
                print("ui_smoke=verified window \(summary(state))")
                return 0
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        let final = panelState(ax: ax, pid: app.processIdentifier)
        print("ui_smoke=unverified reason=window_not_opened \(summary(final))")
        return 1
    }

    print("ui_smoke=report \(summary(panelState(ax: ax, pid: app.processIdentifier)))")
    return 0
}

exit(run())
