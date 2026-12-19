# AquaLedger Mobile

Flutter client for farmer/owner, manager, buyer, and hatchery workflows. Android is the primary target; iOS and web runners are included for development and QA.

## Run in demo mode

```bash
flutter pub get
flutter run
```

Use OTP `123456` with any of these demo accounts: `9912744675`, `9949323142`, `8465914511`, or `9912345678`. Each phone remembers its selected role. Demo mode is selected automatically when Supabase compile-time values are absent.

Create Pond uses a pond name, size (acres by default, or hectares), depth (feet or meters), and a confirmed map outline. Area is truncated to two decimal places in the selected unit. The location description is optional and reopens in Edit Pond. A physical pond keeps its ID when a crop closes, starts again, or receives a nursery shift. Names are unique within the farm across running, preparation and closed ponds; the same name can be used in another farm.

Your Ponds has four matching text menu options: **Create Pond**, **Create Block**,
**Edit Block**, and **Pond Activity**. Its primary tabs start as **All / Running /
Starred**. Selecting Ready, Pond Preparation or Blocks in the filter replaces
the third tab until another optional view is selected. All orders running ponds
first by DOC descending, then name alphabetically for equal DOC, followed by
preparation ponds and ready ponds. The compact controls sit below search. Farm names are hidden on
Your Ponds. The chosen filter is remembered per account on this device across
page visits and app restarts, until the farmer selects another filter. Creating
or editing a block keeps that choice. Both successful actions show a simple
centered white confirmation with a large green tick inside a thin green circle,
charcoal text, and an unfilled Done button with a thin dark outline.
A single result count follows the current search and view: matching ponds, or matching blocks
when Blocks is selected. Block creation
lets you name a group and select its ponds; each pond belongs to at most one of
your blocks. **Create Block** opens a full page with a back arrow, searchable
checkbox list, Running/Ready labels, one selected count, and a fixed save button.
Tapping a block opens its own page with the block name, **All / Running / Ready**
tabs, a separate pond search, and one matching pond count. The existing pond
cards and actions work inside the block. Back returns to the previous Blocks
list and preserves its search. Pull to refresh reloads block membership and ponds.
**Edit Block** opens a searchable block list, then the existing
block form with name and pond selections prefilled. Save Changes renames the
block and adds/removes its pond memberships; ponds in other blocks stay locked.
All four menu actions are text-only. Block tabs support horizontal swipes as
well as taps, preserving search and each tab's scroll position.
Live editing requires [`202611100002_edit_pond_blocks.sql`](../../supabase/migrations/202611100002_edit_pond_blocks.sql)
after the Blocks/Stars migration.
The Block name label matches the Choose ponds heading, with a larger name input.
Pond rows use smaller names, status text, and checkboxes with tighter spacing.
Available ponds appear first; assigned ponds follow in a muted, locked section
without checkboxes. Failures preserve the draft and selection. Stars
can save your accessible ponds or public running cycles found
by their six-character shared ID. Public bookmarks recheck sharing access and
remain removable after access is revoked. Blocks and stars belong to the signed-in
account; demo mode stores them on the device. Apply
[`202611100001_pond_blocks_and_stars.sql`](../../supabase/migrations/202611100001_pond_blocks_and_stars.sql)
after the existing migrations before using these actions with Supabase. Verify the
database rules locally with `bash scripts/test-pond-organization.sh`.

Start Cycle uses only PL already added to the selected farm's Store. It shows
available PL automatically and offers a Store link when empty. Stocking is
allocated atomically by `start_pond_cycle`, including its existing balance,
purchase-date, permission and retry checks. There is no source choice, crop
selector or crop-name grouping. Existing cycle records remain available.

Pond insights show shrimp size as a whole Count with the weight in grams in
smaller text at the lower right of a `|` separator. Estimated surviving shrimp
use the same layout with the percentage as the smaller value. Count comes from
the same effective weight used by the pond protocol; weights retain up to two
decimal places without trailing zeros. Biomass uses one decimal place. The notice reads
**Update Count for Accurate Values**, with **Last Updated on {date}** below it.
The date follows the displayed estimate's calculation basis; unavailable dates
show an em dash.

Nursery Shifting lists eligible destinations first and uses lighter text for
unavailable ponds, which remain disabled. The extra feed-and-cost review
reminder is hidden. Harvest & Partial shows its Close Cycle guidance only for
Full harvest.

