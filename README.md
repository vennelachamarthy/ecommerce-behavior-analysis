# E-commerce Behavior Analysis

End to end analysis of 42.4M shopper events from a multi category online store (REES46, October 2019). PostgreSQL for the analysis, Python for customer segmentation and cohorts, Power BI for the dashboard.

**Stack:** PostgreSQL, SQL (CTEs, window functions), Python (pandas, matplotlib), Power BI (DAX), Git

**Data:** [eCommerce behavior data from multi category store](https://www.kaggle.com/datasets/mkechinov/ecommerce-behavior-data-from-multi-category-store), file `2019-Oct.csv` (42,448,764 events: view, cart, purchase).

## Dashboard

![Overview](docs/dashboard_overview.png)
![Funnel](docs/dashboard_funnel.png)
![Customers](docs/dashboard_customers.png)

Full PDF: [docs/dashboard.pdf](docs/dashboard.pdf)

## Key findings

| Area | Finding |
|---|---|
| Revenue | 229.96M from 629,560 orders. Average order value 365.27, median 192.58 |
| Funnel | 9.24M viewing sessions, 6.19% add to cart, 50.97% of cart sessions purchase, 3.15% overall |
| Category | Electronics is 76.74% of revenue. Apple (109.4M) and Samsung (43.5M) lead electronics |
| Concentration | 547 of 42,241 products (1.29%) make 80% of revenue |
| Timing | Conversion peaks at 8.57% at 09:00 UTC and drops to 3.56% at 00:00. Weekdays are flat at about 6.5% to 7% |
| Repeat buyers | 32.17% of buyers place 2 or more orders and bring 69.50% of revenue (1,431 vs 298 per buyer) |
| Cart abandonment | Lowest in electronics (46.02%), highest in kids (62.90%) |
| Segments (RFM) | Champions are 10.15% of customers and 40.70% of revenue |
| Retention | Week 1 repeat purchase rate falls from 20.33% (Sep 30 cohort) to 7.52% (Oct 21 cohort) |

![RFM segments](docs/rfm_segments.png)
![Cohort retention](docs/cohort_retention.png)

## Metric definitions

- **Funnel conversion (3.15%):** sessions that viewed, carted and purchased, divided by viewing sessions.
- **Session conversion (6.81%, used in the dashboard):** sessions with any purchase, divided by viewing sessions.
- **Order:** one purchase session. Revenue counts purchase events with price above 0.
- **Cart abandonment:** cart sessions in a category with no purchase in that category, shown for categories with more than 1,000 cart sessions.
- **RFM:** recency in days from the last purchase, frequency as orders, monetary as total spend, scored 1 to 5.
- **Cohort:** users grouped by the week of their first purchase in October. Retention means a repeat purchase in a later week.

## Project structure

```
data/        aggregated CSVs for Python and Power BI (not in the repo)
sql/         01_setup, 02_analysis, 03_python_prep, 04_powerbi_prep
notebooks/   03_rfm_cohort.py
powerbi/     ecommerce_dashboard.pbix
docs/        business questions, data quality notes, charts, dashboard PDF
```

## How to reproduce

1. Download `2019-Oct.csv` and load it into a PostgreSQL database named `ecommerce`, table `events`.
2. Run `sql/01_setup.sql`, then `sql/02_analysis.sql`, `sql/03_python_prep.sql` and `sql/04_powerbi_prep.sql`.
3. Export the aggregated tables (`agg_*`) to `data/` with `\copy ... CSV HEADER`.
4. Run `python notebooks/03_rfm_cohort.py` for RFM and cohort retention.
5. Open `powerbi/ecommerce_dashboard.pbix`, point the 6 CSV sources to your `data/` folder, and refresh.

## Notes and limitations

- Only October 2019 is covered, so users who bought earlier appear as new, and the last cohort week is partial.
- About 31.8% of events have no category and 14.4% have no brand. They are grouped as `unknown`.
- Views and carts with price of 0 or below were excluded from revenue. Details are in `docs/data_quality.md`.
- Sessions are counted per stage and per category, so category cart sessions add up to more than the overall total, and some categories (apparel) show more purchase than cart sessions.
- Power BI order total can differ from SQL by a few orders where a session spans midnight.