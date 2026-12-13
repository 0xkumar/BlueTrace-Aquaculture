# Store-only treatment entry

Apply `supabase/migrations/202611090002_store_only_treatment_records.sql` after
the existing migrations, including the Store-only Feed migration, with the
updated mobile Add Treatment Data form. The migration has been tested locally;
it has not been applied to a live database.

New treatments and operational corrections require a non-Feed product from the
pond's farm Store. Atomic FIFO allocation rejects combined quantities above
available stock. Corrections can reuse already allocated quantities, including
moving stock between entries in the same batch. Retries do not deduct twice,
and stale revisions remain rejected.

Historical outside treatments remain readable and deletable. Changing their
product, date, quantity, or other operational fields requires choosing a Store
product. Cost-only maintenance remains possible. Older APKs that insert manual
or catalog treatments must update; a table guard blocks those writes. Valid
legacy Store treatment saves still enforce FIFO and available stock.

When a selected treatment product has insufficient stock, **Here** opens Add a
Store Record for its category in the same farm, such as Probiotics. Returning
after adding stock refreshes the Feed/Treatment draft and clears the previous
stock error when every required quantity is available.

Run `bash scripts/test-store-only-treatment.sh` for an isolated PostGIS check
with no exposed ports or production credentials.
