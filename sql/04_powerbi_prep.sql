-- 04_powerbi_prep.sql | Week 4 | Aggregated tables for Power BI

CREATE TABLE agg_daily AS
WITH d AS (
  SELECT (event_time AT TIME ZONE 'UTC')::date AS day,
         SUM(price) AS revenue,
         COUNT(DISTINCT user_session) AS orders,
         COUNT(*) AS items_sold
  FROM fact_purchases
  GROUP BY 1
)
SELECT day, ROUND(revenue::numeric, 2) AS revenue, orders, items_sold,
       ROUND(AVG(revenue) OVER (ORDER BY day ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)::numeric, 2) AS revenue_ma7
FROM d;

CREATE TABLE agg_hourly AS
SELECT EXTRACT(HOUR FROM session_start AT TIME ZONE 'UTC')::int AS hour_utc,
       COUNT(*) FILTER (WHERE viewed = 1) AS view_sessions,
       COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1) AS cart_sessions,
       COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1 AND purchased = 1) AS funnel_purchase_sessions,
       COUNT(*) FILTER (WHERE purchased = 1) AS purchase_sessions
FROM session_funnel
GROUP BY 1;

CREATE TABLE agg_category AS
WITH cs AS (
  SELECT d.main_category, e.user_session,
         MAX((e.event_type = 'view')::int)     AS v,
         MAX((e.event_type = 'cart')::int)     AS c,
         MAX((e.event_type = 'purchase')::int) AS p
  FROM events e
  JOIN dim_product d USING (product_id)
  WHERE e.user_session IS NOT NULL
  GROUP BY d.main_category, e.user_session
), f AS (
  SELECT main_category, SUM(v) AS view_sessions, SUM(c) AS cart_sessions,
         SUM(p) AS purchase_sessions, SUM(c * p) AS carted_and_purchased
  FROM cs
  GROUP BY main_category
), r AS (
  SELECT d.main_category, ROUND(SUM(fp.price)::numeric, 2) AS revenue, COUNT(*) AS items_sold
  FROM fact_purchases fp
  JOIN dim_product d USING (product_id)
  GROUP BY d.main_category
)
SELECT f.main_category, f.view_sessions, f.cart_sessions, f.purchase_sessions,
       f.carted_and_purchased, f.cart_sessions - f.carted_and_purchased AS abandoned,
       r.revenue, r.items_sold
FROM f
LEFT JOIN r USING (main_category);

CREATE TABLE agg_brand_revenue AS
SELECT d.main_category, d.brand,
       ROUND(SUM(f.price)::numeric, 2) AS revenue,
       COUNT(*) AS items_sold
FROM fact_purchases f
JOIN dim_product d USING (product_id)
GROUP BY d.main_category, d.brand;