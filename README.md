# NHS Scotland Diagnostic Backlog and Capacity Planning

Business analyst case study on NHS Scotland diagnostic waiting lists: where waits beyond the six-week standard are concentrated, whether completed tests kept pace with implied inflow, and how to plan additional diagnostic capacity by health board and test.

**Author:** Himanshu Raghav ([GitHub: HimanshuRag](https://github.com/HimanshuRag)) · Business Analyst & Operations

## Data source and scope

- **Dataset:** [Diagnostic Waiting Times](https://www.opendata.nhs.scot/dataset/diagnostic-waiting-times), Public Health Scotland (PHS), NHS Scotland Open Data. Release published 8 December 2026.
- **Scope:** 92 monthly waiting-list snapshots, 31 March 2019 to 31 October 2026; 15 treating providers (14 territorial health boards and The Golden Jubilee National Hospital); eight key diagnostic tests. Monthly completed-test activity covers April 2024 to October 2026.
- **Volume:** 241,620 waiting-list rows and 19,840 activity rows across board and national files. The analysis fact table contains 11,040 board-test-month records.
- **Licence:** [Open Government Licence v3.0](https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/). See [data attribution](data/reference/ATTRIBUTION.md).
- **Real data, nothing synthetic.** Historical figures are published aggregate statistics. Capacity scenarios are arithmetic illustrations based on those figures. Workflows, thresholds and targets proposed below are not actual NHS policies.
- **Download:** `python scripts/download_data.py` downloads the pinned files and checks SHA-256 checksums and row counts against the [source manifest](data/reference/source_manifest.json).

## Business problem

A regional diagnostic planning team needs to decide where to fund extra sessions across endoscopy and radiology. Looking only at the total waiting list hides how long patients have waited. Looking only at percentages can put a small service ahead of a large one. Completed tests show how much work a service delivers, but without inflow they do not show whether the queue is shrinking or growing.

The questions for this analysis:

1. How has the backlog changed, and how many waits exceed six weeks at the latest month-end?
2. Which diagnostic tests and treating boards account for most overdue waits and waits of a year or more?
3. Did completed activity keep pace with implied net inflow over the last twelve months?
4. How many additional tests per month would an illustrative clearance plan require, and how should a monthly review process work?

## Key findings

| Measure | Result |
|---|---:|
| Ongoing waits, 31 October 2026 | 111,036 |
| Ongoing waits over 6 weeks | 33,228 (29.93%) |
| Change in overdue waits since 31 October 2025 | -48.34% |
| Change in overdue waits since 30 September 2026 | +2,466 |
| Ongoing waits of 365 days or more | 615 |
| Completed tests, November 2025-October 2026 | 973,241 |
| Illustrative additional tests per month, 6-month stable-flow scenario | 5,587 |

1. **The annual improvement reversed slightly in the latest month.** At 31 October 2026, 33,228 of 111,036 ongoing waits (29.93%) were over six weeks. The remaining 77,808 were within six weeks. A year earlier it was 64,315 (45.92%). Compared with September 2026, however, overdue waits rose by 2,466, from 30,762, even though the total waiting list fell.
2. **Ultrasound accounts for almost half of overdue waits.** Ultrasound had 15,756 overdue waits (47.42% of the national total), followed by upper endoscopy (5,513) and MRI (4,809). Endoscopy had a higher overdue share than imaging: 45.20% against 25.70%.
3. **All waits of a year or more were for endoscopy.** The 615 waits of 365 days or more were spread across 15 board-test services. Upper endoscopy and cystoscopy together accounted for 569 of them.
4. **A small number of services holds half the overdue backlog.** The 6 largest board-test services held 16,843 overdue waits (50.69%). NHS Greater Glasgow and Clyde, NHS Lanarkshire and NHS Tayside together held 21,353 (64.26%).

## National trend and flow

![National backlog trend](outputs/charts/01_national_backlog_trend.svg)

| Month end | Ongoing waits | Over 6 weeks | Over 6 weeks % | 365 days or more |
|---|---:|---:|---:|---:|
| March 2019 | 89,431 | 14,330 | 16.02% | Not separately reported |
| August 2022 (peak overdue) | 160,036 | 86,462 | 54.03% | 5,845 |
| October 2025 | 140,074 | 64,315 | 45.92% | 3,165 |
| September 2026 | 112,103 | 30,762 | 27.44% | 689 |
| October 2026 | 111,036 | 33,228 | 29.93% | 615 |

Between November 2025 and October 2026, services completed **973,241** tests, 7.91% more than the 901,862 completed in the previous twelve months. Implied net inflow over the latest twelve months was **944,203**. The difference equals the fall in the waiting list: 140,074 - 111,036 = 29,038. Of the tests completed in the latest twelve months, 693,914 (71.30%) were completed within six weeks.

![Activity and inflow](outputs/charts/05_activity_and_inflow.svg)

A symmetric decomposition splits the **-15.99 percentage-point** change in the overdue share between October 2025 and October 2026 into **-15.79** points from changes within diagnostic tests and **-0.20** points from changes in the mix of tests on the waiting list. The improvement therefore came almost entirely from lower overdue shares within individual tests ([decomposition table](outputs/tables/rate_decomposition.csv)).

## Tests and treating boards

![Overdue waits by test](outputs/charts/02_overdue_by_test.svg)

| Test | Ongoing waits | Over 6 weeks | Over 6 weeks % | Over 6 weeks, Oct 2025 | 365+ days |
|---|---:|---:|---:|---:|---:|
| Ultrasound | 44,426 | 15,756 | 35.47% | 22,914 | 0 |
| Upper Endoscopy | 10,893 | 5,513 | 50.61% | 7,335 | 257 |
| MRI | 24,123 | 4,809 | 19.94% | 19,382 | 0 |
| Colonoscopy | 6,993 | 2,306 | 32.98% | 3,807 | 29 |
| Cystoscopy | 4,049 | 2,008 | 49.59% | 3,790 | 312 |
| CT | 17,998 | 1,708 | 9.49% | 4,817 | 0 |
| Lower Endoscopy | 2,127 | 1,050 | 49.37% | 2,214 | 17 |
| Barium Studies | 427 | 78 | 18.27% | 56 | 0 |

The national improvement was not universal: **44 of 120** board-test services had more overdue waits in October 2026 than in October 2025. NHS Tayside ultrasound, for example, went from 727 to 2,591.

![Overdue waits by board](outputs/charts/03_overdue_by_board.svg)

| Treating provider | Ongoing waits | Over 6 weeks | Over 6 weeks % | 365+ days |
|---|---:|---:|---:|---:|
| NHS Greater Glasgow and Clyde | 30,644 | 10,207 | 33.31% | 278 |
| NHS Lanarkshire | 13,976 | 5,727 | 40.98% | 0 |
| NHS Tayside | 13,179 | 5,419 | 41.12% | 208 |
| NHS Grampian | 10,717 | 3,365 | 31.40% | 43 |
| NHS Lothian | 14,110 | 2,682 | 19.01% | 31 |

![Concentration by service](outputs/charts/04_service_concentration.svg)

## Illustrative capacity scenarios

![Capacity scenarios](outputs/charts/06_capacity_scenarios.svg)

| Clearance horizon | Stable-flow extra tests / month | Uplift on baseline activity | Pressure extra tests / month | Uplift on baseline activity |
|---|---:|---:|---:|---:|
| 3 months | 11,116 | 14.02% | 12,615 | 15.91% |
| 6 months | 5,587 | 7.04% | 7,083 | 8.93% |
| 12 months | 2,826 | 3.56% | 4,322 | 5.45% |

- **Stable flow:** baseline activity continues to offset new demand and other removals; additional monthly tests clear the existing overdue stock over the chosen horizon.
- **Pressure:** adds the average monthly increase in overdue waits between July and October 2026 for each service where that count increased. Services with a decline receive no credit for that decline.
- Baseline activity is the average number of completed tests from August to October 2026: 79,312 per month. Each service is rounded up to a whole test before summing.

Over six months, ultrasound would need 2,634 additional tests per month in the stable-flow scenario (9.25% uplift). Upper endoscopy would need 925, a larger relative uplift of 20.30%. Capacity cannot be freely moved between test types because the equipment and clinical skills differ.

## Recommendations

1. **Open the monthly capacity review with the six largest services.** Together they hold 50.69% of overdue waits. Start with ultrasound at NHS Greater Glasgow and Clyde (5,918 overdue), NHS Lanarkshire (3,688) and NHS Tayside (2,591).
2. **Run a separate clinical validation queue for long endoscopy waits.** Review all 615 waits of 365 days or more with the responsible clinical team, including those in small services that would not appear in a volume-ranked list. The largest groups are NHS Greater Glasgow and Clyde cystoscopy (245) and NHS Tayside upper endoscopy (203).
3. **Review NHS Lothian ultrasound scheduling as a same-test peer example.** It had an overdue share of 4.46% across 3,883 ultrasound waits, compared with 35.47% nationally. Use this to identify practices worth sharing; confirm actual spare capacity before proposing mutual aid.
4. **Plan additional sessions for waits approaching six weeks.** 15,756 waits were already 29-42 days old at the end of October 2026. Track this group each month alongside the overdue count.
5. **Pilot the six-month plan in selected services and reassess monthly.** Use the stable-flow and pressure figures as a planning range, require local confirmation of workforce and cost, and evaluate the pilot as described in the [process and automation document](docs/process_map_automation.md).

## Method

1. Download and verify seven files: four data files and three lookup files.
2. In DuckDB, aggregate waiting-time bands and retain unavailable age distributions as missing rather than zero.
3. Reconcile board totals to Scotland totals, individual tests to published endoscopy and imaging groups, and activity duration bands to activity totals.
4. Use only the eight individual tests for KPIs, excluding the two published group totals.
5. Calculate backlog, flow, year-on-year decomposition and capacity scenarios; export charts and star-schema CSVs.

## Data-quality audit

| Check | Count | Base rows | Severity |
|---|---:|---:|---:|
| duplicate waiting-list keys | 0 | 241,620 | fail |
| duplicate activity keys | 0 | 19,840 | fail |
| unknown geography | 0 | 261,460 | fail |
| unknown diagnostic test | 0 | 261,460 | fail |
| unknown waiting-time band | 0 | 241,620 | fail |
| unknown activity band | 0 | 19,840 | fail |
| negative or fractional counts | 0 | 261,460 | fail |
| dates not at month end | 0 | 261,460 | fail |
| unexplained missing waiting-list values | 0 | 241,620 | fail |
| waiting-list distribution values flagged unavailable | 280 | 241,620 | warn |
| unpublished activity duration values | 5,760 | 19,840 | info |
| waiting-list rows flagged as a series break | 1,343 | 241,620 | warn |
| reconciliation mismatches | 0 | 12,070 | fail |
| activity services without a matching waiting-list service | 0 | 3,720 | fail |

- In March and April 2020, NHS Greater Glasgow and Clyde reported imaging totals without age bands. Those totals are included; national age measures are left unavailable for those months.
- Activity duration bands are not published before April 2025. Activity totals are available and used for the full activity period.
- Warning counts refer to raw rows across board and national files. See the [reconciliation summary](outputs/tables/reconciliation_summary.csv).

## Business analysis and dashboard documents

- [KPI definitions](docs/kpi_definitions.md)
- [BRD, user stories and UAT](docs/brd_user_stories_uat.md)
- [Process map and Power Automate specification](docs/process_map_automation.md) · [BPMN file](docs/to_be_diagnostic_review.bpmn)
- [Power BI / Tableau dashboard specification](docs/dashboard_spec.md)

## How to reproduce

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python scripts/download_data.py      # download and verify the pinned PHS release
python scripts/run_pipeline.py       # run sql/01-04 in DuckDB, write outputs/
pytest -q                            # independent pandas checks and documentation checks
```

Run commands from the repository root. To verify files already downloaded, use `python scripts/download_data.py --verify`. Power BI and Tableau users can load `outputs/bi/*.csv` directly.

## Repository structure

```text
data/reference/     Source manifest and attribution
scripts/            Download and analysis pipeline
sql/                Staging and data quality, backlog KPIs, decomposition, capacity scenarios
docs/               KPI definitions, requirements, process map, BPMN and dashboard specification
outputs/tables/     Generated analysis tables
outputs/charts/     SVG charts
outputs/bi/         Star-schema extracts for Power BI or Tableau
tests/              Independent recomputation and documentation checks
```

## Limitations

- **Waits are not unique patients.** One patient may be waiting for more than one diagnostic test. Only the eight key tests are included; non-key tests are excluded.
- **Implied net inflow is derived.** It equals closing waits minus opening waits plus completed tests. It nets referrals against cancellations, administrative removals and corrections, and is not a published referral count.
- **No clinical priority, cost or workforce data.** The review ranking is administrative. Clinical urgency must determine which individual patients are seen first.
- **Scenarios are simplified.** They assume each additional test removes one overdue wait and that baseline activity continues to handle other flows. They do not predict future demand or estimate cost.
- **Recording changes.** PHS flags breaks in the time series. NHS Ayrshire and Arran implemented revised waiting-time calculations for endoscopy in October 2025; PHS estimated that this affected around 5.6% of that board's endoscopy wait lengths.
- **Location.** Data are reported by health board of treatment, not by the patient's board of residence.

Code licence: [MIT](LICENSE). Data remains under the Open Government Licence.
