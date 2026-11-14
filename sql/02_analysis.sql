-- 02_analysis.sql | Week 2 | Run in DBeaver on public@ecommerce

-- A1. Product dimension (one row per product)
CREATE TABLE dim_product AS
SELECT product_id,
       COALESCE(MAX(brand), 'unknown')                      AS brand,
       COALESCE(MAX(category_code), 'unknown')              AS category_code,
       COALESCE(split_part(MAX(category_code), '.', 1), 'unknown') AS main_category
FROM events
GROUP BY product_id;
ALTER TABLE dim_product ADD PRIMARY KEY (product_id);

-- A2. Purchases fact table (price > 0 only)
CREATE TABLE fact_purchases AS
SELECT event_time, user_id, user_session, product_id, price
FROM events
WHERE event_type = 'purchase' AND price > 0;
CREATE INDEX idx_fp_user    ON fact_purchases (user_id);
CREATE INDEX idx_fp_product ON fact_purchases (product_id);
ANALYZE fact_purchases;

-- A3. One row per session with funnel flags
CREATE TABLE session_funnel AS
SELECT user_session,
       MIN(event_time)                    AS session_start,
       MAX((event_type = 'view')::int)     AS viewed,
       MAX((event_type = 'cart')::int)     AS carted,
       MAX((event_type = 'purchase')::int) AS purchased
FROM events
WHERE user_session IS NOT NULL
GROUP BY user_session;
ANALYZE session_funnel;

-- Section B: funnel (Q1 to Q3)

-- Q1. Overall funnel (sessions)
SELECT
  COUNT(*) FILTER (WHERE viewed = 1)                               AS view_sessions,
  COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1)                AS cart_sessions,
  COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1 AND purchased = 1) AS purchase_sessions,
  ROUND(100.0 * COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1)
        / NULLIF(COUNT(*) FILTER (WHERE viewed = 1), 0), 2)        AS view_to_cart_pct,
  ROUND(100.0 * COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1 AND purchased = 1)
        / NULLIF(COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1), 0), 2) AS cart_to_purchase_pct,
  ROUND(100.0 * COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1 AND purchased = 1)
        / NULLIF(COUNT(*) FILTER (WHERE viewed = 1), 0), 2)        AS view_to_purchase_pct
FROM session_funnel;
-- Result: 9242653 view sessions, 571907 cart sessions, 291500 purchase sessions
-- view to cart 6.19%, cart to purchase 50.97%, view to purchase 3.15%

-- Q2a. Conversion by main category
-- Result: electronics 8.46% view to purchase, appliances 6.37%, computers 4.78%, unknown 4.57%, apparel 1.90%
-- Note: sessions are counted per stage independently, so purchase_sessions can exceed cart_sessions (apparel: 21 cart, 7233 purchase)
WITH cat_sessions AS (
  SELECT d.main_category, e.user_session,
         MAX((e.event_type = 'view')::int)     AS v,
         MAX((e.event_type = 'cart')::int)     AS c,
         MAX((e.event_type = 'purchase')::int) AS p
  FROM events e
  JOIN dim_product d USING (product_id)
  WHERE e.user_session IS NOT NULL
  GROUP BY d.main_category, e.user_session
)
SELECT main_category,
       SUM(v) AS view_sessions,
       SUM(c) AS cart_sessions,
       SUM(p) AS purchase_sessions,
       ROUND(100.0 * SUM(p) / NULLIF(SUM(v), 0), 2) AS view_to_purchase_pct
FROM cat_sessions
GROUP BY main_category
HAVING SUM(v) > 10000
ORDER BY view_sessions DESC;

-- Q2b. Conversion by brand (top 20 by views)
-- Result: samsung 8.40%, apple 8.15%, xiaomi 5.12%, huawei 5.33%, respect 1.59% (lowest)
WITH brand_sessions AS (
  SELECT d.brand, e.user_session,
         MAX((e.event_type = 'view')::int)     AS v,
         MAX((e.event_type = 'purchase')::int) AS p
  FROM events e
  JOIN dim_product d USING (product_id)
  WHERE e.user_session IS NOT NULL AND d.brand <> 'unknown'
  GROUP BY d.brand, e.user_session
)
SELECT brand, SUM(v) AS view_sessions, SUM(p) AS purchase_sessions,
       ROUND(100.0 * SUM(p) / NULLIF(SUM(v), 0), 2) AS view_to_purchase_pct
