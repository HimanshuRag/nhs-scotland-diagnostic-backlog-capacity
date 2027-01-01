-- Monthly snapshots are not additive across months.
CREATE OR REPLACE TABLE kpi_national_month AS
WITH w AS (
 SELECT month_end,
   SUM(total_waiting)::BIGINT AS total_waiting,
   CASE WHEN BOOL_AND(age_available) THEN SUM(within_6_weeks) END::BIGINT AS within_6_weeks,
   CASE WHEN BOOL_AND(age_available) THEN SUM(near_breach) END::BIGINT AS near_breach,
   CASE WHEN BOOL_AND(age_available) THEN SUM(over_6_weeks) END::BIGINT AS over_6_weeks,
   CASE WHEN BOOL_AND(age_available) THEN SUM(over_13_weeks) END::BIGINT AS over_13_weeks,
   CASE WHEN BOOL_AND(over_1_year IS NOT NULL) THEN SUM(over_1_year) END::BIGINT AS over_1_year
 FROM fact_wait GROUP BY month_end
), a AS (
 SELECT month_end, SUM(completed)::BIGINT AS completed,
   CASE WHEN COUNT(completed_within_6_weeks)=COUNT(*) THEN SUM(completed_within_6_weeks) END::BIGINT AS completed_within_6_weeks,
   CASE WHEN COUNT(completed_over_6_weeks)=COUNT(*) THEN SUM(completed_over_6_weeks) END::BIGINT AS completed_over_6_weeks
 FROM fact_activity GROUP BY month_end
)
SELECT w.*,
 100.0*w.over_6_weeks/NULLIF(w.total_waiting,0) AS over_6_weeks_pct,
 100.0*w.within_6_weeks/NULLIF(w.total_waiting,0) AS within_6_weeks_pct,
 a.completed, a.completed_within_6_weeks, a.completed_over_6_weeks,
 100.0*a.completed_within_6_weeks/NULLIF(a.completed_within_6_weeks+a.completed_over_6_weeks,0) AS completed_within_6_weeks_pct,
 LAG(w.total_waiting) OVER (ORDER BY w.month_end)::BIGINT AS opening_waiting,
 w.total_waiting-LAG(w.total_waiting) OVER (ORDER BY w.month_end) AS change_in_waiting,
 CASE WHEN a.completed IS NOT NULL THEN w.total_waiting-LAG(w.total_waiting) OVER (ORDER BY w.month_end)+a.completed END::BIGINT AS implied_net_inflow
FROM w LEFT JOIN a USING(month_end)
ORDER BY month_end;

CREATE OR REPLACE TABLE activity_windows AS
SELECT f.geo, f.test,
 SUM(completed) FILTER (WHERE month_end BETWEEN p.current_activity_start AND p.latest)::BIGINT AS completed_12m,
 SUM(completed) FILTER (WHERE month_end BETWEEN p.previous_activity_start AND p.previous_year)::BIGINT AS completed_prev_12m,
 SUM(completed) FILTER (WHERE month_end > p.three_months_before AND month_end <= p.latest)::BIGINT AS completed_3m,
 SUM(completed_within_6_weeks) FILTER (WHERE month_end BETWEEN p.current_activity_start AND p.latest)::BIGINT AS completed_within_6_weeks_12m,
 SUM(completed_over_6_weeks) FILTER (WHERE month_end BETWEEN p.current_activity_start AND p.latest)::BIGINT AS completed_over_6_weeks_12m
FROM fact_activity f CROSS JOIN analysis_params p
GROUP BY f.geo,f.test;

