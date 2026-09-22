# Daily feed-entry protocol

Each pond starts with four empty feed sessions. Enter kilograms in a row and
tap the circle at the right of that row to save it; it changes to a green tick.
Today's total updates while quantities are typed, including before the row is
ticked, so the farmer can check the planned total.

Additional sessions are optional. A Feed 5 or later row has a delete button.
Removing it always asks for confirmation with **Cancel** and **Remove**.

New sessions can be added only on their feeding day. A saved session can be
corrected or removed for 48 hours from its original entry time. After that,
the quantity and delete action are locked. The same checks run in demo storage
and the `record_feed` / `delete_feed` Supabase functions; changing the client
clock or calling the database directly cannot bypass the live rule.

Deploy `202609200002_feed_session_corrections.sql` with the mobile release.