All selectors offering **Enter Manually** (or **Add Manually**) use the same
inline input: check trays, hatcheries, Store feed brands, outside product
names, pH, salinity and carbonates. Each new manual selection opens a blank box
in place and focuses the appropriate text or numeric keyboard. The arrow returns
to the list. Water readings no longer add a second box below the selector.
Existing validation and storage rules remain in effect; tray counts and hatchery
names also save through Start Cycle without requiring keyboard Done first.

## Shared Ponds viewer

Public shared cycles use the lagoon identity card and **Overview / Insights /
Records** tabs. Overview groups today's recorded feed with the cycle total;
Insights show dated estimates and the separate count sample date. Records use
the same compact text-and-chevron filter as Your Ponds. The tabs and record
filter stay visible while scrolling, and each view remembers its scroll position.

Shared Feed has only the normal **Date / DOC, Feed name, Total (kg)** table.
Weeks appear on one vertically scrolling page, newest week and date first.
Weekly product names and quantities are always visible below each table, two
products per row, with extra products wrapping below. There is no detailed-view
toggle, product expansion control or week paging. Weeks build lazily for long
cycles. Fasting remains 0, missing records remain an em dash, and future days are
hidden. All seven farming record categories remain available. Existing shared
access checks and server data rules remain in effect.

The Home Harvest Support banner uses a pale aqua background and a wider
right-side photo. It retains its existing height, copy and destination; larger
accessibility text keeps the previous image width to preserve readable wrapping.

The Moon Phase card uses tighter vertical spacing, reducing its height by 22
logical pixels. Its text sizes, moon image, tithi rows, reminders and countdown
remain unchanged, including the existing larger-text layout.

## Cultivation Blogs

Home includes compact blog cards directly above Moon Phase. View All opens a
thumbnail list with All, Diseases, Cultivation, Pond Preparation, Community News,
and Farmers Stories filters. Five bundled, sourced starter guides work offline;
categories awaiting genuine posts show an empty state. Article pages include
the category, title, BlueTrace byline/date, illustrative cover, contents links,
sections, external references, and related blogs. Android's share sheet sends
the full article and source links to installed apps; Copy article is also
available. No public blog URL is invented. Sources require connectivity.

Add future posts to `lib/features/blogs/cultivation_blog.dart`; this release does
not introduce a remote publishing service or change farm/store records.

## Run against Supabase

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

The mobile app and Admin Console must use the same Supabase project. A plain
`flutter run` starts the local demo repository; its sample pond-application
catalog is intentionally isolated from applications created in Admin. Rebuild
or restart the mobile app with the two values above after changing projects.

Never ship a service-role key in the app. Before release, complete the platform-specific signing, deep-link, FCM/APNs, privacy, and store configuration documented in the monorepo production-readiness guide.

## Free test sign-in: email and Google

The production-configured app offers three sign-in methods: email code (with a sign-in link fallback),
Google, and mobile OTP. For a no-cost pilot, enable **Email** and optionally
**Google** in **Authentication → Providers** in Supabase. Mobile OTP needs an
SMS provider and can remain disabled.

In **Authentication → URL Configuration**, set the **Site URL** and add this
same value as a **Redirect URL** for a native-only pilot. The Site URL is the
fallback when a link cannot use an allowed redirect URL:

```text
com.aqualedger.aqualedgermobile://login-callback/
```

For Google, create a **Web application** OAuth client in Google Cloud. Copy the
Supabase callback URL displayed under **Authentication → Providers → Google**
into that client's authorized redirect URIs, then paste the Google client ID
and client secret into the same Supabase Google provider form. The client secret
belongs only in Supabase, never in this repository or the mobile APK.

Build a staging APK with the project URL and publishable key:

