# Quick Input

The farmer navigation bar now opens a bottom sheet from its large `+` action.
The Calculator remains available in the Home tools.

## Workflows

- **Daily:** Feed, Treatment, Feeding Tray.
- **Cultivation:** Start Cycle, Sampling, Harvest & Partial, Close Cycle.
- **Laboratory Test:** Add Water Report, Add Microbiology Report.

Pond buttons scroll horizontally. Tapping a button selects that pond; swiping the
form does not change ponds. Draft inputs remain separate while switching ponds.

Pond creation requires the farm, name, total seed including bonus, stocking date,
tray count, hatchery name, species, and the existing map boundary. Creation saves
an unstocked pond. The next screen offers **Start Cycle** and **Back**. Saved
unstarted ponds can be resumed from Start Cycle. A typed hatchery name records
the source without claiming a verified hatchery purchase.

Add Feed Data follows the supplied reference: blue header, farm and pond,
full-width date and time, Stock Yes/No radio buttons above Feed Product, Total
Feed (kg), optional notes, and a fixed Save button. All record pages keep the
record-section tabs visible; tapping tabs and swiping both work. Treatment,
Feeding Tray, Sampling, Harvest, Water Report, and Vibrio use the same Noto Sans
font, light label weights, field padding, and button sizes as Feed. Stock Yes shows
available feeds from that farm as brand plus feed number. Saving deducts
inventory and assigns its cost once. Stock starts unselected for a new day or
pond; saved entries keep their recorded choice. Feed Product opens a white,
searchable list with Reset and Close. Names use regular text without kg or
bag-weight suffixes; inventory feeds appear as brand + “Feed” + number
(for example, Avanti Feed 2).

Stock No shows active admin feeds and ends with Enter manually. Manual entry
has inline required-field validation and keeps Save errors visible above the
button. It asks only for Feed Name and Total Feed; brand, size, and price are
absent. Manual products stay outside the active admin catalog. New manual
entries have an unknown cost, shown as Unpriced in usage; correcting the same
older priced manual activity preserves its recorded price.

New entries use a single total and save it as a labeled “Daily balance” entry.
Existing saved days retain the optional Feed 1–4 editor so their breakdowns can
be corrected without counting feed twice. The total may exceed the sessions
but cannot be smaller than their sum. Mixed-product and extra legacy sessions
keep the detailed editor. Inventory switching, manual entry, and stock returns
are atomic and preserve recorded price snapshots.

Apply `supabase/migrations/202610080002_simple_manual_feed.sql` after the earlier
inventory and manual-feed migrations to enable name-only manual entry. The
`save_named_feed_record` RPC validates pond write access and returns prior stock
atomically. The earlier priced manual RPC remains available for old APKs.

Save reacts to required fields on every input change, shows missing-field
reasons above the button, and retries a failed initial read before writing.
An unseen existing record is loaded for editing instead of overwritten. The
feed-day query reads only operational columns: selecting protected price/cost
snapshots previously made the farmer read fail and kept Save disabled.

Feeding Tray shows the configured number of trays. Each needs one reading:
Empty (<10%), A few left (10–35%), or A lot left (>35%). Checks include feeding
and checking timestamps and support checks after midnight.

Treatment and Sampling reuse the application catalog and count records.

**Add Water Report** is a compact lab-entry form with Date first. pH lists
7.0–9.0 in 0.1 steps; Salinity lists 1–40; Carbonates lists 0–40. Each dropdown
ends with Enter Manually. The remaining readings are Bicarbonates, Total
Alkalinity, Calcium, Magnesium, Total Hardness, Potassium, Sodium, Total Ammonia
(TAN), U. Ammonia and Nitrite (NO₂), in that order.

Total Alkalinity is Carbonates + Bicarbonates. A manual override remains in
place when its source readings change; Use calculated value restores automatic
calculation. Total Hardness is read-only and calculated as
2.497 × calcium + 4.118 × magnesium. Incomplete source readings leave their
automatic total blank. Save requires the requested readings and records them
against the selected pond/date. Carbonates appear in pond history. Area, depth,
ionised ammonia, pond conditions and Notes are not required by this new form.
Existing measurements remain intact. The server still derives DOC and mapped
area using its installed crop/date rules.

Generate Smart Report is removed from this entry page. The proposed home-page
Smart Report feature is deferred; no home-page feature is added by this change.
The existing report-generation domain and separate report screen remain in the
source for future work.

**Add Microbiology Report** replaces the Vibrio entry page and contains Date,
Yellow Colonies, Green Colonies and a read-only Total Count (yellow + green).
Notes and the separate total plate-count input are removed from this entry
form. Unmeasured plate counts remain null; historical plate counts and notes
remain available in history. Colony counts accept measured zero and at most
two decimal places. Apply `release/BlueTrace-1.5.93-database-update.sql` after
1.5.92 so the former plate-count column can be omitted. Water's formula captions
are hidden; both calculations and the manual alkalinity override still work.

Harvest records contain date, partial/full type, weight, count, and notes; buyer
reconciliation is separate. Closing a cycle retains all records and stops new
operational entries. Only the farm owner can start or close a cycle.

## Database deployment

Apply all pending migrations in order before releasing the updated mobile app,
including `supabase/migrations/202610020002_water_report_parameters.sql` and
`supabase/migrations/202610020003_smart_water_context.sql`. The first
adds the new report columns and requires them for new reports. Existing nitrate
readings remain nitrate readings; they are never relabeled as nitrite.

Existing ponds have a tray count of zero; their tray form explains that a count
must be configured. New ponds capture the count during creation.

For version 1.5.92, apply `release/BlueTrace-1.5.92-database-update.sql` after
the previous 1.5.91 update. It adds Carbonates, accepts the new panel without
inventing depth or ionised-ammonia measurements, and preserves older-client
panels, RLS and the installed DOC calculation. It is safe to rerun.

No production database changes are applied by the code update itself.

## Verification

From `apps/mobile_flutter`:

```sh
flutter analyze
flutter test test/quick_input_test.dart test/page_navigation_test.dart
```

On an isolated database with all migrations applied:

```sh
bash scripts/test-pond-database.sh
```

The isolated database tests check migration upgrades and roll back smoke-test
data. They check lifecycle separation, retry safety,
feed totals and rollback on failure, tray counts, record retention, and access
between farms. Widget tests check pond switching, tray ticks, and feed layouts
at 360×640 and 390×844. Small windows, the keyboard, and large accessibility text
can scroll to keep the form usable.

Completed Feeding Tray dates hide + Add Tray Observation. Deleting an observation
or recording another feed makes the action available again. Editing saved
observations keeps that action hidden.