FROM brand_sessions
GROUP BY brand
HAVING SUM(v) > 50000
ORDER BY view_sessions DESC
LIMIT 20;

-- Q3. Conversion by hour of day (UTC)
-- Result: peak 8.57% at 09:00 UTC, low 3.56% at 00:00, 4.82% at 18:00
SELECT EXTRACT(HOUR FROM session_start AT TIME ZONE 'UTC')::int AS hour_utc,
       COUNT(*) FILTER (WHERE viewed = 1) AS view_sessions,
       COUNT(*) FILTER (WHERE purchased = 1) AS purchase_sessions,
       ROUND(100.0 * COUNT(*) FILTER (WHERE purchased = 1)
             / NULLIF(COUNT(*) FILTER (WHERE viewed = 1), 0), 2) AS conv_pct
FROM session_funnel
GROUP BY 1
ORDER BY 1;

-- Q3b. Conversion by weekday (UTC)
-- Result: flat across the week, 6.46% (Tue) to 6.98% (Mon)
SELECT TO_CHAR(session_start AT TIME ZONE 'UTC', 'Dy') AS weekday,
       EXTRACT(ISODOW FROM session_start AT TIME ZONE 'UTC')::int AS dow,
       COUNT(*) FILTER (WHERE viewed = 1) AS view_sessions,
       COUNT(*) FILTER (WHERE purchased = 1) AS purchase_sessions,
       ROUND(100.0 * COUNT(*) FILTER (WHERE purchased = 1)
             / NULLIF(COUNT(*) FILTER (WHERE viewed = 1), 0), 2) AS conv_pct
FROM session_funnel
GROUP BY 1, 2
ORDER BY 2;

-- Section C: revenue

-- Q4a. Revenue by main category with share of total
-- Result: electronics 176.5M (76.74%), unknown 22.9M (9.97%), appliances 13.6M (5.91%), computers 11.4M (4.95%)
SELECT d.main_category,
       ROUND(SUM(f.price), 0) AS revenue,
       COUNT(*)               AS items_sold,
       ROUND(100.0 * SUM(f.price) / SUM(SUM(f.price)) OVER (), 2) AS share_pct
FROM fact_purchases f
JOIN dim_product d USING (product_id)
GROUP BY d.main_category
ORDER BY revenue DESC;

-- Q4b. Top 3 brands per category (RANK window)
-- Result: electronics top 3 = apple 109.4M, samsung 43.5M, xiaomi 8.3M
WITH brand_rev AS (
  SELECT d.main_category, d.brand, SUM(f.price) AS revenue
  FROM fact_purchases f
  JOIN dim_product d USING (product_id)
  GROUP BY d.main_category, d.brand
), ranked AS (
  SELECT *, RANK() OVER (PARTITION BY main_category ORDER BY revenue DESC) AS rnk
  FROM brand_rev
)
SELECT main_category, brand, ROUND(revenue, 0) AS revenue, rnk
FROM ranked
WHERE rnk <= 3
ORDER BY main_category, rnk;

-- Q5a. Top 20 products by revenue with cumulative share
-- Result: top product 1005115 (apple smartphone) 12.4M, 5.40% of revenue; top 20 = 34.87%, mostly apple and samsung smartphones
WITH p AS (
  SELECT product_id, SUM(price) AS revenue FROM fact_purchases GROUP BY product_id
), r AS (
  SELECT product_id, revenue,
         ROW_NUMBER() OVER (ORDER BY revenue DESC) AS rn,
         SUM(revenue) OVER (ORDER BY revenue DESC) / SUM(revenue) OVER () AS cum_share,
         COUNT(*) OVER () AS total_products
  FROM p
)
SELECT r.rn, r.product_id, d.brand, d.category_code,
       ROUND(r.revenue, 0) AS revenue, ROUND(100 * r.cum_share, 2) AS cum_share_pct
FROM r
JOIN dim_product d USING (product_id)
WHERE r.rn <= 20
ORDER BY r.rn;

