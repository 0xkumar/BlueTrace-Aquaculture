# AquaLedger — Production Application Monorepo

AquaLedger is a multi-role shrimp farm management platform for Farmers/Owners, Managers/Workers, Buyers, Hatcheries, and Platform Admins.

This repository implements the September 2026 product blueprint as a production-shaped codebase:

- `apps/mobile_flutter` — Android-first/iOS-capable Flutter 3.47 app for Farmer, Manager, Buyer and Hatchery roles.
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

Requires Flutter 3.47.x / Dart compatible with Flutter 3.47.

```bash
cd apps/mobile_flutter
flutter pub get
flutter test
flutter run \\
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \\
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_KEY
```

Without Supabase environment variables, the app runs in safe **demo mode** so the complete UI can be reviewed without production credentials.

### Admin

```bash
cd apps/admin_nextjs
cp .env.example .env.local
npm ci
npm run lint
npm run test
npm run build
npm run dev
```

### Supabase

```bash
supabase start
supabase db reset
supabase test db
supabase functions serve
```

Link and deploy only after reviewing `docs/SECURITY.md` and `docs/PRODUCTION_READINESS.md`.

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
