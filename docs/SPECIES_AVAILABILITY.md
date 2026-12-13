# Current species availability

The current mobile app and admin entry forms offer **Vannamei only**.

- Cycle creation, seed purchases, stocking, buyer prices, onboarding and hatchery availability no longer offer Tiger/Monodon.
- Today Prices and the buyer marketplace display only Vannamei rates. Hatchery listings expose only Vannamei availability. Tiger-only feed products are excluded from the feed picker.
- Legacy calculator URLs requesting Tiger now run Vannamei calculations.
- Mobile repositories reject new Tiger ponds, cycles, purchases, stocking, prices and availability updates. Admin price and master-record actions reject Tiger input.

Existing Tiger records retain their species labels. Correcting historical stocking remains possible without changing its species. No stored records, database enum values or Tiger feeding tables were deleted. The database itself still supports both species; this change limits the current application release and requires no database migration.

For a future Tiger release, update `SpeciesPolicy` in the mobile models, restore the species controls and onboarding validation, restore repository listing filters and calculator routing, and expand the admin input schemas and selectors. Review the species-specific tests and water-report scope before enabling it.
