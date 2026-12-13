# Farm Overview

BlueTrace 1.6.71 shows four cards in this order:

1. Running Farm Value — rupees.
2. Total Biomass — kilograms.
3. Total Feed — kilograms.
4. Estimated Survival — percent.

## Scope and value

Only currently running stocked crops are included. The `get_running_farm_overview_inputs` RPC verifies access, active farm/pond state, one open current crop, crop-owned count records and the selected operational estimate. Closed ponds, previous cycles and unstocked ponds are excluded.

Running Farm Value sums each eligible pond's biomass multiplied by its current India count price. A recorded count greater than 200 has no price and is excluded from this sum even if Admin saved a price for it. Exactly 200 remains eligible. The value card states how many of the running ponds contributed.

For ten running ponds with five above 200 and five at or below 200, only the latter five contribute to value. All ten still contribute to biomass, feed and survival. A farm with every pond above 200 has zero eligible value and an explicit no-eligible-ponds explanation.

Exact Admin prices take priority for every eligible count. Unlisted counts retain the approved fallback rules documented in [Estimated stock value](ESTIMATED_STOCK_VALUE.md). Rates remain active until Admin edits them. Refreshing reloads current prices and current operational inputs.

A missing count, biological estimate, required price or financial permission leaves the value unavailable rather than silently treating an eligible pond as free. A known fully shifted zero-stock pond does not suppress the value of its populated siblings. Missing prices do not suppress independently available biomass, feed or survival.

## Biomass and survival

Biomass is summed across all running crops from the shared current-crop Pond Insights estimate. Old raw snapshots are not used. Retained valid estimates remain labelled as retained and prompt count updates.

Survival uses the sum of estimated populations divided by the sum of transfer-adjusted available PL, multiplied by 100. Individual pond percentages are not averaged. A missing operational survival estimate stays unavailable; the early-growth 95% modeling assumption is not presented as a measured farm survival value. A fully shifted pond contributes no population or denominator.

## Feed and nursery accounting

Total Feed includes opening feed once, current-crop daily feed records after the opening balance cutoff, and signed nursery feed-history transfers. It includes the complete history attributed to the running crop, including inherited feed from a closed nursery.

Confirmed example: Nursery A has 100 kg recorded feed, transfers shrimp carrying 40 kg of feed history to B, and B then uses 20 kg. While both run, A contributes 60 kg and B contributes 60 kg, totaling 120 kg. After A closes, only B's 60 kg contributes. The nursery's full original 100 kg is not counted again.

Unknown opening feed balances leave Total Feed unavailable. Missing biological estimates do not prevent a complete feed total from displaying.

## Currency and rollout

Biomass is stored to three decimal places and prices to two. The app uses integer grams and paise with per-pond half-up rounding before summing. This matches PostgreSQL decimal rounding; for example, 1,000.002 kg × ₹322.50 gives ₹322,500.65.

Apply [the 1.6.71 database update](../release/BlueTrace-1.6.71-database-update.sql) before installing the new APK. The bundle includes persistent-price support, the India/exact-price/200-count policy and the new overview RPC. It is repeatable. No new Admin deployment is needed for this release; continue using the existing local Admin.

Validation includes 100 focused Flutter tests, full Flutter analysis, local PostgreSQL migrations/permissions/concurrency and small-screen captures. Live database changes and physical-device installation were not performed here.
