-- Raw tables are loaded by scripts/run_pipeline.py.
-- Keep all source rows here so published aggregates can be used as reconciliation controls.

CREATE OR REPLACE TABLE dim_test AS
SELECT * FROM (VALUES
 ('Colonoscopy', 'Endoscopy', 1),
 ('Cystoscopy', 'Endoscopy', 2),
 ('Lower Endoscopy', 'Endoscopy', 3),
 ('Upper Endoscopy', 'Endoscopy', 4),
 ('Barium Studies', 'Imaging', 5),
 ('CT', 'Imaging', 6),
 ('MRI', 'Imaging', 7),
 ('Ultrasound', 'Imaging', 8)
) AS t(test, test_group, test_order);

CREATE OR REPLACE TABLE ref_wait_band AS
SELECT * FROM (VALUES
 ('0-7 days', 0), ('8-14 days', 8), ('15-21 days', 15), ('22-28 days', 22),
 ('29-35 days', 29), ('36-42 days', 36), ('43-49 days', 43), ('50-56 days', 50),
 ('57-63 days', 57), ('64-70 days', 64), ('71-77 days', 71), ('78-84 days', 78),
 ('85-91 days', 85), ('92 days and over', 92), ('92-182 days', 92),
 ('183-273 days', 183), ('274-364 days', 274), ('365 days and over', 365),
 ('Total Number Waiting', NULL)
) AS b(band, start_day);

CREATE OR REPLACE TABLE stg_wait_all AS
SELECT
 w.source, w.month_end, w.geo, w.test_group, w.test,
 COALESCE(SUM(w.n), 0)::BIGINT AS total_waiting,
 COUNT(*) FILTER (WHERE w.n IS NULL) = 0
   AND COUNT(*) FILTER (WHERE w.band = 'Total Number Waiting') = 0 AS age_available,
 CASE WHEN COUNT(*) FILTER (WHERE w.n IS NULL) = 0
       AND COUNT(*) FILTER (WHERE w.band = 'Total Number Waiting') = 0
      THEN SUM(CASE WHEN b.start_day <= 42 THEN w.n ELSE 0 END) END::BIGINT AS within_6_weeks,
 CASE WHEN COUNT(*) FILTER (WHERE w.n IS NULL) = 0
       AND COUNT(*) FILTER (WHERE w.band = 'Total Number Waiting') = 0
      THEN SUM(CASE WHEN b.start_day BETWEEN 29 AND 42 THEN w.n ELSE 0 END) END::BIGINT AS near_breach,
 CASE WHEN COUNT(*) FILTER (WHERE w.n IS NULL) = 0
       AND COUNT(*) FILTER (WHERE w.band = 'Total Number Waiting') = 0
      THEN SUM(CASE WHEN b.start_day >= 43 THEN w.n ELSE 0 END) END::BIGINT AS over_6_weeks,
 CASE WHEN COUNT(*) FILTER (WHERE w.n IS NULL) = 0
       AND COUNT(*) FILTER (WHERE w.band = 'Total Number Waiting') = 0
      THEN SUM(CASE WHEN b.start_day >= 92 THEN w.n ELSE 0 END) END::BIGINT AS over_13_weeks,
 CASE WHEN MAX(w.month_end) >= DATE '2020-09-30'
       AND COUNT(*) FILTER (WHERE w.n IS NULL) = 0
      THEN SUM(CASE WHEN b.start_day >= 365 THEN w.n ELSE 0 END) END::BIGINT AS over_1_year,
 BOOL_OR(CONTAINS(w.qualifier, 'b')) AS series_break
FROM raw_wait w
LEFT JOIN ref_wait_band b USING (band)
GROUP BY ALL;

CREATE OR REPLACE TABLE stg_activity_all AS
SELECT
 source, month_end, geo, test_group, test,
 SUM(n) FILTER (WHERE band = 'Total')::BIGINT AS completed,
 CASE WHEN COUNT(n) FILTER (WHERE band <> 'Total') = 3
      THEN SUM(n) FILTER (WHERE band = '0-42 days') END::BIGINT AS completed_within_6_weeks,
 CASE WHEN COUNT(n) FILTER (WHERE band <> 'Total') = 3
      THEN SUM(n) FILTER (WHERE band <> 'Total' AND band <> '0-42 days') END::BIGINT AS completed_over_6_weeks
FROM raw_activity
GROUP BY ALL;

-- Eight individual tests only: excluding "All Endoscopy" and "All Imaging" prevents double counting.
CREATE OR REPLACE TABLE fact_wait AS
SELECT w.* EXCLUDE (source)
FROM stg_wait_all w JOIN dim_test t USING (test)
WHERE w.source = 'board';

