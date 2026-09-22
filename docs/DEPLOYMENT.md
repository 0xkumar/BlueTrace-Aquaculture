# Deployment

## Environments
Maintain independent Development, Staging and Production Supabase/Vercel/FCM/Sentry projects. Never point local development at production.

## Database
1. Review migration in PR.
2. Run `supabase db reset` and `supabase test db` locally/CI.
3. Deploy to staging and execute integration smoke tests.
4. Back up production and apply migration through the approved release workflow.

## Admin
Build with immutable environment configuration. Use Vercel Preview for pull requests, Staging for integration, then promote an already-tested build artifact to Production.

## Mobile
Pin Flutter 3.47.x in CI, build signed Android App Bundle/iOS archive from a protected release branch/tag, and use staged Play Store/App Store rollout with crash monitoring.
