# KPI definitions

Defined in [sql/01_staging_dq.sql](../sql/01_staging_dq.sql), [sql/02_backlog_kpis.sql](../sql/02_backlog_kpis.sql), [sql/03_rate_decomposition.sql](../sql/03_rate_decomposition.sql) and [sql/04_capacity_scenarios.sql](../sql/04_capacity_scenarios.sql). A **service** is one diagnostic test at one treating provider. Counts use the eight individual key tests only.

NHS Scotland's diagnostic standard is that patients should wait no longer than six weeks for one of the eight key diagnostic tests. All monitoring thresholds and review tranches below are proposed for this case study.

| KPI | Definition | Grain | Direction |
|---|---|---|---|
| Ongoing waits | Sum of all published waiting-time bands at month-end, or the published total when age bands are unavailable | Month, board, test | Lower |
| Over 6 weeks | Ongoing waits of 43 days or more | Month, board, test | Lower |
| Overdue share | Over 6 weeks / ongoing waits; null when the denominator is zero or age is unavailable | Any aggregation | Lower; NHS standard implies zero overdue waits |
| Near breach | Ongoing waits of 29-42 days | Month, board, test | Monitor |
| Over 13 weeks | Ongoing waits of 92 days or more | Month, board, test | Lower |
| 365+ days | Ongoing waits in the published "365 days and over" band, available separately from September 2020 | Month, board, test | Zero |
| Completed tests | Published monthly activity total | Month, board, test | Context-dependent |
| Completed within 6 weeks % | Completed tests with a wait of 0-42 days / completed tests; only where duration bands are published | Month, board, test | Higher |
| Implied net inflow | Closing ongoing waits - opening ongoing waits + completed tests | Month or 12 months | Context |
| Waiting months of activity | Latest ongoing waits / average monthly completed tests over the latest three months | Service | Lower; a workload ratio, not an actual patient wait |
| Within-test and mix effects | Symmetric Kitagawa decomposition; see below | Test | Explains change |
| Stable-flow extra tests | CEILING(over 6 weeks / horizon in months), calculated per service | Service, horizon | Planning |
| Pressure extra tests | CEILING(over 6 weeks / horizon + MAX(0, (latest overdue - overdue three months earlier) / 3)) | Service, horizon | Planning |
| Uplift % | Additional monthly tests / average monthly completed tests over the latest three months | Any aggregation | Planning |

## Decomposition

For each test, w is its share of all ongoing waits and r is its overdue share. Index 0 is the previous year and index 1 is the latest month.

- Within-test effect = sum over tests of (w0 + w1) / 2 × (r1 - r0)
- Mix effect = sum over tests of (r0 + r1) / 2 × (w1 - w0)

Both are multiplied by 100 to express percentage points. Their sum equals the change in the national overdue share.

## Proposed review rules

| Rule | Definition |
|---|---|
| First review tranche | Rank services by overdue count, descending. Include each service whose preceding cumulative share is below 50%, so the tranche reaches at least 50%. |
| Second review tranche | Continue until the preceding cumulative share reaches 80%. |
| Red | At least 100 ongoing waits and overdue share of 50% or more |
| Amber | At least 100 ongoing waits and overdue share of at least 25% and below 50% |
| Green | At least 100 ongoing waits and overdue share below 25%; still monitor, because even one overdue wait misses the standard |
| Small service | 1-99 ongoing waits; monitor separately |
| Review case | First-tranche service, Red service, any service with a wait of 365+ days, or a service with at least 100 ongoing waits whose overdue count rose in each of the last three months |
| Peer benchmark | Among services for the same test with at least 100 ongoing waits, the service with the lowest overdue share. This does not measure spare capacity. |

## Aggregation notes

- Waiting-list figures are month-end snapshots. Never sum them across months. Completed tests are monthly flows and can be summed across months.
- Calculate ratios from summed numerators and denominators, not as an average of percentages.
- Missing age distributions remain missing. Totals for those records are retained.
- Completed-test duration bands use different long-wait boundaries from ongoing-wait bands, so the two distributions are not joined band by band.
