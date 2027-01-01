-- Symmetric Kitagawa decomposition of the year-on-year change in the overdue share.
-- within_test: change in each test's rate, weighted by average mix.
-- mix: change in each test's share of the waiting list, weighted by average rate.
CREATE OR REPLACE TABLE rate_decomposition AS
WITH totals AS (
 SELECT SUM(total_waiting)::DOUBLE AS t1, SUM(total_prev_year)::DOUBLE AS t0 FROM kpi_by_test
), parts AS (
 SELECT k.test_group,k.test,
   k.total_prev_year/t.t0 AS w0, k.total_waiting/t.t1 AS w1,
   k.over_6_weeks_prev_year/NULLIF(k.total_prev_year,0)::DOUBLE AS r0,
   k.over_6_weeks/NULLIF(k.total_waiting,0)::DOUBLE AS r1
 FROM kpi_by_test k CROSS JOIN totals t
)
SELECT *,
 100.0*w0 AS previous_share_pct,
 100.0*w1 AS current_share_pct,
 100.0*(w0+w1)/2.0*(r1-r0) AS within_test_pp,
 100.0*(r0+r1)/2.0*(w1-w0) AS mix_pp,
 100.0*(w1*r1-w0*r0) AS total_change_pp
FROM parts ORDER BY test;
