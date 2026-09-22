# BlueTrace buyer approval and harvest desk

## Protocol

1. Buyer signs in with OTP and submits business details and a valid mobile number.
2. Admin opens **Buyer applications** and approves or rejects with a reason.
3. Farmers see **Harvest help**, not buyer contacts or count-wise buyer prices. **Call BlueTrace** dials **+91 9912744675**. Their own pond count and biomass records are unchanged.
4. Admin takes the farmer's call and opens **Harvest desk**. Select the existing farm/pond, enter the reported count, estimated biomass and date, and select approved buyers (or select all). Farm, pond and species are filled from the saved pond.
5. Each selected buyer receives an invitation and a separate private conversation with BlueTrace. Buyers submit a message with an optional price per kg. Include payment and transport terms before confirming.
6. Admin compares latest quotes, sorted highest first, and explicitly confirms one. This is a manual business decision, not an automatic highest-price auction.
7. All invited buyers see **Completed** and the confirmed price. Only the selected buyer sees **Your offer was selected**. No competing buyer can read the award record, another buyer's identity, or another private conversation.

**Completed means the offer is allocated, not that physical harvesting or payment has finished.** BlueTrace coordinates collection outside the quote workflow. Closed conversations are read-only. An open offer may be cancelled by admin.

## Deployment

Apply `supabase/migrations/202609190001_buyer_approval_harvest_desk.sql` after the existing migrations, then deploy the updated admin and Flutter apps together. Do not run the test bootstrap on a real Supabase database.

The migration preserves existing business/history records. All non-suspended existing buyers enter the approval queue because the old schema allowed client updates to verification status. Legacy direct farmer/buyer trading RPCs are disabled; legacy transaction records are retained. Old clients must be updated.

Phone validation is performed in Flutter and in the buyer submission RPC. Ten-digit Indian mobiles are normalized to +91; other countries require a country code. This checks format, not ownership of the business contact number. Sign-in uses the existing OTP mechanism.

The new tables are protected with row-level security. Only admin RPCs publish, cancel or confirm offers. Confirmation locks the opportunity and saves an immutable accepted-price snapshot, preventing two winners. Direct client writes are not granted. The shared opportunity contains the winning price but no winning buyer ID; the award table is admin-only.

Chat is text-only, with foreground polling (5 seconds for conversations and admin; 10 seconds for buyer offers), not background push messaging. Invitations and completed outcomes are also saved in the existing notifications table. No new paid chat provider is required. Avoid putting farmer phone numbers or unnecessary personal information in broadcast details.

## Demo versus live

The APK built without Supabase settings is a local demo. Buyer approval can be simulated using the clearly labelled demo button, and sample harvest invitations show open/completed states. Demo messages stay on that device. The admin demo shows sample quotes with mutation controls disabled; it does not approve mobile demo applications or deliver messages between devices.

For a real multi-device test, configure the same Supabase project for Flutter and admin and sign in with a genuine admin account. The migration has been tested locally; it is not automatically applied to a hosted project.

## Verification

- Flutter: `flutter analyze` and `flutter test`.
- Admin: `npm test`, `npx tsc --noEmit`, `npm run build`.
- Database: apply all migrations to a disposable Postgres/PostGIS database with `tests/database/bootstrap.sql`, then run `supabase/tests/buyer_harvest_smoke.sql` using psql with `ON_ERROR_STOP=1`.
- The smoke test exercises invalid phones, self-approval denial, rejection/resubmission, private chats, farmer privacy, pending-buyer exclusion, confirmed-price visibility, award secrecy, closed-offer writes and duplicate confirmations.