CREATE OR REPLACE TABLE fact_activity AS
SELECT a.* EXCLUDE (source)
FROM stg_activity_all a JOIN dim_test t USING (test)
WHERE a.source = 'board';

CREATE OR REPLACE TABLE analysis_params AS
SELECT MAX(month_end) AS latest,
       (MAX(month_end) - INTERVAL 11 MONTH) AS activity_start_approx,
       last_day((MAX(month_end) - INTERVAL 11 MONTH))::DATE AS current_activity_start,
       last_day((MAX(month_end) - INTERVAL 12 MONTH))::DATE AS previous_year,
       last_day((MAX(month_end) - INTERVAL 23 MONTH))::DATE AS previous_activity_start,
       last_day((MAX(month_end) - INTERVAL 3 MONTH))::DATE AS three_months_before,
       last_day((MAX(month_end) - INTERVAL 1 MONTH))::DATE AS previous_month
FROM fact_wait;

CREATE OR REPLACE TABLE reconciliation AS
WITH wb AS (
 SELECT month_end, test, SUM(total_waiting) AS total_waiting,
        CASE WHEN BOOL_AND(age_available) THEN SUM(over_6_weeks) END AS over_6_weeks
 FROM stg_wait_all WHERE source='board' GROUP BY ALL
), ab AS (
 SELECT month_end, test, SUM(completed) AS completed FROM stg_activity_all WHERE source='board' GROUP BY ALL
), wg AS (
 SELECT 'board-test groups' AS level, source, month_end, geo,
        CASE WHEN test_group='Endoscopy' THEN 'All Endoscopy' ELSE 'All Imaging' END AS test,
        SUM(total_waiting) AS total_waiting,
        CASE WHEN BOOL_AND(age_available) THEN SUM(over_6_weeks) END AS over_6_weeks
 FROM stg_wait_all WHERE test IN (SELECT test FROM dim_test)
 GROUP BY ALL
), ag AS (
 SELECT source, month_end, geo,
        CASE WHEN test_group='Endoscopy' THEN 'All Endoscopy' ELSE 'All Imaging' END AS test,
        SUM(completed) AS completed
 FROM stg_activity_all WHERE test IN (SELECT test FROM dim_test)
 GROUP BY ALL
)
SELECT 'ongoing: boards vs Scotland' AS check_name, 'total' AS measure,
       COALESCE(b.month_end, s.month_end) AS month_end, COALESCE(b.test,s.test) AS test,
       b.total_waiting AS detail_value, s.total_waiting AS control_value
FROM wb b FULL OUTER JOIN (SELECT * FROM stg_wait_all WHERE source='scotland') s USING(month_end,test)
UNION ALL
SELECT 'ongoing age: boards vs Scotland', 'over_6_weeks',
       COALESCE(b.month_end,s.month_end), COALESCE(b.test,s.test), b.over_6_weeks, s.over_6_weeks
FROM wb b FULL OUTER JOIN (SELECT * FROM stg_wait_all WHERE source='scotland') s USING(month_end,test)
UNION ALL
SELECT 'ongoing: tests vs published groups', 'total',
       COALESCE(g.month_end,p.month_end), COALESCE(g.test,p.test), g.total_waiting, p.total_waiting
FROM wg g FULL OUTER JOIN (SELECT * FROM stg_wait_all WHERE test NOT IN (SELECT test FROM dim_test)) p
 ON g.source=p.source AND g.month_end=p.month_end AND g.geo=p.geo AND g.test=p.test
UNION ALL
SELECT 'ongoing age: tests vs published groups', 'over_6_weeks',
       COALESCE(g.month_end,p.month_end), COALESCE(g.test,p.test), g.over_6_weeks, p.over_6_weeks
FROM wg g FULL OUTER JOIN (SELECT * FROM stg_wait_all WHERE test NOT IN (SELECT test FROM dim_test)) p
 ON g.source=p.source AND g.month_end=p.month_end AND g.geo=p.geo AND g.test=p.test
UNION ALL
SELECT 'activity: boards vs Scotland', 'completed',
       COALESCE(b.month_end,s.month_end), COALESCE(b.test,s.test), b.completed, s.completed
FROM ab b FULL OUTER JOIN (SELECT * FROM stg_activity_all WHERE source='scotland') s USING(month_end,test)
UNION ALL
SELECT 'activity: tests vs published groups', 'completed',
       COALESCE(g.month_end,p.month_end), COALESCE(g.test,p.test), g.completed, p.completed