-- Q5b. Pareto: products needed for 80% of revenue
-- Result: 547 of 42241 products (1.29%) make 80% of revenue
WITH p AS (
  SELECT product_id, SUM(price) AS revenue FROM fact_purchases GROUP BY product_id
), r AS (
  SELECT ROW_NUMBER() OVER (ORDER BY revenue DESC) AS rn,
         SUM(revenue) OVER (ORDER BY revenue DESC) / SUM(revenue) OVER () AS cum_share,
         COUNT(*) OVER () AS total_products
  FROM p
)
SELECT MIN(rn) AS products_for_80pct, MAX(total_products) AS total_products,
       ROUND(100.0 * MIN(rn) / MAX(total_products), 2) AS pct_of_products
FROM r
WHERE cum_share >= 0.8;

-- Q6. Average order value (order = purchase session)
-- Result: 629560 orders, AOV 365.27, median 192.58
WITH orders AS (
  SELECT user_session, SUM(price) AS order_value
  FROM fact_purchases
  GROUP BY user_session
)
SELECT COUNT(*) AS orders,
       ROUND(AVG(order_value), 2) AS aov,
       ROUND((percentile_cont(0.5) WITHIN GROUP (ORDER BY order_value))::numeric, 2) AS median_order
FROM orders;
-- Q7. Daily revenue with 7 day moving average
-- Result: Oct total 229.96M. Peak day Oct 16 at 9.75M (26506 orders), lowest day Oct 2 at 6.21M. Revenue jumped from 6.2M to 8.6M on Oct 4 and surged Oct 13 to Oct 17 (8.5M to 9.7M daily). MA7 peaked at 8.71M on Oct 19, bottomed at 6.24M on Oct 3, and ended the month at 6.78M.
WITH daily AS (
  SELECT (event_time AT TIME ZONE 'UTC')::date AS day,
         SUM(price) AS revenue,
         COUNT(DISTINCT user_session) AS orders
  FROM fact_purchases
  GROUP BY 1
)
SELECT day,
       ROUND(revenue, 0) AS revenue,
       orders,
       ROUND(AVG(revenue) OVER (ORDER BY day ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 0) AS revenue_ma7
FROM daily
ORDER BY day;

-- Q8. Repeat vs one time buyers (share of revenue)
-- Order = distinct user_session in fact_purchases
-- Result: repeat buyers (2+ orders) are 32.17% of buyers (111657) but 69.50% of revenue (159.8M). One time buyers are 67.83% (235461) and 30.50% (70.1M). Average revenue per buyer 1431.26 vs 297.92 (4.8x).
WITH buyer AS (
    SELECT user_id,
           COUNT(DISTINCT user_session) AS orders,
           SUM(price) AS revenue
    FROM fact_purchases
    GROUP BY user_id
)
SELECT CASE WHEN orders = 1 THEN 'one_time' ELSE 'repeat' END AS buyer_type,
       COUNT(*) AS buyers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_buyers,
       ROUND(SUM(revenue)::numeric, 2) AS revenue,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 2) AS pct_revenue,
       ROUND(AVG(revenue)::numeric, 2) AS avg_revenue_per_buyer
FROM buyer
GROUP BY 1
ORDER BY 1 DESC;

-- Q9. Cart abandonment by main category
-- Abandoned = cart session in that category with no purchase in the same category
-- Result: electronics has the lowest abandonment at 46.02% (190134 of 413154 cart sessions). Others: appliances 54.49%, computers 55.98%, construction 57.09%, unknown 59.99%, furniture 60.70%, kids 62.90% (highest). Note: a session can cart in several categories, so category cart sessions sum above the 571907 overall.
WITH cat_sessions AS (
  SELECT d.main_category, e.user_session,
         MAX((e.event_type = 'cart')::int)     AS c,
         MAX((e.event_type = 'purchase')::int) AS p
  FROM events e
  JOIN dim_product d USING (product_id)
  WHERE e.user_session IS NOT NULL
  GROUP BY d.main_category, e.user_session
)
SELECT main_category,
       SUM(c) AS cart_sessions,
       SUM(c * p) AS carted_and_purchased,
       SUM(c) - SUM(c * p) AS abandoned,
       ROUND(100.0 * (SUM(c) - SUM(c * p)) / NULLIF(SUM(c), 0), 2) AS abandonment_pct
FROM cat_sessions
GROUP BY main_category
HAVING SUM(c) > 1000
ORDER BY cart_sessions DESC;