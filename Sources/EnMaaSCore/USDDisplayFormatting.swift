import Foundation

/// Formats a USD amount for display without changing the value used in calculations.
public func formatUSDDisplayValue(_ value: Decimal) -> String {
    let magnitude = value < .zero ? -value : value
    let showsCents = magnitude < 1

    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.numberStyle = .decimal
    formatter.usesGroupingSeparator = false
    formatter.roundingMode = .halfUp
    formatter.minimumFractionDigits = showsCents ? 2 : 0
    formatter.maximumFractionDigits = showsCents ? 2 : 0

    return formatter.string(from: value as NSDecimalNumber) ?? value.description
}