FROM ag g FULL OUTER JOIN (SELECT * FROM stg_activity_all WHERE test NOT IN (SELECT test FROM dim_test)) p
 ON g.source=p.source AND g.month_end=p.month_end AND g.geo=p.geo AND g.test=p.test
UNION ALL
SELECT 'activity: duration bands vs total', 'completed', month_end, test,
       completed_within_6_weeks + completed_over_6_weeks, completed
FROM stg_activity_all
WHERE completed_within_6_weeks IS NOT NULL;

CREATE OR REPLACE TABLE reconciliation_summary AS
SELECT check_name,
       COUNT(*) AS compared_rows,
       COUNT(*) FILTER (WHERE detail_value IS NOT NULL AND control_value IS NOT NULL
                            AND detail_value = control_value) AS matched_rows,
       COUNT(*) FILTER (WHERE detail_value IS NOT NULL AND control_value IS NOT NULL
                            AND detail_value <> control_value) AS mismatched_rows,
       COUNT(*) FILTER (WHERE detail_value IS NULL OR control_value IS NULL) AS unavailable_rows
FROM reconciliation
GROUP BY check_name
ORDER BY check_name;

CREATE OR REPLACE TABLE dq_checks AS
WITH base AS (SELECT COUNT(*) AS n FROM raw_wait),
known AS (SELECT board_code AS geo FROM dim_board UNION SELECT 'S92000003'),
comb AS (
 SELECT 'wait' AS dataset, * FROM raw_wait
 UNION ALL
 SELECT 'activity', * FROM raw_activity
)
SELECT 'duplicate waiting-list keys' AS check_name,
       (SELECT COALESCE(SUM(c-1),0) FROM
         (SELECT COUNT(*) c FROM raw_wait GROUP BY source,month_end,geo,test,band HAVING COUNT(*)>1))::BIGINT AS failing_rows,
       (SELECT n FROM base) AS base_rows, 'fail' AS severity
UNION ALL
SELECT 'duplicate activity keys',
       (SELECT COALESCE(SUM(c-1),0) FROM
         (SELECT COUNT(*) c FROM raw_activity GROUP BY source,month_end,geo,test,band HAVING COUNT(*)>1)),
       (SELECT COUNT(*) FROM raw_activity), 'fail'
UNION ALL
SELECT 'unknown geography', COUNT(*) FILTER (WHERE geo NOT IN (SELECT geo FROM known) OR geo IS NULL), COUNT(*), 'fail' FROM comb
UNION ALL
SELECT 'unknown diagnostic test', COUNT(*) FILTER (WHERE test NOT IN (SELECT test FROM dim_test) AND test NOT IN ('All Endoscopy','All Imaging')), COUNT(*), 'fail' FROM comb
UNION ALL
SELECT 'unknown waiting-time band', COUNT(*) FILTER (WHERE band NOT IN (SELECT band FROM ref_wait_band)), COUNT(*), 'fail' FROM raw_wait
UNION ALL
SELECT 'unknown activity band', COUNT(*) FILTER (WHERE band NOT IN ('0-42 days','43-365 days','> 365 days','Total')), COUNT(*), 'fail' FROM raw_activity
UNION ALL
SELECT 'negative or fractional counts', COUNT(*) FILTER (WHERE n < 0 OR n <> FLOOR(n)), COUNT(*), 'fail' FROM comb
UNION ALL
SELECT 'dates not at month end', COUNT(*) FILTER (WHERE month_end IS NULL OR month_end <> last_day(month_end)), COUNT(*), 'fail' FROM comb
UNION ALL
SELECT 'unexplained missing waiting-list values', COUNT(*) FILTER (WHERE n IS NULL AND NOT CONTAINS(qualifier, ':')), COUNT(*), 'fail' FROM raw_wait
UNION ALL
SELECT 'waiting-list distribution values flagged unavailable', COUNT(*) FILTER (WHERE n IS NULL), COUNT(*), 'warn' FROM raw_wait
UNION ALL
SELECT 'unpublished activity duration values', COUNT(*) FILTER (WHERE n IS NULL), COUNT(*), 'info' FROM raw_activity
UNION ALL
SELECT 'waiting-list rows flagged as a series break', COUNT(*) FILTER (WHERE CONTAINS(qualifier,'b')), COUNT(*), 'warn' FROM raw_wait
UNION ALL
SELECT 'reconciliation mismatches', COUNT(*) FILTER (WHERE detail_value <> control_value), COUNT(*), 'fail' FROM reconciliation
UNION ALL
SELECT 'activity services without a matching waiting-list service',
       COUNT(*) FILTER (WHERE w.test IS NULL), COUNT(*), 'fail'
FROM fact_activity a LEFT JOIN fact_wait w USING(month_end,geo,test);
