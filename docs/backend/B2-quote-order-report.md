# Backend B2 increment report — quote and order creation

Date: 3 December 2026 (Asia/Karachi)

## Previous milestone

B1 was a conditional pass. The repository foundation, typed v0.1.0 contract, database schema, RLS/grants, synthetic configuration, and disposable PostgreSQL security tests were complete. Local Supabase HTTP testing remains blocked by the unavailable PostgREST `v17.1` image. No frontend-owned code was changed. CLI 3.5.0 was tested after 3.4.0 and has the same image blocker.

## Newly implemented

This increment implements only quote preview and transactional order creation.

- Authenticated customer-only quote preview.
- Enabled Karachi demo-zone validation using the saved address coordinates.
- Nearest approved, active, demo partner selection with an active cylinder tariff.
- Server-owned refill tariff, bid bounds, commission policy, quote expiry, partner and policy snapshots.
- ASAP order creation directly in `bidding_open`.
- Scheduled order creation in `scheduled`, with future-window, notice, horizon, configured-hours, and capacity validation.
- Scheduled slot capacity increment under a row lock.
- Address and partner snapshots on the order.
- Append-only `order_created` event.
- Idempotent order creation. An identical retry returns the original result. Reuse of a key with a different quote or payment method conflicts.
- Narrow authenticated RPC permissions. Private quote and ledger tables remain inaccessible to clients.

## Modified files

- `supabase/migrations/20261203000100_b2_quote_and_order.sql`
- `supabase/tests/b2_quote_order.sql`
- `tests/postgres.mjs`
- `packages/contracts/src/operations.ts`
- `docs/api-contract/README.md`
- `docs/issues.md`
- `docs/backend/B2-quote-order-report.md`

## Tests executed

| Test | Result |
|---|---|
| `npm run typecheck` | Passed after the final B2 contract edit. |
| `npm test` | Passed after the final B2 contract edit, 5 tests and 0 failures. |
| `npm run test:db` | Passed after the B2 migration and test changes. It applies all four migrations to a fresh PostgreSQL 18.6 cluster, replays the seed twice, and runs the foundation plus B2 assertions. |
| B2 SQL assertions | Passed. Covered authenticated customer access, missing address, outside-zone rejection, ASAP `bidding_open`, scheduled `scheduled`, slot reservation, idempotent retry, and anonymous RPC denial. |
| Local Supabase HTTP/PostgREST | Not run. CLI 3.5.0 still cannot obtain PostgREST image `v17.1` from the configured registries. |
| Hosted Supabase | Not changed in this increment. Applying the new migration remotely requires explicit owner approval. |

## PWA compatibility

The RPCs use Supabase Auth identity and return JSON suitable for browser clients. No service-role key, native API, Capacitor dependency, or background GPS behavior was added. CORS, browser JWT integration, and HTTP execution remain unverified until the local PostgREST image issue is resolved.

## Implemented versus remaining

Implemented in B2: quote preview and order creation. Remaining: availability endpoint, schedule reschedule/cancel, due dispatch, rider eligibility and bids, atomic selection, lifecycle transitions, partner refill, customer receipt, synthetic settlement, notifications, location, admin operations, Realtime and full HTTP/RLS verification.

## Frontend handoff

Frontend can mock `preview_order` and `create_order` using the existing v0.1.0 schemas. The contract now records these two operations as implemented and documents the RPC argument order and behavior. Do not replace mocks for later operations yet.

## Recommended next milestone

B2 increment 2 should implement availability projections, deterministic scheduled reschedule/cancel, and idempotent due dispatch with a separate concurrency test. It should not combine rider bidding or settlement into that increment.

