# Production Readiness Gate

AquaLedger is **production-shaped**, not honestly deployable as a finished commercial system until every item below is satisfied in the target infrastructure and by the product/domain owner.

## Gate A — Domain sign-off
- [ ] Domain Rules v1 approved by aquaculture experts and product owner.
- [ ] Vannamei/Tiger feed rule tables loaded and versioned.
- [ ] Feed averaging and FCR conventions approved.
- [ ] Seed pricing/harvest grading/payment rules approved.

## Gate B — Infrastructure
- [ ] Production Supabase project created in the intended region.
- [ ] Auth SMS provider, rate limits and abuse controls configured.
- [ ] FCM APNs/Android credentials configured.
- [ ] Vercel production project and DNS configured.
- [ ] Sentry/analytics projects configured with PII scrubbing.
- [ ] Backup/PITR policy enabled and restore rehearsal completed.

## Gate C — Security
- [ ] RLS test matrix passes for Farmer Owner, Manager, Worker, Buyer, Hatchery, Admin and anonymous roles.
- [ ] External penetration/access review completed.
- [ ] Admin MFA enforced.
- [ ] Secret scanning and dependency audit clean.
- [ ] Deal race-condition and idempotency tests pass under concurrency.

## Gate D — Quality
- [ ] `flutter analyze` and `flutter test` pass on Flutter 3.47.x.
- [ ] Android low-cost device QA passes in bright-light / weak-network scenarios.
- [ ] iOS QA passes.
- [ ] Admin lint/unit/e2e/build passes on Next.js 16.3.x.
- [ ] Supabase migrations reset cleanly and DB tests pass.
- [ ] Accessibility audit passes target contrast, focus order, text scaling, labels and 44–48 logical-pixel hit targets.
- [ ] Offline feed/application/count drafts recover after process/network interruption.
- [ ] Notifications deep-link to the correct authenticated entity.

## Gate E — Business/legal/operations
- [ ] Privacy policy, Terms, support process and account deletion published.
- [ ] App Store/Play Store disclosures complete.
- [ ] Admin/support runbooks and incident contacts tested.
- [ ] Beta farmers/buyers/hatcheries have completed workflow acceptance.

Only after all gates are satisfied should the production environment be promoted to public launch.
