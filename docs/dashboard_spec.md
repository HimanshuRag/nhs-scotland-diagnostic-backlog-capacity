# Power BI / Tableau dashboard specification

Proposed dashboard for the monthly diagnostic capacity review. This repository provides the specification and extracts, not a packaged PBIX or Tableau workbook.

## Data model

| Table | Grain | Key |
|---|---|---|
| [bi_fact_board_test_month.csv](../outputs/bi/bi_fact_board_test_month.csv) | Month-end × treating provider × diagnostic test | month_end, board_code, test |
| [bi_dim_board.csv](../outputs/bi/bi_dim_board.csv) | Treating provider | board_code |
| [bi_dim_test.csv](../outputs/bi/bi_dim_test.csv) | Diagnostic test | test |
| [bi_dim_month.csv](../outputs/bi/bi_dim_month.csv) | Month-end | month_end |
| [bi_service_latest.csv](../outputs/bi/bi_service_latest.csv) | Latest month × provider × test | geo, test |

Create one-to-many, single-direction relationships from each dimension to the fact table. For the latest-service table, either keep it as a separate table or relate it to the same board and test dimensions. Load capacity scenarios from [../outputs/tables/capacity_scenarios.csv](../outputs/tables/capacity_scenarios.csv) and use horizon_months as a separate slicer. Do not join capacity scenarios directly into the monthly fact table, because multiple horizons would multiply rows.

Set data types: month_end as Date; board codes as Text; counts as Whole Number; ratios as Decimal Number. Preserve blank values.

## Measures (DAX)

```DAX
Latest Selected Month =
MAX ( bi_fact_board_test_month[month_end] )

Selected Month Count =
DISTINCTCOUNT ( bi_fact_board_test_month[month_end] )
```

For snapshot cards, require exactly one selected month. On a trend chart, each point already has one month.

```DAX
Ongoing Waits =
IF (
    [Selected Month Count] = 1,
    SUM ( bi_fact_board_test_month[total_waiting] )
)

Over 6 Weeks =
VAR MissingAges =
    CALCULATE (
        COUNTROWS ( bi_fact_board_test_month ),
        bi_fact_board_test_month[age_available] = FALSE ()
    )
RETURN
    IF (
        [Selected Month Count] = 1 && COALESCE ( MissingAges, 0 ) = 0,
        SUM ( bi_fact_board_test_month[over_6_weeks] )
    )

Over 6 Weeks % = DIVIDE ( [Over 6 Weeks], [Ongoing Waits] )

Completed Tests = SUM ( bi_fact_board_test_month[completed] )

Completed Within 6 Weeks % =
DIVIDE (
    SUM ( bi_fact_board_test_month[completed_within_6_weeks] ),
    SUM ( bi_fact_board_test_month[completed_within_6_weeks] )
        + SUM ( bi_fact_board_test_month[completed_over_6_weeks] )
)
```

Add a card message, "Select one month", when more than one month is selected. The denominator for completed within six weeks counts only records with published duration bands.

Tableau equivalent: create calculated fields with SUM([over_6_weeks]) / SUM([total_waiting]); hide the result if any selected record has age_available = false. Use a month parameter defaulting to the latest month.

## Pages

| Page | Content | Interaction |
|---|---|---|
| 1. Executive overview | Cards: ongoing waits, over 6 weeks, overdue %, near breach, 365+ days, completed tests. Line chart of total and overdue waits. | Slicers: single month (default latest), board, test group, test. Trend chart shows history up to the selected month. |
| 2. Board and test detail | Matrix of board × test showing overdue count and overdue %; bar chart by board; comparison with the same month last year. | Drill through to service; display counts as well as percentages. |
| 3. Activity and flow | Completed tests and implied net inflow by month; change in waiting list. Activity starts April 2024. | Tooltip defining implied net inflow as a derived measure. |
| 4. Capacity planning | Table of services ranked by overdue count; stable-flow and pressure extra tests; cumulative share. | Horizon slicer: 3, 6 or 12 months, default 6. Show scenario assumptions on the page. |
| 5. Review cases and data quality | Review cases, long-wait flags, status, reconciliation results and release date. | Filter by long-wait validation, status and review tranche. |

## Design and access

- Use blue for total waits, dark red for overdue waits and orange for near-breach waits. Always pair status colours with text labels.
- Add a footer: "Source: Public Health Scotland, Open Government Licence v3.0. Counts are waits, not unique patients."
- Refresh after the monthly PHS release, only after the pipeline passes critical checks.
- The published data are public and aggregated. If workflow case records are added later, apply row-level security so each board manager sees only their provider's internal case notes.
- Accessibility: set alt text for charts, use a readable table header, and keep all filters keyboard accessible.
