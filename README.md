# AquaLedger — Production Application Monorepo

AquaLedger is a multi-role shrimp farm management platform for Farmers/Owners, Managers/Workers, Buyers, Hatcheries, and Platform Admins.

This repository implements the September 2026 product blueprint as a production-shaped codebase:

- `apps/mobile_flutter` — Android-first/iOS-capable Flutter app for Farmer, Manager, Buyer and Hatchery roles.
- `apps/admin_nextjs` — Next.js 16.3 web Admin Console.
- `supabase` — PostgreSQL schema, Row Level Security, RPCs, seed data, Edge Functions and database tests.
- `packages/domain_rules` — deterministic, testable calculation helpers and cross-platform fixtures.
- `docs` — architecture, security, UI/UX system, test strategy, deployment and production-readiness notes.
- `preview` — the high-fidelity interactive design reference used to align implementation.

## Important production boundary

The software architecture, UI, authorization model, database constraints, audit trail, offline strategy, server-authoritative deal/harvest flows, CI and test scaffolding are implemented here. **Production deployment still requires:**

1. Real Supabase/Vercel/FCM/Sentry secrets and projects.
2. Domain-owner sign-off for the unresolved aquaculture rules explicitly called out by the source blueprint (complete Vannamei/Tiger feed rules, final FCR convention, feed averaging policy, seed pricing unit, harvest grading/payment details).
3. Real-device QA, penetration/access testing, backup-restore rehearsal, beta feedback, App Store/Play Store configuration and legal/support content.

No repository can truthfully manufacture those approvals or credentials. `docs/PRODUCTION_READINESS.md` is the release gate checklist.

## Local setup

### Mobile

CI uses Flutter 3.44.3 and its bundled Dart SDK, matching the SDK used to validate the current lockfile. Use the same Flutter version for release validation.

```bash
cd apps/mobile_flutter
flutter pub get --enforce-lockfile
flutter test
flutter run \\
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \\
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_KEY
```

Without Supabase environment variables, the app runs in safe **demo mode** so the complete UI can be reviewed without production credentials.

### Admin

```bash
cd apps/admin_nextjs
nvm use
cp .env.example .env.local
npm ci
npm run lint
npm run test
npm run build
npm run dev
```

### Supabase

For SQL Editor installation, use the [18 December 2026 database setup guide](release/BlueTrace-database-setup-guide-2026-12-18.md). It provides one combined upgrade for the existing manually updated project and a separate final setup for a new project. Retain the migration files as history; do not replay them against the hosted project without aligning its migration history.

The current isolated database verification is `python3 scripts/test-database-consolidation.py` (Docker, cached `postgis/postgis:17-3.5`). It checks both consolidated installation paths with current workflow suites. Historical SQL fixtures and the older pond database shell runner retain their original migration-stage assumptions.

The following commands reset a local development database:

Use Supabase CLI 2.117.0, matching CI.

```bash
supabase start
supabase db reset
supabase test db
supabase functions serve
```

Link and deploy only after reviewing `docs/SECURITY.md` and `docs/PRODUCTION_READINESS.md`.

## Dependency maintenance

Direct package versions are pinned to the existing lockfile resolutions. Commit
`apps/mobile_flutter/pubspec.lock` and `apps/admin_nextjs/package-lock.json` with
every dependency change. CI uses locked installs: [npm ci](https://docs.npmjs.com/cli/commands/npm-ci/)
and [flutter pub get --enforce-lockfile](https://dart.dev/tools/pub/cmd/pub-get#--enforce-lockfile)
fail when the manifest and lockfile disagree instead of silently resolving new versions.
Node is selected from `apps/admin_nextjs/.nvmrc`; Flutter and Supabase CLI versions
are fixed in `.github/workflows/ci.yml`. Edge Functions pin the Supabase SDK to
the same version as the admin app; their indirect dependencies are not locked yet.

Review dependency updates regularly and prioritize security fixes. Change one
package family at a time on a branch, update its exact version and lockfile
together, then review the lockfile diff. For Flutter, run `flutter pub get`
without `--enforce-lockfile` only while intentionally updating dependencies.
For the admin app, use `npm install --save-exact package-name@version` (add `-D`
for development tools). Keep React and React DOM aligned, and update the Edge
Functions SDK pin when updating the admin Supabase SDK.

Before merging an update, run the CI checks: repository tests and validation,
Flutter analysis and tests, admin lint/tests/production build, and Supabase
database tests. For Flutter or native-plugin updates, also build Android/iOS on
the appropriate platforms and smoke-test login, saved data, image picking, and
external links on a device. Do not delete lockfiles or use `--force` or
`--legacy-peer-deps` to bypass a dependency conflict; investigate it first.

## Architecture guarantees

- Pond-first, low-friction farmer UX.
- Large accessible targets and explicit status labels.
- Offline/local drafting for operational farm records; critical financial/commitment actions require server confirmation.
- Historical price snapshots are immutable inputs to historical costs and transactions.
- Postgres RLS + least-privilege grants on exposed tables.
- Server-side transactional locks for the one-active-buyer commitment rule.
- Independent Farmer/Buyer harvest submissions and reconciliation.
- Audit history for critical changes.
- Admin MFA expected at deployment.
- Estimated and recorded/actual values are explicitly distinguished.

See `docs/ARCHITECTURE.md` for details.

Running cycle/pond editing and shared farming records are documented in
[`docs/CYCLE_EDITING_AND_SHARING.md`](docs/CYCLE_EDITING_AND_SHARING.md), including
database update order and access boundaries.
