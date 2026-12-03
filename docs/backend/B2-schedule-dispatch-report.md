# Backend B2 increment 2 report — scheduled availability and dispatch

Date: 4 December 2026 (Asia/Karachi)

## Scope completed

- Public `list_pickup_availability` wrapper with strict `page(PickupSlot)` output.
- Customer-only future slot filtering by enabled Karachi zone, active cylinder support, capacity, and local date.
- Public scheduled reschedule operation with deterministic old/new slot lock order.
- Atomic reserve-new and release-old capacity changes.
- Pre-dispatch-only scheduled rescheduling.
- Public scheduled cancellation with exactly-once capacity release.
- Server-only due dispatch function. It is not executable by anonymous or authenticated browser clients. A `service_role` grant is added only when that role exists.
- Dispatch transitions due orders from `scheduled` to `bidding_open`, sets `dispatched_at`, bounds `bid_closes_at` by the pickup window, writes one event, and is repeat-safe.

## Files

- `supabase/migrations/20261204000200_b2_schedule_dispatch.sql`
- `supabase/tests/b2_schedule_dispatch.sql`
- `tests/postgres.mjs`
- `docs/api-contract/README.md`
- `docs/issues.md`

## Verification

`npm run test:db` passed on a fresh disposable PostgreSQL 18.6 cluster. It applied all six migrations, replayed seed data twice, ran B1 security tests, ran B2 quote/order tests, parsed actual preview and order JSON through strict Zod schemas, parsed availability through strict `PickupSlot` pagination, and verified authenticated availability, rescheduling, cancellation, capacity release, dispatch, dispatch retry, and anonymous/internal RPC restrictions.

`npm run typecheck` and `npm test` passed after the preceding B2 remediation. The local Supabase HTTP test remains blocked by the unavailable PostgREST `v17.1` image. No hosted project mutation was performed for these migrations.

## Frontend readiness

PWA clients may call the public wrappers through the configured `public` PostgREST schema using an authenticated Supabase session. Internal helpers remain inaccessible to browser roles. Availability, reschedule, and cancellation responses follow the published adapter shapes once the transport adapter maps RPC errors into standard error codes. Realtime notifications and browser HTTP execution remain pending.

## Next milestone

Implement bounded rider feed and bidding, then atomic customer bid acceptance. Keep settlement and rider location separate until the complete order lifecycle is tested.

