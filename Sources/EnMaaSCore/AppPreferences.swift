import Foundation

public enum MenuMetric: String, CaseIterable, Codable, Sendable {
    case estimatedSpend
    case thisMonthSpend
    case compactTokens
    case enmaasMTDSpend
    case allPlatformMTDSpend

    package var canonicalValue: Self {
        switch self {
        case .estimatedSpend, .thisMonthSpend:
            .enmaasMTDSpend
        case .compactTokens, .enmaasMTDSpend, .allPlatformMTDSpend:
            self
        }
    }
}

public enum MenuBarLabelStyle: String, CaseIterable, Codable, Sendable {
    case compact
    case iconOnly
}

public struct AppPreferences {
    private let defaults: UserDefaults
    private let menuMetricKey = "menuMetric"
    private let labelStyleKey = "labelStyle"
    private let thresholdPercentKey = "thresholdPercent"
    private let usagePeriodKey = "usagePeriod"
    private let customRangeStartKey = "usagePeriodCustomStart"
    private let customRangeEndKey = "usagePeriodCustomEnd"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    package var setupDismissed: Bool {
        get { defaults.bool(forKey: "setupDismissed") }
        nonmutating set { defaults.set(newValue, forKey: "setupDismissed") }
    }

    public var menuMetric: MenuMetric {
        get {
            let storedValue = defaults.string(forKey: menuMetricKey)
            let metric = storedValue.flatMap(MenuMetric.init(rawValue:))?.canonicalValue ?? .enmaasMTDSpend
            if storedValue != nil, storedValue != metric.rawValue {
                defaults.set(metric.rawValue, forKey: menuMetricKey)
            }
            return metric
        }
        set {
            defaults.set(newValue.canonicalValue.rawValue, forKey: menuMetricKey)
        }
    }

    public var labelStyle: MenuBarLabelStyle {
        get {
            let storedValue = defaults.string(forKey: labelStyleKey)
            return storedValue.flatMap(MenuBarLabelStyle.init(rawValue:)) ?? .compact
        }
        set {
            defaults.set(newValue.rawValue, forKey: labelStyleKey)
        }
    }

    public var thresholdPercent: Int? {
        get {
            guard defaults.object(forKey: thresholdPercentKey) != nil else { return nil }
            let value = defaults.integer(forKey: thresholdPercentKey)
            return (1...100).contains(value) ? value : nil
        }
        set {
            guard let newValue else {
                defaults.removeObject(forKey: thresholdPercentKey)
                return
            }
            defaults.set(min(max(newValue, 1), 100), forKey: thresholdPercentKey)
        }
    }

    public var usageSelection: UsageSelection {
        get {
            switch defaults.string(forKey: usagePeriodKey) {
            case "today":
                .today
            case "thisMonth":
                .thisMonth
            case "last7Days":
                .last7Days
            case "last30Days":
                .last30Days
            case "last90Days":
                .last90Days
            case "last12Months":
                .last12Months
            case "maxWindow":
                .maxWindow
            case "custom":
                storedCustomSelection() ?? .thisMonth
            default:
                .thisMonth
            }
        }
        set {
            switch newValue {
            case .today:
                storeUsagePeriod("today")
            case .thisMonth:
                storeUsagePeriod("thisMonth")
            case .last7Days:
                storeUsagePeriod("last7Days")
            case .last30Days:
                storeUsagePeriod("last30Days")
            case .last90Days:
                storeUsagePeriod("last90Days")
            case .last12Months:
                storeUsagePeriod("last12Months")
            case .maxWindow:
                storeUsagePeriod("maxWindow")
            case .custom(let window):
                defaults.set("custom", forKey: usagePeriodKey)
                defaults.set(window.start.timeIntervalSince1970, forKey: customRangeStartKey)
                defaults.set(window.end.timeIntervalSince1970, forKey: customRangeEndKey)
            }
        }
    }

    private func storedCustomSelection() -> UsageSelection? {
        guard defaults.object(forKey: customRangeStartKey) != nil,
              defaults.object(forKey: customRangeEndKey) != nil
        else {
            return nil
        }

        let start = Date(timeIntervalSince1970: defaults.double(forKey: customRangeStartKey))
        let end = Date(timeIntervalSince1970: defaults.double(forKey: customRangeEndKey))
        guard let window = try? UsageWindow(start: start, end: end, now: Date()) else {
            return nil
        }
        return .custom(window)
    }

    private func storeUsagePeriod(_ value: String) {
        defaults.set(value, forKey: usagePeriodKey)
        defaults.removeObject(forKey: customRangeStartKey)
        defaults.removeObject(forKey: customRangeEndKey)
    }
}