```bash
flutter build apk --release --split-per-abi \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

## Verify

```bash
flutter analyze
flutter test
flutter build apk --debug
```

## Activity and Prices

The second farmer bottom-navigation destination is **Activity**. **Prices**
occupies the former Farm Guide shortcut in the Home tools grid and opens Today
Prices. Farm Guide's mobile screens, articles, routes and loader, and its admin
publishing interface have been removed.

Activity combines the existing Pond and Store audit feeds for the selected
farm. Its compact dropdown independently selects All Activity / All Pond Activity /
Store Activity and All products / Feed / Minerals / Probiotics / Chemicals / Seed.
For example, All Pond Activity + Feed includes every matching pond, including
older pages. Search also scans older history. Entries keep their original
historical details and permission redactions. No new database migration is needed
beyond the Pond Activity and Store Activity migrations already required by those
features. Demo Pond Activity keeps its existing empty-history behavior.

Pond Activity keeps the approved left-aligned column grid and shows the recorded
farm time beneath each action. The combined Activity page retains its existing
`/farmer/farm-activity` route for compatibility.

## Ask Expert

Ask Expert offers community questions, direct replies and author controls in the
discussion. Owners can edit/delete questions until the first answer, and replies
until their first direct response. Other branches do not lock a reply. Self-reporting
is blocked in the app and database. Feed cards open the discussion without a post
menu. Version 1.7.56 uses the approved discussion design: a single Question input and
post, regular 16px question text, open reply threads and a contextual reply composer.
Version 1.7.58 restores compact Ask Expert question cards with 8px corners,
12px padding, smaller bylines and three-line 14px excerpts. New boxed Discussion
ideas are previews only; the Discussion implementation is unchanged.
Private Q&A screens, routes, client calls and admin actions have been removed.
Existing historical database records are retained. Apply
[`202611250001_community_owner_actions.sql`](../../supabase/migrations/202611250001_community_owner_actions.sql)
before installing 1.7.54. Technicians retain their questions-only workspace.
Admin manages technician access. Community topics and the demo account key now
live in `community_topics.dart`, independent of the removed guide feature.

## Unified Store and stock history

Add Feed Data uses only Feed products in the selected farm's Store. Add Treatment
Data uses the farm's non-Feed Store products. Cards contain Product and Quantity;
there is no source choice or manual outside entry. Saving requires sufficient
stock, including the combined
quantity of pending entries and credits for saved quantities being corrected.
When stock is insufficient, the card shows **You Can add the product to the
Store by tapping Here**. **Here** opens Add a Store Record for the same farm
and selected product category, such as Probiotics. Returning refreshes stock,
preserves the draft, and clears the stock error when enough stock is available.
Apply [the Store-only feed migration](../../supabase/migrations/202611090001_store_only_feed_records.sql)
after the existing migrations for server enforcement. Historical feed remains
readable; correcting it requires a Store product. Apply [the Store-only treatment
migration](../../supabase/migrations/202611090002_store_only_treatment_records.sql)
for the corresponding Treatment rules, including legacy app protection. Run
`bash scripts/test-store-only-feed.sh` and
`bash scripts/test-store-only-treatment.sh` from the repository root to verify
the database rules in isolated local PostGIS containers. See the [treatment
upgrade notes](../../docs/STORE_ONLY_TREATMENT.md).

Store brings batch economics, warehouse stock, and pond consumption into one overview. Warehouse has a small Stock history option showing who added each product, when, and the before/added/after quantities. Apply the included 1.5.66 Store database update before using the new live history and access workflow. See the [implementation and migration guide](../../docs/STORE_OVERVIEW_AND_HISTORY.md).

### Clean Ledger purchase history

Store now supports separate pack options for the same product name. Category,
normalized name, package type, size and kg/litre measurement identify a variant;
prices and the number of packs purchased do not. Exact variants are reused by
the database. Saved suggestions display pack details, and typing a name does not
silently choose a variant. Changing packaging clears the copied price so it must
be entered again.

Owners can correct the identity and packaging of an unused purchase. This moves
that receipt to the correct variant and recalculates its quantity and rate without
rewriting other purchases. A used purchase keeps its variant. Existing quantity,
price, consumption and revision checks still apply to permitted edits.

Purchase details include **Review usage & availability** for the owner. Deletion
requires no remaining usage or removal allocations; reversing mistaken active
records releases the purchase. Closed-cycle and nursery-transfer history remains
protected, including its purchase costs. An owner can **Block remaining stock**
without deleting its physical quantity or value, then restore it later. Blocking
prevents both pond consumption and stock removals from that receipt. **Retire pack
option** separately stops new purchases with that variant and keeps existing
stock usable. PL uses a weighted cost pool and cannot be deleted once used.

**Profile → Farm Settings → Switch Farm** selects the farm used throughout the
app. **Create Farm** starts an empty workspace. Each farm keeps its own ponds,
Store, records, reports, suggestions, blocks, invitations and manager/worker
memberships. A separate invitation is required for each farm. Switching clears
unfinished forms while queued operations keep their original target IDs.

**Farm Settings → Reset farm data** is owner-only and requires the exact farm
name. With the clean-reset update, reset permanently clears that farm's ponds,
stock, purchases, cycles, records, team access, invitations, custom suggestions
and related caches/history, then creates an empty farm with the same name.
Other farms and the account remain. The old account-wide suggestion lists are
also cleared, as approved for existing test builds. See
[`Multiple farms`](../../docs/MULTIPLE_FARMS.md) and
[`Clean farm reset`](../../docs/CLEAN_FARM_RESET.md) for migration order and checks.
Apply the clean-reset and multiple-farm migrations before installing 1.8.20;
the APK does not update the database.

Apply [`Store lifecycle`](../../supabase/migrations/202611270001_store_lifecycle.sql),
[`Farm reset`](../../supabase/migrations/202611270002_farm_reset.sql), and
[`Farm reset pond history repair`](../../supabase/migrations/202611290002_farm_reset_pond_history.sql) migrations
after all existing migrations. These source changes do not update a live database.
For an isolated local PostGIS container named `bluetrace-store-lifecycle-test`, run
`bash scripts/test-store-lifecycle.sh` from the repository root, followed by
`python3 scripts/test-store-lifecycle-concurrency.py`. Both target only the disposable
`store_lifecycle` database; never point the harness at a shared database.

The following notes describe earlier releases; the lifecycle rules above replace
their packaging and deletion restrictions.

Version 1.7.65 applies the approved Store form field design: white editable
fields with stronger outlines, pale grey locked values with lock icons, and
pale teal calculated totals labeled Calculated. Locked values have no dropdown
arrows. These states apply to new products, existing-product autofill, selected
suggestions, manual entries, purchase edits and PL totals. The change needs no
new database migration. Native renders are in
[`Store field clarity`](../../preview/store-field-clarity-implemented).

Version 1.7.64 adds **Delete Purchase** to the left of **Edit purchase** in the
purchase detail popup. It appears only for a completely unused purchase and
requires confirmation. Deletion removes that receipt from purchase history,
stock and Store value; other purchases of the same product stay intact.
Owners can delete unused purchases; write managers can delete their own.
The server rechecks permissions, usage and revision under locks. Once a receipt
has supplied pond use or a stock removal, deletion remains unavailable even if
stock is returned. PL purchases are protected once their weighted cost pool has
supplied a removal. Apply
[the 1.7.64 database update](../../release/BlueTrace-1.7.64-database-update.sql)
before using this action against Supabase; installing the APK does not apply SQL.

Version 1.7.62 uses the same **Add a Store Record** category forms for additions
and **Edit purchase** from purchase history, including PL. Editing restores the
saved product, package, quantity, date and permitted prices. Existing stock-use
limits, owner price permissions and revision checks still apply.

**Add Existing Product** fills the selected product's saved packaging, weight
and measurement unit and locks those product details. Enter the number of items
and the price of each item. Selecting an existing product from the name
recommendations in **Add New Product** uses the same filled, locked form.
Products sharing a name show their package variants separately. New catalog
names with no saved farm product remain available for new-product entry.
This update requires no new database migration.

Version 1.8.16 makes each Store home category box open only that category's stock.
The stock value and search stay within that category, including when showing
out-of-stock products or clearing a search. **Add a Store Record** from that view
prefills the same editable category. Direct additions from Store home or the full
**View Store** warehouse start with no category selected. No new database migration
is required for this navigation change.

**Add a Store Record** opens purchase additions for every Store category, including PL.
Its calendar marks saved purchase days for the selected farm and category with a dot
above the date. Warehouse stock keeps search and category links from Store home;
the top category filter has been removed. The product popup lists **Available
Purchases**.

Store's **Purchase history → Edit** opens saved purchases for quantity,
date and permitted price corrections, including PL records. Receipt allocations,
historical stock balances, revisions and prices are validated by the backend.
Apply [the 1.6.52 database update](../../release/BlueTrace-1.6.52-store-edits-database-update.sql)
before using live editing. See [Store entry corrections](../../docs/STORE_ENTRY_EDITING.md)
for the quantity, cost and access rules. Purchase History defaults to **All**
with **1 Month**, **3 Months**, **6 Months**, and **Custom Date** options; a custom
date includes its selected day and all later purchases.

Store stock-removal actions and removal editing have been retired. Purchase editing
remains available, including from purchase details. Historical removal allocations
remain part of stock and cost accounting. Probiotics and minerals also accept
**Liters** directly; apply [the liquid-unit migration](../../supabase/migrations/202611050001_store_liquid_purchase_units.sql)
after the existing Store migrations before using that option on the live backend.
PL Purchases opens its Warehouse stock balance; tap the PL card or **View purchases**
to open its purchase popup. Purchase history combines ordinary product receipts
with PL purchases, including a **PL Purchase** category filter. PL details show
purchased and bonus counts, the saved invoice and transport amounts, and open the
PL editor for corrections. Additions stay under **+ Add a Store Record**.
Apply [the PL value migration](../../supabase/migrations/202611070001_store_pl_balance_value.sql)
after the existing Store migrations: the live balance API now returns the owner's
remaining carrying value from the PL cost ledger. Values unavailable on an older
backend remain unknown rather than being shown as zero. Warehouse values use whole rupees and package
equivalents use at most one decimal. Older receipts without stock snapshots explain the missing
balances instead of displaying an incomplete arithmetic equation.

Store places Purchase history below its stock category boxes and above Pond consumption. It opens the selected farm's ledger with Product, Quantity and Amount columns, pale teal table headers and larger date headings. The category filter opens a compact anchored menu. Purchase details use a shorter sheet with product, original entered units, calculated price per entered unit, total purchase price, purchase date, recorder and before + added = final stock. Unknown prices and legacy input units remain explicit; partial daily totals are labeled Known. Existing farm access and owner-only price permissions remain enforced. Apply [the purchase-input-unit migration](../../supabase/migrations/202610300003_store_purchase_input_units.sql) to show the original quantity and unit from existing receipts on the live backend.

Store home labels the stock section **In your Store**, with **View Store** opening Warehouse stock. Its **Store Value** card totals the purchase value of stock still on hand across all categories, independently of search or category filters. Category headings show rupee totals for their displayed products; individual rows keep their quantities and packaging. Inventory values use the original price of each remaining purchase lot. PL values use the saved weighted carrying value, including transport, so stocking, partial use, and price corrections remain accurate. Only the farm owner can view prices. Missing prices display an em dash or an explicitly labeled known subtotal, rather than being counted as free stock.

Out-of-stock products appear in the same tables automatically, after available products. Owners and Store write managers can tap an underlined depleted product name to open a small Archive product popover. Product rows no longer open a details page. Undo restores an archived item immediately; Warehouse options → Archived products allows later restoration. Restocking or returning stock automatically restores visibility, with purchase and protocol history preserved. Apply the [product archive migration](../../supabase/migrations/202610300001_inventory_product_archive.sql), then the [remaining stock value migration](../../supabase/migrations/202610300002_store_remaining_value.sql) before using these features against the live backend. Earlier Store migrations are prerequisites. Current visual review artifacts are in [Store Value previews](../../preview/store-value-implemented/README.md).

Archive and restore confirmations dismiss automatically after three seconds. In a pond's Store usage view, tap or swipe between All and the product categories; the All page uses a tinted expense summary. The displayed totals still include only recorded costs. [Pond usage previews](../../preview/store-pond-swipe/README.md) show the new layout.

## Other Expenses (1.7.37)

Daily Inputs → Expenses records Labour, Electricity, Machinery repairs,
Generator costs and manually named expenses using repeatable editable cards.
Pond History → Expenses shows a static cycle total and date-grouped records with
inline notes. Apply [the Other Expenses database update](../../release/BlueTrace-1.7.37-database-update.sql)
before using live entry. These entries use the existing manual expense ledger
and contribute once to cycle costs. Run `bash scripts/test-other-expenses.sh`
from the repository root to validate the migration locally. See the
[implemented screens](../../preview/other-expenses-implemented/README.md) and
[release notes](../../release/BlueTrace-1.7.37-README.md).

## Email codes for a second phone

Email sign-in now accepts the code delivered to the same registered address, even when the inbox is on another phone. Apply both prepared Supabase email templates and check the multi-device session setting before distributing this login update. See [email-code setup](../../docs/EMAIL_OTP_LOGIN.md).

## Optional water report readings (1.6.97)

Add Water Report accepts blank Potassium, Sodium, Total Ammonia, U. Ammonia
and Nitrite fields. A bottom **Shrimp Condition** box saves editable report
notes. Water history shows **-** for missing readings when comparing reports
and omits ammonia basis, nitrite basis and automatic shrimp condition rows.
Apply [the water report database update](../../release/BlueTrace-1.6.97-water-report-database-update.sql)
before using this version against the live backend. Run
`bash scripts/test-optional-water-reports.sh` from the repository root to verify
the migration against an isolated local PostGIS database.