CREATE OR REPLACE TABLE kpi_service AS
WITH s AS (
 SELECT c.geo, d.board_name, c.test_group, c.test,
   c.total_waiting, c.within_6_weeks, c.near_breach, c.over_6_weeks, c.over_13_weeks, c.over_1_year,
   y.total_waiting AS total_prev_year, y.over_6_weeks AS over_6_weeks_prev_year,
   y.over_1_year AS over_1_year_prev_year,
   m.total_waiting AS total_prev_month, m.over_6_weeks AS over_6_weeks_prev_month,
   q.over_6_weeks AS over_6_weeks_3m_before,
   a.completed_12m, a.completed_prev_12m, a.completed_3m,
   a.completed_within_6_weeks_12m, a.completed_over_6_weeks_12m
 FROM analysis_params p
 JOIN fact_wait c ON c.month_end=p.latest
 JOIN dim_board d ON d.board_code=c.geo
 LEFT JOIN fact_wait y ON y.geo=c.geo AND y.test=c.test AND y.month_end=p.previous_year
 LEFT JOIN fact_wait m ON m.geo=c.geo AND m.test=c.test AND m.month_end=p.previous_month
 LEFT JOIN fact_wait q ON q.geo=c.geo AND q.test=c.test AND q.month_end=p.three_months_before
 LEFT JOIN activity_windows a ON a.geo=c.geo AND a.test=c.test
), r AS (
 SELECT *,
  ROW_NUMBER() OVER (ORDER BY over_6_weeks DESC, geo, test) AS backlog_rank,
  SUM(over_6_weeks) OVER (ORDER BY over_6_weeks DESC, geo, test ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_over_6_weeks,
  SUM(over_6_weeks) OVER () AS all_over_6_weeks
 FROM s
)
SELECT *,
 100.0*over_6_weeks/NULLIF(total_waiting,0) AS over_6_weeks_pct,
 100.0*over_6_weeks/NULLIF(all_over_6_weeks,0) AS share_of_over_6_weeks_pct,
 100.0*cumulative_over_6_weeks/NULLIF(all_over_6_weeks,0) AS cumulative_share_pct,
 over_6_weeks-over_6_weeks_prev_year AS yoy_change_over_6_weeks,
 (over_6_weeks-over_6_weeks_3m_before)/3.0 AS avg_monthly_change_over_6_weeks_3m,
 completed_12m + total_waiting-total_prev_year AS implied_net_inflow_12m,
 total_waiting/NULLIF(completed_3m/3.0,0) AS waiting_months_of_activity,
 CASE WHEN over_6_weeks > 0 AND cumulative_over_6_weeks-over_6_weeks < 0.5*all_over_6_weeks THEN '1 - First review tranche'
      WHEN over_6_weeks > 0 AND cumulative_over_6_weeks-over_6_weeks < 0.8*all_over_6_weeks THEN '2 - Second review tranche'
      WHEN over_6_weeks > 0 THEN '3 - Remaining overdue services'
      ELSE '4 - No overdue waits' END AS review_tranche,
 CASE WHEN total_waiting=0 THEN 'No ongoing waits'
      WHEN total_waiting<100 THEN 'Small service - monitor'
      WHEN 100.0*over_6_weeks/total_waiting >= 50 THEN 'Red'
      WHEN 100.0*over_6_weeks/total_waiting >= 25 THEN 'Amber'
      ELSE 'Green' END AS proposed_status
FROM r ORDER BY backlog_rank;

CREATE OR REPLACE TABLE kpi_by_test AS
SELECT test_group, test,
 SUM(total_waiting)::BIGINT AS total_waiting,
 SUM(within_6_weeks)::BIGINT AS within_6_weeks,
 SUM(near_breach)::BIGINT AS near_breach,
 SUM(over_6_weeks)::BIGINT AS over_6_weeks,
 SUM(over_13_weeks)::BIGINT AS over_13_weeks,
 SUM(over_1_year)::BIGINT AS over_1_year,
 SUM(total_prev_year)::BIGINT AS total_prev_year,
 SUM(over_6_weeks_prev_year)::BIGINT AS over_6_weeks_prev_year,
 SUM(over_1_year_prev_year)::BIGINT AS over_1_year_prev_year,
 SUM(total_prev_month)::BIGINT AS total_prev_month,
 SUM(over_6_weeks_prev_month)::BIGINT AS over_6_weeks_prev_month,
 SUM(completed_12m)::BIGINT AS completed_12m,
 SUM(completed_prev_12m)::BIGINT AS completed_prev_12m,
 SUM(completed_3m)::BIGINT AS completed_3m,
 SUM(completed_within_6_weeks_12m)::BIGINT AS completed_within_6_weeks_12m,
 SUM(completed_over_6_weeks_12m)::BIGINT AS completed_over_6_weeks_12m,
 100.0*SUM(over_6_weeks)/NULLIF(SUM(total_waiting),0) AS over_6_weeks_pct,
 100.0*SUM(over_6_weeks_prev_year)/NULLIF(SUM(total_prev_year),0) AS over_6_weeks_prev_year_pct,
 SUM(completed_12m)+SUM(total_waiting)-SUM(total_prev_year) AS implied_net_inflow_12m
FROM kpi_service GROUP BY test_group,test ORDER BY over_6_weeks DESC,test;

CREATE OR REPLACE TABLE kpi_by_board AS
SELECT geo, board_name,
 SUM(total_waiting)::BIGINT AS total_waiting,
 SUM(near_breach)::BIGINT AS near_breach,
 SUM(over_6_weeks)::BIGINT AS over_6_weeks,
 SUM(over_13_weeks)::BIGINT AS over_13_weeks,
 SUM(over_1_year)::BIGINT AS over_1_year,
 SUM(total_prev_year)::BIGINT AS total_prev_year,
 SUM(over_6_weeks_prev_year)::BIGINT AS over_6_weeks_prev_year,
 SUM(completed_12m)::BIGINT AS completed_12m,
 SUM(completed_prev_12m)::BIGINT AS completed_prev_12m,
 100.0*SUM(over_6_weeks)/NULLIF(SUM(total_waiting),0) AS over_6_weeks_pct,
 100.0*SUM(over_6_weeks_prev_year)/NULLIF(SUM(total_prev_year),0) AS over_6_weeks_prev_year_pct,
 SUM(completed_12m)+SUM(total_waiting)-SUM(total_prev_year) AS implied_net_inflow_12m
FROM kpi_service GROUP BY geo,board_name ORDER BY over_6_weeks DESC,board_name;

CREATE OR REPLACE TABLE kpi_by_group AS
SELECT test_group,
 SUM(total_waiting)::BIGINT AS total_waiting,
 SUM(over_6_weeks)::BIGINT AS over_6_weeks,
 SUM(over_1_year)::BIGINT AS over_1_year,
 SUM(total_prev_year)::BIGINT AS total_prev_year,
 SUM(over_6_weeks_prev_year)::BIGINT AS over_6_weeks_prev_year,
 SUM(completed_12m)::BIGINT AS completed_12m,
 100.0*SUM(over_6_weeks)/NULLIF(SUM(total_waiting),0) AS over_6_weeks_pct,
 100.0*SUM(over_6_weeks_prev_year)/NULLIF(SUM(total_prev_year),0) AS over_6_weeks_prev_year_pct
FROM kpi_service GROUP BY test_group ORDER BY test_group;
