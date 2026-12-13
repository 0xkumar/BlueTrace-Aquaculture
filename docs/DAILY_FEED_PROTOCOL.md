# Daily feed-entry protocol

Each pond starts with four empty feed sessions. Enter kilograms in a row and
tap the circle at the right of that row to save it; it changes to a green tick.
Today's total updates while quantities are typed, including before the row is
ticked, so the farmer can check the planned total.

Additional sessions are optional. A Feed 5 or later row has a delete button.
Removing it always asks for confirmation with **Cancel** and **Remove**.

New sessions can be entered for an earlier day in the active cycle, including
yesterday, as long as the date is not in the future and a feed price was effective
on that date. A saved session can be corrected or removed for 48 hours from its
original entry time. After that, the quantity and delete action are locked.
These rules run in demo storage and the `record_feed` / `delete_feed` Supabase
functions; changing the client clock cannot bypass the live rule.

Deploy `202609280001_backdated_feed_and_sodium.sql` with the mobile release.
