# EnMaasBar data sources and labeling rules

EnMaaS is the primary data source. Version 1 reads only the personal AIR
reporting API with a dedicated reporting key.

## v1 source: AIR reporting API

The AIR origin is deployment configuration; tracked documentation and examples
use `https://air-reporting.example.internal`. The dashboard-session origin is
not configured in v1.

### Contract

- The client sends an HTTPS GET with a Bearer reporting key and accepts JSON.
- Cookies are disabled, local caches are bypassed, HTML/login responses are
  rejected, and redirects to a different origin are rejected without
  forwarding authorization.
- Personal EnMaaS activity queries cover at most 730 inclusive UTC days per
  request. Longer ranges are split into adjacent windows.
- Model, provider, and daily breakdowns are disclosed as unavailable beyond a
  single 730-day window. The daily series is aggregate-only: it does not carry
  a trusted per-model daily history, and the app does not invent one.
- Secondary personal platform endpoints are separate sources with their own
  periods, coverage, states, and cost bases. They never silently extend EnMaaS
  coverage or become a shared team report.
- Only the seven usage counts and decimal estimated spend may be aggregated.
  Aggregation uses checked integer arithmetic; mixed-generation results are
  discarded.
- Error behavior is bounded: 401 stops automatic retries, 403 reports denial,
  and 429/503 honor `Retry-After` with a 300-second cap and at most three
  attempts per cycle.

### Endpoint families

- Identity: `/api/v1/me`
- Current-day aggregate: `/api/v1/ai/today`
- EnMaaS deep dive: `my-activity`, `models`, `providers`, `daily`, `catalog`
- Cross-platform activity:
  `cursor`, `openai`, `chatgpt-enterprise`, `openai-cyber`, and `anthropic`
  `my-activity`
- Insights and metadata: `insights/kpis`, `insights/trend`, `insights/mom`,
  `data-freshness`, `budget`, and `spend-breakdown`

Synthetic fixtures in `Tests/EnMaaSCoreTests/Fixtures` document response
shapes without carrying personal values.

## Honesty and labeling rules

- Every number names its queried period and data-through date.
- AIR ingests reporting data hourly. EnMaasBar refreshes its local projection
  about every five minutes. “Refreshed at” means when EnMaasBar made its
  request; “Data through” means AIR's latest complete publication date. A local
  refresh never changes AIR's ingestion coverage, and the two timestamps are
  never combined.
- EnMaaS spend is an estimate and is not billed cost.
- OpenAI Enterprise is provider-reported usage charges, not invoiced cost.
- Anthropic is reported cost and excludes priority-tier charges.
- Cross-platform totals mix these bases, so every combined total carries the
  caveat: “Estimates and provider-reported charges; not billed cost.”
- Partial platform coverage is marked explicitly and contributes a `~` marker.
- Disabled, empty, failed, and partially covered platforms render four distinct
  labels and never collapse to zero.
- A zero or missing budget target means “no budget configured”, not a `$0`
  budget.
- No forecast, quota, reset date, transaction log, cache hit rate, or
  hosted/frontier split is invented.

## Origin configuration

Candidate resolution order:

1. `ENMAAS_AIR_ORIGIN`
2. `airOrigin` from `~/.config/enmaas-menubar/config.json`
3. Tracked placeholder `https://air-reporting.example.internal`

This order selects the effective candidate. It does not make a host trusted:
the AIR service owner must provide the official origin through a trusted
internal channel, and a credential verified against one origin must not be
reused for another. The config file must be owner-only. If the placeholder is
reached, the UI and CLI show a configuration-required state, no network request
is made, and no usage value is fabricated.

The approved origin also determines the AIR developer-guide link and every
request target. Channel 2 dashboard-session data remains a future, strictly
opt-in path and does not contribute to v1 coverage or totals.

## Future appendix: Channel 2

Channel 2 would read quota, model pricing, and recent transactions from the
EnMaaS dashboard session. It is intentionally **deferred out of v1** and will be
strictly opt-in.

If implemented later, it must:

- use an in-app `WKWebView` sign-in flow with a non-persistent data store;
- keep any session state in process memory only;
- reject cross-origin redirects for API requests;
- label every resulting number “dashboard data — unofficial”;
- degrade gracefully to AIR-only whenever the session is absent or expired;
- never import, persist, log, or commit browser cookies.

None of this code is enabled in the v1 application.
