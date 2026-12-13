# Compact Feed, Treatment and Feeding Tray entry

Feed and Treatment share the compact controls, layout and persistence logic in `InlinePondRecordForm`. Both open with a date, **From Store** Yes/No radios, a product dropdown and a quantity field, with a fixed Save/Edit footer. Fields use matching 13px text, input dimensions and spacing. Record tabs stay visible from Quick Input, pond links and other sections; taps and swipes preserve the selected pond and unsaved inputs.

Only **From Store: Yes** feed and treatment contribute costs to economics and Store money totals, using the consumed purchase lots. **No** records retain their quantities and product identities, with unknown costs excluded from money totals. This also applies to older outside records that still have a raw price snapshot; those snapshots remain stored for audit and are masked in financial responses. All feed quantities continue to count in biological calculations. The Store-only economics migration and accompanying nursery transfer update apply this policy to current and archived reports.

Feed uses **Feeding Date**, **Feed Product**, and the named feeding quantity. The first five labels are Morning Feed, Afternoon Feed Ⅰ, Afternoon Feed Ⅱ, Evening Feed and Night Feed; subsequent entries use Feed 6, Feed 7 and their actual number. **+ Add Feed 2**, **+ Add Feed 3** and the next feeding number appear after saving. Each feeding preserves its own product and source, while new feedings remember the pond's last saved choice with an empty quantity.

Treatment uses **Treatment Date**, **Treatment Product** and **Quantity**. **+ Add Another** appears on the right after saving and adds a blank product and quantity while remembering the last source choice. Saved entries remain read-only until Edit; Cancel restores their saved values. Treatment Date selects the day to enter or review. Dates can be corrected within the active cycle, up to today; changing the date while editing applies to the displayed day's entries, and Cancel restores their original date. Other days are preserved and remain accessible through the date picker. Repository treatment reads without a date still return the full cycle; supplying a date filters the query to that day.

Store products belong to the selected farm. Treatment products are grouped as Probiotics, Minerals, Chemicals, Supplements and Other, excluding Feed. Quantities use known Store units. Outside products come from the corresponding active admin catalog, with **Add Manually** last. Manual choices are stored locally per account in separate Feed and Treatment lists. New outside treatment units and prices are not guessed; known historical units/costs are retained only for the same unchanged outside product. No powder/liquid or price field is added.


Feeding Tray uses the same shared compact label, input, date and Save controls. Its fields are Feeding Date, Check Tray Time and Feed N Check Tray Observation. The seven intervals store 60, 75, 90, 105, 120, 135 and 150 minutes; 1.15 hr means 75 minutes. Each configured tray has three compact choices in a row with no card, and the percentage guidance is arranged side by side. Save locks the observation; + Feed N Check Tray Observation starts the next blank interval and readings. Each saved observation can be edited independently, Cancel restores it, and the date picker retrieves other days. The top pond selector and tabs remain available. New records store an explicit date, feed number and interval; they do not invent feeding/checking timestamps. Legacy records keep their actual timestamps and remain visible in history.

Feed and Treatment each show an individual Delete action on saved entries. A confirmation names the product and explains Store stock restoration. Deletion is atomic with the FIFO ledger resize, cost redistribution and audit record. Other feed numbers, products and dates remain intact, and numbering is not shifted after deletion. Deleting the last entry opens a fresh draft. Retry after a lost response is safe. A revision check rejects stale deletes; an audited tombstone rejects stale saves that try to recreate a deleted entry. The UI reloads records and invalidates stock, usage and pond-history data after success.

## Selectable tray feeds (1.5.90)

Feeding Tray now shares the boxed record design. Each box has a Select Feed heading that opens the selected pond/date's actual recorded feed choices, named periods and quantities. The user may select Feed 2 first and Feed 1 later; numbers are never inferred from the observation's position. Existing selected numbers are disabled in the chooser to prevent duplicates. A new box is blank and the right-side Add Tray Observation action opens its chooser automatically. Saved rows are locked until the shared bottom Edit feeding tray data button is pressed. Save changes commits changed rows together; Cancel restores originals. There are no per-observation Edit links or Add Other Pond action.

Choices are supplied by a date/pond-scoped provider and invalidated after successful record saves, so visiting Feed to add a feeding then returning to Tray refreshes choices without dropping tray drafts. The common Feeding Date picker reloads that day's observations/feeds after confirming discard of unsaved changes. If a historical observation no longer has a matching feed record, its number remains visible and its unchanged identity is still correctable.

Apply `release/BlueTrace-1.5.90-database-update.sql` after 1.5.87. The `save_feeding_tray_observations` RPC validates pond/crop access, daily recorded feeds, all readings, revisions and unique feed numbers in one transaction. It permits feed-number corrections without changing observation IDs and defers uniqueness until the batch finishes. New/changed feed selections must exist for that pond/day; historical unchanged selections are retained. Earlier single-entry clients remain supported. The migration and SQL Editor bundle are rerun in the local database suite. No live database was changed here.

