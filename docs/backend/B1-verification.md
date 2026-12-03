# Backend B1 verification

Date: 2 December 2026 (Asia/Karachi)

Verdict: **CONDITIONAL PASS — B1 is ready for frontend contract handoff, with the local Supabase HTTP/RLS integration test blocked by the local CLI image reference. B2 must not start until Munib approves it.**

## Environment

The repository is on branch `codex/backend-b1`, clean, and tracking `origin/codex/backend-b1`. The repository contains the backend contracts, API client, Supabase migrations, seed, tests, and documentation. Frontend directories do not yet exist, so there were no frontend files to verify.

| Item | Observed result |
|---|---|
| Node.js | v24.19.0. Meets the documented Node >=24.12 requirement. |
| npm | 11.17.0. |
| TypeScript | 5.9.3, installed from the lockfile. |
| Supabase CLI | Project-pinned 3.4.0. The executable is available through `node_modules/.bin`. |
| Docker | Client and daemon 29.9.3. Docker Desktop was started successfully. |
| PostgreSQL tools | `initdb`, `pg_ctl`, and `psql` from PostgreSQL 18.6 are available. |
| Local config | `supabase/config.toml` targets project `gas-connect-demo`, PostgreSQL 17, ports 54320–54324, and local seed `supabase/seed.sql`. |
| Environment files | No `.env` files were present. No secrets were found in frontend-owned packages. The HTTP test reads only `B1_LOCAL_ANON_KEY` from the process environment. |

## Commands executed

| Command | Result |
|---|---|
| `git status --short --branch --untracked-files=all` | Passed. Clean branch. |
| `rg --files -g '!*node_modules*'` | Passed. Repository structure inspected. |
| `npm ci --ignore-scripts --no-audit --no-fund` | Passed after stopping the local Supabase CLI process that held the Windows CLI executable. |
| `npm run typecheck` | Passed. |
| `npm test` | Passed, 5 tests and 0 failures. |
| `npm run test:db` | Passed. Fresh disposable PostgreSQL 18.6 cluster, all 3 migrations, seed replay, and 41 SQL assertions passed. |
| `npm ls --all --depth=2` | Passed. Workspace links, Zod, TypeScript, and Supabase CLI resolved. Optional non-Windows Supabase binaries are expected unmet dependencies. |
| `npx --no-install supabase db lint --schema public,app_private --fail-on error` | Passed. No schema errors. |
| `Get-ChildItem packages -Recurse ...` secret scan | Passed. No service-role or secret key references in frontend/shared packages. |
| `npm run lint` | Skipped. No lint script exists in `package.json`. |
| `npm run build` | Skipped. No build script or application build exists in B1. |
| `npm run test:contract` | Skipped. No separate script exists. Contract tests run through `npm test`. |
| `npx --no-install supabase start` | Blocked. CLI attempted `postgrest:v17.1`, which was unavailable from both `public.ecr.aws` and `ghcr.io`. |
| `node tests/supabase-http.mjs` | Skipped. It requires a healthy local Supabase HTTP stack, blocked by the PostgREST image failure. |

## Database and authorization evidence

The disposable PostgreSQL suite executed the real migrations and tested anonymous, customer, pending rider, approved rider, partner, and admin fixtures. It passed checks for private address and order isolation, ignored signup role metadata, blocked self-admin and self-approval, blocked unauthorized bid and status changes, scoped partner rows, protected private ledgers and verification records, enforced immutable history, rejected duplicate winners, enforced quote arithmetic, and prevented invalid slot and dispatch states.

The local Supabase HTTP test exists at `tests/supabase-http.mjs`. It is designed to create two synthetic Auth users, use their issued JWTs, test owner-only address access through PostgREST, and test anonymous denial. It could not run in this verification because the local PostgREST container could not be created. It must be rerun after the CLI image issue is resolved.

The hosted schema was previously applied to project `upcugwveggehycpkipkf` with the owner’s explicit approval. This verification did not mutate the hosted project.

## Defects discovered and corrected

No B1 code defects were found in the sequential rerun. The initial parallel test attempt produced temporary TypeScript and import failures because `npm ci` removed workspace links while tests were running. The test procedure was corrected to install first and run tests sequentially. The local PostgREST image failure remains an environment limitation and is recorded in `docs/issues.md` as ISSUE-010.

## Implemented versus mocked

Implemented and tested: workspace setup, Zod contracts, API adapter types, all 28 database tables, constraints, grants, RLS policies, synthetic configuration migration, append-only protections, local database harness, and contract/security tests.

Schema-only or mocked: Auth workflows beyond the local HTTP test, profile and address transport wrappers, quote and order transaction RPCs, scheduling reservation and dispatch, bidding and atomic selection, rider milestones, partner refill confirmation, customer receipt settlement, wallet and earnings posting, admin override functions, Realtime, Storage signed routes, rate limits, and production observability.

## API handshake and missing contracts

The published v0.1.0 handshake is in `docs/api-contract/README.md`. TypeScript schemas are in `packages/contracts/src/index.ts` and `packages/contracts/src/operations.ts`; adapter boundaries are in `packages/api-client/src/index.ts`. The handshake covers authentication as a prerequisite, profile and address projections, catalog and availability, order, bid, scheduling, partner confirmation, receipt, admin override, wallet, earnings, pagination, errors, and demo labels.

No signature changed during verification. No additional contract is required before frontend mock work. B2 will need to publish concrete transport behavior and idempotency/error details for authenticated profile/address operations and each implemented transactional workflow before replacing mocks.

## Beginner reproduction guide for Windows PowerShell

Run from the repository root:

```powershell
npm ci
npm run typecheck
npm test
npm run test:db
```

For schema lint, start Docker Desktop first and run:

```powershell
npx --no-install supabase start
npx --no-install supabase db lint --schema public,app_private --fail-on error
```

The local Supabase HTTP test can be run only after `supabase start` completes successfully:

```powershell
$local = npx --no-install supabase status -o json | ConvertFrom-Json
$env:B1_LOCAL_ANON_KEY = $local.ANON_KEY
node tests/supabase-http.mjs
```

The database harness creates and removes its own temporary PostgreSQL cluster. Do not point it at a hosted database. Do not use a service-role key in the browser or Expo app.

## Recommended B2 scope

Implement and verify transactional quote and order creation first, including idempotency and partner selection. Then implement slot reservation/reschedule/cancel and due dispatch. Next implement guarded rider bidding and atomic acceptance. Finish with rider/partner/customer transitions and exactly-once synthetic settlement. Add concurrent-session tests at each increment. Keep the published v0.1.0 operation names and version any required signature change.

