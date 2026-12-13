# Store-only feed entry

Apply `supabase/migrations/202611090001_store_only_feed_records.sql` with the
updated mobile Add Feed Data form. This change has been prepared and tested
locally; preparing the migration does not deploy it to a live database.

Every new feed and operational correction must select a Feed product from the
pond's farm Store. The atomic FIFO allocation rejects a batch whose combined
quantity exceeds the available Store balance. Existing allocations count when
correcting saved entries, so a farmer can reduce or redistribute an already
allocated quantity even when no free stock remains.

Older app versions that submit catalog or manually named feed without a Store
product must update to use Add Feed Data. A database guard rejects those writes
through the legacy feed RPCs as well as the current form. Legacy daily Store
saves still work and continue to enforce stock availability.

Historical outside-feed records remain readable. Editing their product,
quantity, date or session requires selecting a Store product. Historical costs
can still be maintained without rewriting the operational record, and deletion
remains available. The later [Store-only treatment upgrade](STORE_ONLY_TREATMENT.md)
applies the corresponding Store requirement to treatment records.

Run `bash scripts/test-store-only-feed.sh` for an isolated local PostGIS
migration and stock-validation check. It uses a temporary container with no
exposed ports or production credentials.
