# Profit model

**English** · [Русский](profit-model.ru.md)

Where the formula, the coefficient and the thresholds in BB Tracker come from. Point names are made up. The source is the shares spreadsheet (sheets Riverside-1, Riverside-2, Hilltop-1); its data matches the network's reports. Calculated on 30.11.2026 over 12 months: November 2025 – October 2026.

## Spreadsheet columns

| Column | What it is |
|---|---|
| I — Revenue | Revenue including VAT |
| K — Revenue − VAT | Revenue without VAT |
| L — Expenses | The point's expenses |
| M — Pool expenses | Shared expenses: base (€3,475–3,675 a month) + one-off costs + last month's loss |
| N — Profit | Profit = K − L − M |
| F — Invested % | Your share |
| C — Amount | Your payout = N × F |

A month's loss is carried over to the next month's Pool expenses of the same point. Example: Hilltop-1, August 2026 — loss €4,820; September — Pool = 3,675 + 4,820.

## Linear model

A point's profit is almost perfectly a straight line of revenue including VAT (R² ≈ 0.99, without one-off costs):

```
profit    = k × revenue_with_VAT − fixed_costs
threshold = fixed_costs ÷ k
```

| Point | k | Fixed costs, € a month | Threshold, € a month | Your % |
|---|---|---|---|---|
| Riverside-1 | 0.5525 | 5,856 | 10,600 | 8 |
| Riverside-2 | 0.5479 | 5,205 | 9,500 | 8 |
| Hilltop-1 | 0.5828 | 6,032 | 10,350 | 2 |

- `k` = the share of revenue without VAT (1/1.23 in Slovakia, 1/1.21 in Czechia) minus variable costs (≈ 24–27% of revenue).
- Fixed costs = the fixed part of Expenses (≈ €1,700–2,400) + the Pool expenses base.

## Simplification for the app

The user chose one simple formula:

```
point profit = (revenue for the month − threshold) × coefficient
```

with a threshold (default 10,600) and a coefficient (default 0.56) for each point.

### Coefficient: 0.55 → 0.52 → per point (default 0.56)

History: first 0.55, then a shared 0.52 (better on average over the year), since December 2026 each point has its own, default 0.56.

- **0.55** — the average `k` from the model above. It ignores one-off costs in Pool expenses and carried-over losses, so it overstates profit by about 7%.
- **0.52** — fitted by least squares to the **actual** profit (column N) of three points over 12 months with a 10,600 threshold: `k = Σ N·(I − 10,600) ÷ Σ (I − 10,600)²`. Per point: 0.505 / 0.544 / 0.519.

Check against October 2026 (your shares):

| Point | Revenue with VAT | Formula, 0.55 | Formula, 0.52 | Actual |
|---|---|---|---|---|
| Riverside-1 | €33,941 | €1,027 | €971 | €945 |
| Riverside-2 | €29,932 | €851 | €804 | €803 |
| Hilltop-1 | €24,451 | €152 | €144 | €143 |
| **Total** | | **€2,030** | **€1,919** | **€1,890** |

### Check against November 2026 (why we went back to 0.55)

November had no one-off costs and no carried-over losses. Revenue in the app matched the spreadsheet (Riverside — within €2–4, Hilltop-1 — €510 lower, probably because of the koruna rate), and the shared 0.52 understated the total:

| Point | App (0.52) | With 0.55 | Own k from the model (0.55 / 0.55 / 0.58) | Actual |
|---|---|---|---|---|
| Riverside-1 | €904 | €957 | €961 | €933 |
| Riverside-2 | €784 | €830 | €826 | €866 |
| Hilltop-1 | €123 | €130 | €144 | €146 |
| **Total** | **€1,811** (−6.9%) | **€1,916** (−1.5%) | **€1,931** (−0.7%) | **€1,945** |

That is why the coefficient became a property of the point (default 0.56 — see the calculation from the network's costs below); for a point with 21% VAT (Czechia) about 0.58 works. In a month with one-off costs or after a loss-making month the formula slightly overstates profit.

### Calculation from the network's costs (December 2026)

Fixed costs per month (Pool expenses + rent, internet and terminal subscriptions of all 15 cafés of the group) and the revenue including VAT at which the group breaks even (based on November and October 2026):

| Group | Pool expenses | Cafés (rent, internet, subscriptions) | Fixed costs total | Break-even revenue with VAT | Profit per €1 above break-even |
|---|---|---|---|---|---|
| Riverside-1 | €3,575 | €3,393 | €6,968 | €12,100–12,600 | 0.55–0.58 |
| Riverside-2 | €3,475 | €1,838 | €5,313 | €9,300–9,600 | 0.56–0.57 |
| Hilltop-1 | €3,675 | €2,098 | €5,773 | €10,000–10,200 | 0.57–0.58 |

Variable costs (coffee, milk, cups, 3.5% card processing) are 24–26% of revenue including VAT. Hence the thresholds in the point settings: €12,300 / €9,450 / €10,100 and coefficients 0.565 / 0.56 / 0.57; the default for a new point is 0.56.

## Limitations

- The formula does not know about a month's one-off costs or carried-over losses: after a loss-making month the actual payout is lower.
- The app takes card revenue, while the model is built on total revenue (column I). If a noticeable part of revenue is not by card, your profit is understated.
- Strong seasonality: in summer (July–August) the points drop below the threshold.

## How to recalculate

1. Export columns I (Revenue) and N (Profit) for the last 12 months from the points' sheets.
2. Compute `k` with the least-squares formula above for the chosen threshold.
3. Compare with the actual payouts (column C) for the last month.
4. Change the coefficient in the settings of that point; if the default changes, update `ProfitFormula.defaultProfitPerEuro` and this document (both languages).
