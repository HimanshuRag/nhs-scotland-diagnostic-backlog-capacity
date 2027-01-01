-- Arithmetic planning scenarios, not forecasts or clinical scheduling rules.
-- stable_flow: every month, baseline activity handles the balance of new arrivals and other removals;
-- additional tests reduce only the current overdue stock.
-- pressure: if overdue waits rose over the last three months, add that average monthly increase
-- to the stable-flow requirement. A falling trend does not reduce the requirement.
CREATE OR REPLACE TABLE capacity_scenarios AS
WITH h AS (SELECT * FROM (VALUES (3),(6),(12)) AS t(horizon_months)),
base AS (
 SELECT s.geo,s.board_name,s.test_group,s.test,s.backlog_rank,s.review_tranche,
        s.over_6_weeks,s.over_1_year,s.avg_monthly_change_over_6_weeks_3m,
        s.completed_3m/3.0 AS baseline_monthly_activity,h.horizon_months
 FROM kpi_service s CROSS JOIN h
), calc AS (
 SELECT *,
   CEIL(over_6_weeks::DOUBLE/horizon_months)::BIGINT AS stable_extra_per_month,
   CEIL(over_6_weeks::DOUBLE/horizon_months + GREATEST(avg_monthly_change_over_6_weeks_3m,0))::BIGINT AS pressure_extra_per_month
 FROM base
)
SELECT *,
 100.0*stable_extra_per_month/NULLIF(baseline_monthly_activity,0) AS stable_uplift_pct,
 100.0*pressure_extra_per_month/NULLIF(baseline_monthly_activity,0) AS pressure_uplift_pct
FROM calc ORDER BY horizon_months,backlog_rank;

CREATE OR REPLACE TABLE capacity_scenario_summary AS
SELECT horizon_months,
 SUM(over_6_weeks)::BIGINT AS over_6_weeks,
 SUM(stable_extra_per_month)::BIGINT AS stable_extra_per_month,
 SUM(pressure_extra_per_month)::BIGINT AS pressure_extra_per_month,
 SUM(baseline_monthly_activity) AS baseline_monthly_activity,
 100.0*SUM(stable_extra_per_month)/NULLIF(SUM(baseline_monthly_activity),0) AS stable_uplift_pct,
 100.0*SUM(pressure_extra_per_month)/NULLIF(SUM(baseline_monthly_activity),0) AS pressure_uplift_pct,
 COUNT(*) FILTER (WHERE avg_monthly_change_over_6_weeks_3m>0) AS deteriorating_services
FROM capacity_scenarios GROUP BY horizon_months ORDER BY horizon_months;

CREATE OR REPLACE TABLE capacity_by_test AS
SELECT test_group,test,
 SUM(over_6_weeks)::BIGINT AS over_6_weeks,
 SUM(stable_extra_per_month)::BIGINT AS stable_extra_per_month,
 SUM(pressure_extra_per_month)::BIGINT AS pressure_extra_per_month,
 SUM(baseline_monthly_activity) AS baseline_monthly_activity,
 100.0*SUM(stable_extra_per_month)/NULLIF(SUM(baseline_monthly_activity),0) AS stable_uplift_pct,
 100.0*SUM(pressure_extra_per_month)/NULLIF(SUM(baseline_monthly_activity),0) AS pressure_uplift_pct
FROM capacity_scenarios WHERE horizon_months=6
GROUP BY test_group,test ORDER BY over_6_weeks DESC,test;

CREATE OR REPLACE TABLE review_tranches AS
SELECT s.review_tranche, COUNT(*) AS services,
 SUM(s.over_6_weeks)::BIGINT AS over_6_weeks,
 100.0*SUM(s.over_6_weeks)/(SELECT SUM(over_6_weeks) FROM kpi_service) AS share_of_over_6_weeks_pct,
 SUM(s.over_1_year)::BIGINT AS over_1_year,
 SUM(c.stable_extra_per_month)::BIGINT AS stable_extra_per_month_6m,
 SUM(c.pressure_extra_per_month)::BIGINT AS pressure_extra_per_month_6m
FROM kpi_service s JOIN capacity_scenarios c
 ON s.geo=c.geo AND s.test=c.test AND c.horizon_months=6
GROUP BY s.review_tranche ORDER BY s.review_tranche;

-- Peer comparison for the same test. A lower overdue share is not evidence of spare capacity.
CREATE OR REPLACE TABLE peer_benchmarks AS
WITH eligible AS (
 SELECT * FROM kpi_service WHERE total_waiting>=100
), bench AS (
 SELECT *, ROW_NUMBER() OVER (PARTITION BY test ORDER BY over_6_weeks_pct,geo) AS peer_rank
 FROM eligible
)
SELECT b.test, b.board_name AS benchmark_board, b.total_waiting AS benchmark_total_waiting,
 b.over_6_weeks_pct AS benchmark_over_6_weeks_pct,
 (SELECT COUNT(*) FROM eligible e WHERE e.test=b.test) AS eligible_boards,
 (SELECT MEDIAN(e.over_6_weeks_pct) FROM eligible e WHERE e.test=b.test) AS median_board_over_6_weeks_pct
FROM bench b WHERE peer_rank=1 ORDER BY b.test;

-- Proposed exception cases. Long waits are separate because a small service can still hold them.
CREATE OR REPLACE TABLE proposed_review_cases AS
WITH recent AS (
 SELECT f.geo,f.test,f.month_end,f.over_6_weeks,
        f.over_6_weeks-LAG(f.over_6_weeks) OVER (PARTITION BY f.geo,f.test ORDER BY f.month_end) AS delta
 FROM fact_wait f
), persistence AS (
 SELECT r.geo,r.test, COUNT(*) FILTER (WHERE r.delta>0) AS rising_months_last_3
 FROM recent r CROSS JOIN analysis_params p
 WHERE r.month_end>p.three_months_before AND r.month_end<=p.latest
 GROUP BY r.geo,r.test
)
SELECT s.backlog_rank,s.geo,s.board_name,s.test_group,s.test,s.total_waiting,s.over_6_weeks,
 s.over_6_weeks_pct,s.over_13_weeks,s.over_1_year,s.near_breach,s.proposed_status,s.review_tranche,
 p.rising_months_last_3,
 s.over_1_year>0 AS long_wait_validation,
 c.stable_extra_per_month AS stable_extra_per_month_6m,
 c.pressure_extra_per_month AS pressure_extra_per_month_6m,
 b.benchmark_board,b.benchmark_over_6_weeks_pct
FROM kpi_service s
JOIN persistence p USING(geo,test)
JOIN capacity_scenarios c ON c.geo=s.geo AND c.test=s.test AND c.horizon_months=6
LEFT JOIN peer_benchmarks b ON b.test=s.test
WHERE s.over_1_year>0 OR s.proposed_status='Red' OR s.review_tranche='1 - First review tranche'
   OR (p.rising_months_last_3=3 AND s.total_waiting>=100)
ORDER BY s.backlog_rank;
