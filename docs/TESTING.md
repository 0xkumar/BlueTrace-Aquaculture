# Test strategy

## Mobile
- Unit: calculations, validators, offline command serialization, role permissions.
- Widget: pond card states, Daily Records cumulative feed, stale count warning, buyer/hatchery availability labels, harvest mismatch rows.
- Integration: auth/onboarding, offline-to-online sync, one-active-deal handling, seed-to-pond handoff.

## Database/backend
- pgTAP schema/RLS tests under `supabase/tests`.
- RPC transaction tests including concurrent deal attempts.
- Edge Function auth/input/error tests.
- Historical snapshot regression tests.

## Admin
- Unit/component tests for table filters, confirmation dialogs and form validation.
- E2E for master price/rule changes, review moderation, feature flags and audit inspection.

## Release
Use staging with production-equivalent RLS, Auth, Edge Functions and notifications. Run restore, security and low-connectivity drills before release.
