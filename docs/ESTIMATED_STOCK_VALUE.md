# Estimated stock value

The policy confirmed for BlueTrace 1.6.71 is shared by `PondEconomics.priceForCount`, Farm Overview and `get_live_pond_stock_value`.

Use the pond's species and the current **India** price list. Counts above 200 have no price or standing valuation, including when a higher-count price exists in Admin. Exact published prices take priority for every count at or below 200.

For unlisted eligible counts:

| Pond count | Price used |
| --- | --- |
| At or below 100, up to three counts above the nearest lower published count | Lower price minus ₹5 per extra count, floored at the nearest higher published count's price |
| At or below 100, more than three counts above the lower published count | Nearest higher published count's price |
| Above 100 and below 160 | 100-count price minus ₹1 for each count above 100 |
| From 160 through 200 | 200-count price |
| Above 200 | Unavailable; excluded from Running Farm Value |

Both neighboring prices are required for an unlisted count at or below 100. Other fallback bands require their stated 100- or 200-count anchor. Missing prices do not fall back to another market or species.

Illustrative examples: if 40 is ₹400/kg and 50 is ₹350/kg, counts 41, 42 and 43 use ₹395, ₹390 and ₹385. Counts greater than 43 through 50 use ₹350, unless an exact intermediate price is published. If 100 is ₹280/kg, an unlisted count 120 uses ₹260; an exact Admin price for 120 overrides that formula. A count 200.01 never uses a price.

Current prices remain in force until Admin edits them; future legacy rows do not activate merely because the calendar changes. Price updates take effect when the app reloads or refreshes. Biological snapshots and historical crop records are not rewritten.

Running Farm Value adds each eligible running pond's standing value. Counts above 200 affect only eligibility for value; their feed, biomass and survival remain part of the other overview cards. See [Farm Overview](FARM_OVERVIEW.md) for the feed and weighted-survival definitions.

Today Prices shows Vannamei India rates through count 200, with Count and Price columns and no market selector. Refresh/retry and Harvest Support remain available.

Apply `release/BlueTrace-1.6.71-database-update.sql` for this policy and the new Farm Overview input RPC. Earlier stock-value repair files are historical versions and can restore older behavior if applied afterward.
