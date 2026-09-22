# Security model

1. RLS is enabled on every exposed business table.
2. Grants are revoked before explicit least-privilege grants are restored.
3. Admin checks occur server-side/database-side; no client boolean grants privilege.
4. Supabase secret/service keys never belong in Flutter or browser bundles.
5. Critical commitment RPCs are `SECURITY DEFINER` with a pinned `search_path`, participant checks, row locks/advisory locks, and audit entries.
6. Historical price/cost snapshots prevent later master-data edits from rewriting history.
7. Admin MFA is a deployment gate.
8. OTP/SMS rate limiting, bot/abuse controls and provider configuration must be enabled in the production Supabase/Auth project.
9. Sentry/analytics must scrub farm financial and personal data; do not send raw pond records as event properties.
10. Backups, point-in-time recovery, restore rehearsals and incident runbooks are release requirements.

## Security review before launch

Run RLS adversarial tests for each role, verify `anon` cannot read business tables, attempt cross-farm/cross-buyer/cross-hatchery access, fuzz every Edge Function input, verify active-deal races with concurrent requests, and test harvest/seed revision paths.
