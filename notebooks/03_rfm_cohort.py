import pandas as pd

D = r"C:\Projects\ecommerce-analysis\data"
rfm = pd.read_csv(f"{D}\\agg_user_rfm.csv", parse_dates=["last_purchase"])
cohort = pd.read_csv(f"{D}\\agg_user_cohort.csv", parse_dates=["cohort_week"])

print(rfm.shape, cohort.shape)
print("nulls:", rfm.isna().sum().sum(), cohort.isna().sum().sum())
print("dup users:", rfm.duplicated("user_id").sum(), cohort.duplicated("user_id").sum())
print(rfm.describe())

import numpy as np

# RFM
snap = rfm["last_purchase"].max() + pd.Timedelta(days=1)
rfm["recency"] = (snap - rfm["last_purchase"]).dt.days
rfm["R"] = pd.cut(rfm["recency"], [0, 7, 14, 21, 28, np.inf], labels=[5, 4, 3, 2, 1]).astype(int)
rfm["F"] = pd.cut(rfm["frequency"], [0, 1, 2, 3, 5, np.inf], labels=[1, 2, 3, 4, 5]).astype(int)
rfm["M"] = pd.qcut(rfm["monetary"].rank(method="first"), 5, labels=[1, 2, 3, 4, 5]).astype(int)

rfm["segment"] = np.select(
    [
        (rfm.R >= 4) & (rfm.F >= 3),
        rfm.F >= 3,
        (rfm.R <= 2) & (rfm.F == 2),
        rfm.R >= 4,
    ],
    ["Champions", "Loyal", "At risk", "Recent buyers"],
    default="Lapsed or low value",
)

seg = (rfm.groupby("segment")
       .agg(customers=("user_id", "count"), revenue=("monetary", "sum"))
       .assign(pct_customers=lambda d: (100 * d.customers / d.customers.sum()).round(2),
               pct_revenue=lambda d: (100 * d.revenue / d.revenue.sum()).round(2))
       .sort_values("revenue", ascending=False))
print(seg)

# Cohort retention (weekly, by first purchase week; k = weeks since first purchase)
cohort["active_weeks"] = cohort["active_weeks"].str.split(";")
ex = cohort.explode("active_weeks")
ex["active_weeks"] = pd.to_datetime(ex["active_weeks"])
ex["k"] = (ex["active_weeks"] - ex["cohort_week"]).dt.days // 7

size = cohort.groupby("cohort_week")["user_id"].nunique()
ret = ex.groupby(["cohort_week", "k"])["user_id"].nunique().unstack(fill_value=0)
ret = ret.div(size, axis=0).mul(100).round(2)

last = cohort["cohort_week"].max()
for w in ret.index:
    ret.loc[w, ret.columns > (last - w).days // 7] = np.nan

print(size)
print(ret)

seg.to_csv(rf"{D}\rfm_segments.csv")
ret.to_csv(rf"{D}\cohort_retention.csv")

# Findings
# RFM: Champions are 10.15% of buyers and 40.70% of revenue. Champions plus Loyal are 14.60% of buyers and 52.34% of revenue. Lapsed or low value is 43.88% of buyers and 21.66% of revenue.
# Cohorts: week 1 repeat purchase rate drops from 20.33% (Sep 30 cohort) to 7.52% (Oct 21 cohort). Week 2 is 17.48%, 11.09%, 5.72% for the first three cohorts.
# Caveats: the last diagonal of the table (weeks touching Oct 28 to 31) is a partial week, so those rates are understated. First purchase is within October only, so earlier customers appear as new.

import matplotlib.pyplot as plt

r = ret.drop(columns=0)
fig, ax = plt.subplots(figsize=(7, 4))
im = ax.imshow(r.values, cmap="Blues")
ax.set_xticks(range(len(r.columns)))
ax.set_xticklabels(r.columns)
ax.set_yticks(range(len(r.index)))
ax.set_yticklabels(r.index.strftime("%b %d"))
for i in range(r.shape[0]):
    for j in range(r.shape[1]):
        if not np.isnan(r.values[i, j]):
            ax.text(j, i, f"{r.values[i, j]:.1f}%", ha="center", va="center")
ax.set_xlabel("Weeks since first purchase")
ax.set_title("Weekly cohort repeat purchase rate")
fig.colorbar(im, label="%")
fig.tight_layout()
fig.savefig(r"C:\Projects\ecommerce-analysis\docs\cohort_retention.png", dpi=150)

fig2, ax2 = plt.subplots(figsize=(7, 4))
seg[["pct_customers", "pct_revenue"]].plot.bar(ax=ax2)
ax2.set_ylabel("%")
ax2.set_title("RFM segments: share of customers vs revenue")
fig2.tight_layout()
fig2.savefig(r"C:\Projects\ecommerce-analysis\docs\rfm_segments.png", dpi=150)