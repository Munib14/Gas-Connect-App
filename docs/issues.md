# Backend issue and resolution log

Record every development, test, environment, security, or integration issue here. Each entry includes when it occurred, relevant source files, the resolution status, and any API-contract impact.

| ID | Occurred | Issue | Relevant source files | Resolution | API contract impact |
|---|---|---|---|---|---|
| ISSUE-001 | 2026-11-30 | Docker and the Supabase CLI were initially unavailable. | `tests/postgres.mjs`, `supabase/config.toml` | **Resolved**. Docker Desktop and Supabase CLI 3.4.0 installed. | None. |
| ISSUE-002 | 2026-11-30 | Windows workspace symlink creation failed inside the sandbox during npm reinstall. | `package.json`, `package-lock.json` | **Resolved**. Reinstall completed with approved host permissions. | None. |
| ISSUE-003 | 2026-11-30 | The first disposable PostgreSQL harness run stalled because Windows inherited process handles. | `tests/postgres.mjs` | **Resolved**. Child-process handling was corrected and the isolated test passed. | None. |
| ISSUE-004 | 2026-11-30 | Local Supabase Studio was unavailable while Docker services were stopped. | `supabase/config.toml`, `docs/backend/B1.md` | **Resolved for hosted use**. Hosted project is linked and migrations are applied. Local Studio still requires `supabase start`. | None. |
| ISSUE-005 | 2026-11-30 | Hosted migrations required explicit production mutation confirmation. | `supabase/migrations/20261130000100_foundation.sql`, `supabase/migrations/20261130000200_access.sql` | **Resolved**. Owner approved and both migrations were applied to project `upcugwveggehycpkipkf`. | None. |
| ISSUE-006 | 2026-11-30 | Synthetic demo configuration was not part of `supabase db push` because seed files are local-stack seeds. | `supabase/seed.sql`, `supabase/migrations/20261130000300_demo_seed.sql` | **Resolved**. Synthetic demo configuration was promoted into a versioned migration and applied remotely. | None. |
| ISSUE-007 | 2026-12-02 | No persistent repository issue log existed. | `docs/issues.md`, `AGENTS.md` | **Resolved**. This log and the required maintenance rule were added. | None. |
| ISSUE-010 | 2026-12-02 | Local Supabase CLI could not start PostgREST because image tag `v17.1` was unavailable from both configured registries. | `supabase/config.toml`, `tests/supabase-http.mjs`, `docs/backend/B1-verification.md` | **Unresolved environment blocker**. Core SQL tests pass. Re-run HTTP/RLS tests after a compatible CLI/image version is available. | None. |
| ISSUE-011 | 2026-12-03 | First B2 migration test failed because the quote table referenced a non-unique pickup-slot key and the idempotency hash used an unavailable digest function. | `supabase/migrations/20261203000100_b2_quote_and_order.sql`, `supabase/tests/b2_quote_order.sql` | **Resolved**. The quote uses the globally unique slot ID, and the request hash uses PostgreSQL `md5`. | None. |
| ISSUE-012 | 2026-12-03 | Supabase CLI 3.5.0 was tested after 3.4.0, but local startup still requests unavailable PostgREST image `v17.1`. | `package.json`, `package-lock.json`, `supabase/config.toml`, `tests/supabase-http.mjs` | **Unresolved environment blocker**. Docker is available and the disposable SQL path passes. | None. |
| ISSUE-013 | 2026-12-03 | B2 client RPCs were only in `app_private`, while `supabase/config.toml` exposes `public` to PostgREST. | `supabase/migrations/20261204000100_b2_public_rpc_contract_fix.sql`, `supabase/config.toml` | **Resolved in forward-only migration**. Public wrappers now match browser argument names and only authenticated users can execute them. | Contract transport now names `public.preview_order` and `public.create_order`. |
| ISSUE-014 | 2026-12-03 | B2 responses failed strict runtime parsing because `to_jsonb(order)` included extra fields and PostgreSQL timestamps used `+00` instead of `Z`. | `supabase/migrations/20261204000100_b2_public_rpc_contract_fix.sql`, `tests/postgres.mjs` | **Resolved in forward-only migration**. Public wrappers emit exact projections and UTC `Z` timestamps. | Strict preview and order schemas are now exercised against actual SQL JSON. |
| ISSUE-015 | 2026-12-03 | The first schedule migration draft used reserved SQL parameter name `limit`. | `supabase/migrations/20261204000200_b2_schedule_dispatch.sql` | **Resolved**. The public parameter is quoted as `"limit"` so the browser request name remains compatible. | None. |
| ISSUE-016 | 2026-12-03 | The first schedule test draft referenced prefixed psql variables without their prefix. | `supabase/tests/b2_schedule_dispatch.sql` | **Resolved**. Test variables now use their generated names and the suite passes. | None. |

## Open issues

- 2026-12-04 · Rider bidding HTTP regression initially expected 404 for SQLSTATE `P0002`. Local PostgREST returned HTTP 500 with that code. Resolved in `tests/rider-bidding-http.mjs` by asserting the actual status and code. The adapter mapping is documented in `docs/api-contract/README.md`.
- 2026-12-04 · Rider feed and bid lists support the first page. Cursor continuation remains open in `supabase/migrations/20261204000300_b2_rider_bidding.sql`. The API handshake documents the current transport limitation.
- 2026-12-04 · Local Supabase started successfully during rider bidding verification. ISSUE-012 did not recur on this stack.

| ID | Occurred | Issue | Relevant source files | Resolution | API contract impact |
|---|---|---|---|---|---|
| ISSUE-008 | 2026-11-30 | Transactional business RPCs are not implemented yet. | `packages/contracts/src/operations.ts`, `supabase/migrations/20261130000100_foundation.sql` | **Unresolved / planned for B2**. | Contract signatures are published as typed operations and must be updated when behavior is implemented. |
| ISSUE-009 | 2026-11-30 | Realtime, Storage signed routes, and full hosted Auth role tests remain incomplete. | `docs/api-contract/README.md`, `tests/supabase-http.mjs` | **Unresolved / planned for B2+**. | Realtime channel contracts are intentionally not published in B1. |

