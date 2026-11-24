-- 03_python_prep.sql | Week 3 | Aggregated tables for Python (RFM, cohort retention)

CREATE TABLE agg_user_rfm AS
SELECT user_id,
       MAX(event_time)::date AS last_purchase,
       COUNT(DISTINCT user_session) AS frequency,
       ROUND(SUM(price)::numeric, 2) AS monetary
FROM fact_purchases
GROUP BY user_id;

CREATE TABLE agg_user_cohort AS
SELECT user_id,
       DATE_TRUNC('week', MIN(event_time AT TIME ZONE 'UTC'))::date AS cohort_week,
       ARRAY_AGG(DISTINCT DATE_TRUNC('week', event_time AT TIME ZONE 'UTC')::date) AS active_weeks
FROM fact_purchases
GROUP BY user_id;