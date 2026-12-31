import EnMaaSCore
import Foundation

enum PlatformFixtures {
    static func data(for platform: UsagePlatform) throws -> Data {
        switch platform {
        case .cursor:
            return Data("""
            {
              "data": {
                "cyber_spend": "2.50",
                "cyber_tokens": 123,
                "cyber_data_available": true,
                "enterprise_spend": "3.75",
                "cursor_summary": {
                  "total_spend": "10.25",
                  "days_with_usage": 4,
                  "avg_daily_spend": "2.5625",
                  "primary_model": "synthetic-cursor-model"
                },
                "vertex_summary": {
                  "total_spend": "99.99",
                  "days_with_usage": 9,
                  "avg_daily_spend": "11.11",
                  "primary_model": "synthetic-vertex-model"
                },
                "openai_summary": {
                  "total_spend": "88.88",
                  "days_with_usage": 8,
                  "avg_daily_spend": "11.11",
                  "primary_model": "synthetic-openai-model"
                },
                "suggested_limit": {
                  "monthly_limit": 100,
                  "mtd_spend": 16.5,
                  "progress_pct": 16.5,
                  "daily_target": 3.2,
                  "department": "synthetic-department"
                },
                "total_spend": "99.99",
                "budget_remaining": "0.01",
                "cursor_daily": [
                  { "day": "2026-12-28", "spend": "1.00" },
                  { "day": "2026-12-29", "spend": "2.00" },
                  { "day": "2026-12-30", "spend": "3.00" },
                  { "day": "2026-12-31", "spend": "4.25" }
                ],
                "vertex_daily": [
                  { "day": "2026-12-28", "spend": "9.99" }
                ],
                "openai_daily": [
                  { "day": "2026-12-28", "spend": "8.88" },
                  { "day": "2026-12-29", "spend": "8.88" }
                ],
                "included_platforms": [
                  "cursor",
                  "vertex",
                  "openai",
                  "cyber",
                  "enterprise"
                ]
              },
              "meta": {
                "user": "synthetic-meta-user",
                "role": "ic",
                "generated_at": "2026-12-31T01:02:03.789+05:30"
              }
            }
            """.utf8)
        case .openai:
            return Data("""
            {
              "data": {
                "total_requests": 12,
                "total_input_tokens": 100,
                "total_output_tokens": 50,
                "days_with_data": 3,
                "spend_cents": null,
                "days": [
                  { "day": "2026-12-28", "requests": 4, "input_tokens": 30, "output_tokens": 15 },
                  { "day": "2026-12-29", "requests": 4, "input_tokens": 35, "output_tokens": 15 },
                  { "day": "2026-12-30", "requests": 4, "input_tokens": 35, "output_tokens": 20 }
                ]
              },
              "meta": {
                "user": "synthetic-meta-user",
                "role": "ic",
                "generated_at": "2026-12-31T01:02:03.789+05:30"
              }
            }
            """.utf8)
        case .chatGPTEnterprise:
            return Data("""
            {
              "data": {
                "platform": "chatgpt-enterprise",
                "start_date": "2026-12-01T00:00:00Z",
                "end_date": "2026-12-31T00:00:00Z",
                "coverage": "none",
                "complete_through": null,
                "last_successful_sync_at": "2026-12-31T01:02:03.456+05:30",
                "charge_source": "synthetic-charge-source",
                "usage_charge_definition": "synthetic-definition",
                "usage_charge_native_usd_definition": "synthetic-native-definition",
                "usage_charge_estimated_usd_definition": "synthetic-estimated-definition",
                "days": []
              },
              "meta": {
                "user": "synthetic-meta-user",
                "role": "ic",
                "generated_at": "2026-12-31T01:02:03.789+05:30"
              }
            }
            """.utf8)
        case .openaiCyber:
            return Data("""
            {
              "data": {
                "platform": "openai-cyber",
                "start_date": "2026-12-01T00:00:00Z",
                "end_date": "2026-12-31T00:00:00Z",
                "coverage": "partial",
                "complete_through": null,
                "last_successful_sync_at": "2026-12-31T01:02:03.456+05:30",
                "charge_source": "synthetic-charge-source",
                "usage_charge_definition": "synthetic-definition",
                "usage_charge_native_usd_definition": "synthetic-native-definition",
                "usage_charge_estimated_usd_definition": "synthetic-estimated-definition"
              },
              "meta": {
                "user": "synthetic-meta-user",
                "role": "ic",
                "generated_at": "2026-12-31T01:02:03.789+05:30"
              }
            }
            """.utf8)
        case .anthropic:
            return Data("""
            {
              "data": {
                "covered_days": 2,
                "requested_days": 31,
                "status": "partial",
                "last_successful_sync": "2026-12-31T01:02:03.456+05:30",
                "users": [
                  { "user": "synthetic-user-a", "requests": 2, "input_tokens": 10, "output_tokens": 20, "spend_usd": "1.25" },
                  { "user": "synthetic-user-b", "requests": 1, "input_tokens": 15, "output_tokens": 25, "spend_usd": "2.50" }
                ]
              },
              "meta": {
                "user": "synthetic-meta-user",
                "role": "ic",
                "generated_at": "2026-12-31T01:02:03.789+05:30"
              }
            }
            """.utf8)
        }
    }
}