The 1.5.89 restore point is `release/ui-rollback/1.5.89-before-tray-feed-selection/`; UI rollback needs a newer signed APK, with no data deletion or SQL downgrade. Current captures are in `preview/tray-feed-selection-implemented/`.

## Boxed entries (1.5.89)

Each Feed/Treatment entry is enclosed in a white 12px-radius outlined box, with 14px inner padding and 16px between entries on a quiet background. Its plain heading and small status badge replace the colored header strip and separate divider. Saved boxes use a subtle outline; new/editing boxes use a stronger outline. The shared date remains above the boxes. Field text and heights are retained, while input widths reflect the box padding. Only the Feed/Treatment presentation changed; Feeding Tray and persistence are unchanged.

The 1.5.88 UI is preserved in `release/ui-rollback/1.5.88-before-boxed-entries/`, with hashes and a checked reverse patch. The 1.5.87 restore point below also remains available. Any requested visual rollback should be shipped in a newer signed APK, without uninstalling or rolling back the database. Current captures are in `preview/boxed-entries-implemented/`.

## Entry separation (1.5.88)

Feed/Treatment entries have slim pale teal headers labeled Feed N or Treatment N. Status is New entry for an unsaved row, Editing for a saved row in edit mode, and Saved otherwise. Legacy Daily balance rows retain Earlier daily total. A single divider with 20px above and below separates consecutive entries. The shared date, compact field dimensions and persistence behavior are retained. Header text can wrap at larger text scales. There are no enclosing entry cards. Feeding Tray is unchanged.

The earlier UI is preserved in `release/ui-rollback/1.5.87-before-entry-separation/`, with file hashes and a reversible patch. Restoring it should use the next higher version/build and a fresh signed APK, preserving installed data and the existing tray/deletion features. This release adds no SQL migration. Current captures are in `preview/entry-separation-implemented/`.

## Live database update

Version 1.5.87 requires the two `20261021000*` migrations after 1.5.83. The SQL Editor bundle is `release/BlueTrace-1.5.87-database-update.sql`. Apply it before using the new tray form or deletion. Both migrations are safe to rerun; no production database was changed here. The tray update backfills dates/feed numbers for legacy records, retains their real timestamps and enforces farm access, the active cycle, tray count, allowed intervals, unique daily feed numbers and revision checks.


The numbered-feed/catalog release requires `supabase/migrations/202610200002_outside_feed_catalog.sql` after the inline migration. The complete SQL Editor bundle is `release/BlueTrace-1.5.83-database-update.sql`; it includes the inline service plus catalog support and is safe to rerun. New outside feedings accept active, species-appropriate admin products or remembered manual names, while unchanged historical products remain editable. Local dropdown choices are stored in SharedPreferences per account, rather than being published into the active catalog.

Apply `supabase/migrations/202610200001_inline_pond_records.sql` before releasing the updated app. The same SQL is packaged for SQL Editor use as `release/BlueTrace-inline-records-database-update.sql`. It is safe to rerun against a database with the preceding migrations. No production database was changed during implementation.

The new `save_pond_record_entries` RPC commits each batch and its Store allocations in one transaction. IDs make retries safe after a lost response, and revisions reject stale corrections. Existing saved rows omitted from a batch are retained. Feed Store usage is grouped by product and date; legacy daily allocations are adopted while retaining their FIFO receipt costs. Corrections release reductions before consuming increases. Treatment Store usage keeps its stable treatment ID. A failed batch rolls back all submitted records and allocations.

Older clients cannot use the previous daily RPC to change a day after its Store ledger has been adopted by the new form. They receive an instruction to use the updated Add feed page. This prevents an older single-product save from deducting the same Store quantities again. Operational reads retain RLS and do not expose financial columns.

Demo storage follows the same batching and FIFO behavior. Demo writes serialize and restore previous preferences if a persistence step fails. Remembered choices are obtained from saved pond records, with no global cross-farm preference.

## Verification

- Flutter static analysis.
- Affected Flutter tests cover forms, repository transactions/retries, Store accounting/reports, pond history, water workflow and navigation.
- `scripts/test-pond-database.sh`, including `inline_pond_records_smoke.sql`, all existing migration/smoke checks and Store concurrency checks. The new migration is applied twice to verify repeatability.
- Current Feed, Treatment and Tray captures are in `preview/compact-tray-and-delete-implemented/`; `preview/inline-records-implemented/` contains the earlier card layout. To regenerate Feed captures, run `BLUETRACE_CAPTURE_FEED=1 flutter test test/add_feed_reference_ui_test.dart` from `apps/mobile_flutter` (the optional exporter uses local Noto Sans and Flutter MaterialIcons fonts).

The footer is outside the scrolling entry list and remains visible when the Scaffold resizes for the keyboard. Widget checks exercise 320/360/390px widths with simulated keyboard insets, plus a larger-text layout check; physical-device keyboard behavior has not been tested.
