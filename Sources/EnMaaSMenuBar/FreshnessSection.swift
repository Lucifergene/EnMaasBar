import EnMaaSCore
import Foundation
import SwiftUI

enum FreshnessDeltaDirection: Equatable {
    case up
    case down
    case flat
    case unavailable
}

struct FreshnessSourceRow: Identifiable, Equatable {
    let name: String
    let status: String
    let lastSuccessText: String

    var id: String { name }
}

struct FreshnessKpiRow: Identifiable, Equatable {
    let title: String
    let value: String
    let context: String

    var id: String { title }
}

struct MonthOverMonthDelta: Equatable {
    let text: String
    let direction: FreshnessDeltaDirection
}

struct FreshnessSectionModel {
    let overview: PersonalOverview?

    var disclosureTitle: String {
        "Freshness and KPIs"
    }

    var checkedAtText: String {
        guard let checkedAt = overview?.freshness?.checkedAt else {
            return "Checked unavailable"
        }
        return "Checked \(Self.utcTimestamp(checkedAt)) UTC"
    }

    var sourceRows: [FreshnessSourceRow] {
        (overview?.freshness?.sources ?? []).map { source in
            FreshnessSourceRow(
                name: source.name,
                status: Self.statusLabel(source.status),
                lastSuccessText: Self.lastSuccessText(source.lastSuccessAt)
            )
        }
    }

    var kpiRows: [FreshnessKpiRow] {
        guard let kpis = overview?.kpis else { return [] }
        let context = Self.kpiContext(
            daysOfData: kpis.daysOfData,
            checkedAt: overview?.freshness?.checkedAt
        )

        return [
            FreshnessKpiRow(
                title: "TOTAL SPEND · NOT BILLED",
                value: kpis.totalSpend.map(formatCompactUSD) ?? "Unavailable",
                context: context
            ),
            FreshnessKpiRow(
                title: "TOTAL TOKENS",
                value: kpis.totalTokens.map(formatCompactTokenCount) ?? "Unavailable",
                context: context
            ),
            FreshnessKpiRow(
                title: "ACTIVE USERS",
                value: kpis.activeUsers.map(String.init) ?? "Unavailable",
                context: context
            ),
            FreshnessKpiRow(
                title: "COST CENTERS",
                value: kpis.costCenters.map(String.init) ?? "Unavailable",
                context: context
            ),
        ]
    }

    private static func statusLabel(_ rawValue: String) -> String {
        switch rawValue.lowercased() {
        case "ready", "fresh", "up_to_date":
            "Ready"
        case "partial":
            "Partial"
        case "stale", "delayed":
            "Stale"
        case "failed", "error", "unavailable":
            "Failed"
        default:
            rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    private static func lastSuccessText(_ date: Date?) -> String {
        guard let date else { return "Last success unavailable" }
        return "Last success \(utcTimestamp(date)) UTC"
    }

    private static func kpiContext(daysOfData: Int?, checkedAt: Date?) -> String {
        let daysText = daysOfData.map(String.init) ?? "unknown"
        let checkedText = checkedAt.map { "checked \(utcTimestamp($0)) UTC" }
            ?? "check time unavailable"
        return "\(daysText) days of data · \(checkedText)"
    }

    private static func utcTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

struct FreshnessSectionView: View {
    let model: FreshnessSectionModel

    var body: some View {
        DisclosureGroup(model.disclosureTitle) {
            VStack(alignment: .leading, spacing: 14) {
                Text(model.checkedAtText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                sourceList
                kpiGrid
            }
            .padding(.top, 4)
        }
        .font(.headline)
        .padding(14)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
    }

    private var sourceList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Data sources")
                .font(.subheadline.weight(.semibold))

            if model.sourceRows.isEmpty {
                Text("Freshness data unavailable")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.sourceRows) { row in
                        sourceRow(row)
                    }
                }
            }
        }
    }

    private func sourceRow(_ row: FreshnessSourceRow) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.callout.weight(.medium))
                Text(row.lastSuccessText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(row.status)
                .font(.callout.weight(.medium))
                .foregroundStyle(statusColor(row.status))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.status), \(row.lastSuccessText)")
    }

    private var kpiGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Insight KPIs")
                .font(.subheadline.weight(.semibold))

            if model.kpiRows.isEmpty {
                Text("KPIs unavailable")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                    ],
                    spacing: 10
                ) {
                    ForEach(model.kpiRows) { row in
                        kpiCard(row)
                    }
                }
            }
        }
    }

    private func kpiCard(_ row: FreshnessKpiRow) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(row.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(row.value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(row.context)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(red: 0.04, green: 0.06, blue: 0.09))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.title), \(row.value), \(row.context)")
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "Ready":
            Color(red: 0.22, green: 0.84, blue: 0.50)
        case "Partial":
            Color(red: 1.0, green: 0.70, blue: 0.18)
        case "Stale", "Failed":
            Color(red: 1.0, green: 0.38, blue: 0.38)
        default:
            Color.secondary
        }
    }
}
