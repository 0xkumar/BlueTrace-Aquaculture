# Repair the live daily feed save function

The current Android app calls `public.save_daily_feed_record` with the named
argument `p_feed_date`. A live schema probe on 2026-10-04 found that exact
function missing (`PGRST202`). The older `p_feeding_date` aliases exist, so
running only the pond setup cost SQL did not install the current function.
The failed feed attempt did not save a feed record.

## Apply in Supabase SQL Editor

1. Open the **live** Supabase project used by the installed app, then open
   **SQL Editor → New query**. Do not replace an older saved query.
2. Paste the full contents of
   [`202610040001_restore_daily_feed_save_rpc.sql`](../supabase/migrations/202610040001_restore_daily_feed_save_rpc.sql)
   into the new query and run it once. Saving a SQL Editor tab alone does not
   apply the change.
3. Open another **New query** and run the contents of
   [`verify_feed_save_rpc.sql`](../supabase/verify_feed_save_rpc.sql). It is
   read only and returns one row. All six readiness columns should be `true`.
4. Retry saving feed in the app. Re-enter any feed from the failed attempt;
   that attempt was not saved.

The repair script is safe to run again. It creates or replaces one function,
sets its execute permissions, and asks PostgREST to reload its schema cache.
It does not delete or rewrite pond or feed rows. Supabase may show a
"destructive operations" warning because the script contains `REVOKE`;
that statement removes anonymous execute access to this function only.

If either prerequisite column in the verification result is `false`, an
earlier database migration is missing. Apply the earlier migrations in order
before retrying feed save. This repair does not install their tables or
functions.
