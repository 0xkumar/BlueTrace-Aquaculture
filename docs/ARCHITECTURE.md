# Architecture

## Client applications

The mobile application is one Flutter codebase with role-specific navigation and authorization-aware repositories. Farmers/Owners and Managers/Workers share the pond operation surfaces; financial widgets are permission-gated. Buyer and Hatchery roles receive separate task-oriented homes and navigation.

The Admin Console is a Next.js application optimized for desktop operational work. It uses server-side Supabase sessions, MFA-ready admin authorization, paginated tables, explicit confirmation for critical master-data changes and an audit log.

## Backend

Supabase/PostgreSQL is the system of record. The database enforces relational constraints and Row Level Security. Mobile/admin clients may optimistically calculate safe UI previews, but commitment and accounting-critical state transitions are server-authoritative through Postgres RPCs exposed by authenticated Edge Functions.

### Source-of-truth split

- Feed/application/count operational records: database is authoritative; local mobile queue may temporarily hold unsynced drafts.
- Feed rules/reference prices: versioned admin-managed master data.
- Historical costs: snapshot fields stored at transaction time.
- Buyer commitment: transactional RPC + partial unique index; one active buyer commitment per pond.
- Harvest: Farmer and Buyer submit independently; only server reconciliation can move to MATCHED/COMPLETED.
- Seed purchase: participant confirmation; critical fields become immutable after confirmation except an amendment flow.
- Notifications: database row is the in-app source of truth; push delivery is transport only.

## Offline strategy

Operational entry is local-first in the Flutter architecture. The UI exposes Saved / Syncing / Not synced. Feed/application/count commands use client-generated idempotency keys and retry. Critical deal acceptance, withdrawal, harvest finalization and seed confirmation require successful server responses and must never be presented as confirmed while offline.

## Calculations

Rules are data, not UI constants. Calculations receive a rule version from `feed_rules`, store provenance in `pond_metric_snapshots.calculation_payload_json`, and fail closed when required domain rules are absent or a count is stale.
