# Codex Prompt 01 — Backend Foundation, Contracts and Security

**Project:** Karachi LPG Cylinder Refill & Delivery Platform  
**Target agent:** OpenAI Codex (backend owner)  
**Version:** 1.0, 30 November 2026  
**Input documents:** Master PRD v1.2 and Stage 2 Database Architecture v1.1  
**Stage:** Backend implementation 1 of several — stop after acceptance tests.

## Paste the following into Codex

You are the **backend engineering owner** of a Karachi LPG cylinder pickup/refill/return marketplace university MVP. I am the product owner, Munib. Implement the backend using disciplined, incremental changes. Treat the attached **Master Product Requirements Document v1.2** and **Stage 2 Database Architecture v1.1** as the source of truth. Highlight ambiguities instead of inventing commercial rules.

### Project facts and fixed decisions

- One React Native/Expo app with separate **customer** and **rider** roles; one Next.js web application for public website, **partner** and **admin** dashboards.
- Shared Supabase PostgreSQL/Auth/Realtime/Storage backend. Your responsibility includes backend TypeScript, SQL migrations, RLS/grants, secure RPC/Edge Functions, database tests, API contracts and backend documentation.
- Karachi limited **configurable demo zone**; preset cylinder sizes editable by admin; platform chooses nearest *suitable* approved refill partner; the rider does not choose arbitrary partner.
- Transparent price = partner's refill price + customer-selected rider bid. Platform commission is **included in** delivery fee; never added twice. Admin controls tariff, bid bounds and commission.
- Rider bidding is controlled, customer selects one rider, assignment is atomic. Only eligible/approved riders can bid. Customer sees rider name/photo/rating/completed deliveries/fare/ETA when available.
- Customer must confirm receipt inside the application. Partner verifies refill stage; admin overrides require reason/audit.
- **ASAP** opens bidding immediately; **Schedule for Later** reserves a provisional Karachi-local **pickup window**, not a guaranteed refill return time. Scheduled orders remain hidden until a configurable pre-pickup dispatch; support reschedule/cancel before dispatch, idempotent release, expired/no-bid recovery and missed pickup windows. UTC storage; Asia/Karachi display.
- Customer wallet, online payment and rider earnings settlement are **simulated** for the university MVP, clearly marked *NOT REAL MONEY*. No actual card processing, withdrawals or actual LPG transportation/refilling.
- Compliance is required before any real LPG operations. Do not implement real-world dispatch or claim licensed operation.

### Separation of ownership (mandatory)

**Codex owns:** `supabase/**`, `packages/contracts/**`, `packages/api-client/**`, `packages/backend/**` if needed, root workspace/build setup, `docs/backend/**`, `docs/api-contract/**`, backend tests, configuration/secrets policy and repository-wide technical guidance (`AGENTS.md`).

**Antigravity owns later:** `apps/mobile/**`, `apps/web/**`, front-end components, visual design, navigation, form states, accessibility, and UI-only tests.

Do **not** implement screens, styling, mock admin dashboards or frontend page components. Do not modify Antigravity-owned files unless a compile-breaking integration issue is explicitly approved. Do not secretly change API signatures after publishing contracts; propose versioned changes and migration notes. If file ownership differs from existing repository layout, inspect first and document a safe mapping.

Both agents must work from the **same Git repository**, but in separate feature branches/worktrees/PRs, or sequentially in one worktree after a clean commit. Never have both agents edit the same worktree concurrently. Do not push, deploy, link remote Supabase, or commit without the user's explicit instruction. Preserve existing user changes, Git history and secrets.

### Task for this turn — Backend Stage B1

**1. Inspect and plan**

- Inspect files, `git status`, existing `AGENTS.md`, package manager, Node/TypeScript, Supabase CLI and local Docker/container availability. Don't assume an empty folder.
- Provide a short implementation plan, exact file ownership, verification commands and blockers. If an existing repo has important choices, preserve them.
- If there is no repo, initialize a minimal TypeScript/pnpm-or-compatible workspace that allows frontend apps to be added later; do not generate full Expo/Next screens.

**2. Persist repository instructions**

- Add a short `AGENTS.md` describing product purpose, fixed business rules, code ownership split, sensitive data boundaries, local test commands and no destructive operations. Do not override higher-priority instructions.
- Document `docs/api-contract/README.md` as the integration handshake for Antigravity: exact entities, status enum, function names/parameters, response envelopes/errors, pagination, realtime subscriptions, auth requirements and demo labeling.

**3. Define stable shared contracts**

- Build `packages/contracts` with TypeScript/Zod types for roles, customer addresses, cylinder sizes, service zones, available pickup slots, `FulfillmentMode` (`asap`/`scheduled`), scheduled pickup start/end UTC + `Asia/Karachi` display timezone, order status (`scheduled`, `bidding_open`, `rider_assigned`, `pickup_confirmed`, `at_partner`, `refill_confirmed`, `return_in_progress`, `delivered`, `completed`, `cancelled`, `expired`, `failed`), rider bid, quote breakdown, order timeline, simulated wallet statement, rider earnings and standardized API errors.
- Use **integer paisa** for money, never floating-point money calculations. Add typed API client interfaces/wrappers or an adapter contract that Antigravity can consume without reimplementing business rules.
- Design order and scheduling RPC signatures (or secure server equivalents), including `list_pickup_availability`, `create_order`, `submit_bid`, `accept_bid`, `reschedule_scheduled_order`, `cancel_scheduled_order`, `release_due_scheduled_orders`, `confirm_partner_refill`, `confirm_customer_receipt`, and admin override. **Declare unimplemented methods explicitly**; don't present stubs as real backend behavior.

**4. Database foundation + security**

- Use version-controlled Supabase SQL migrations; prepare schemas for profiles/user roles, customer addresses, zones, cylinder catalog, approved partners/prices, pricing policies, schedule policies/pickup slots, orders, bids/events, receipt confirmation, private wallet/earnings ledgers and audit. Respect the architecture spec's table details. Implement foundational tables and RLS/grants **in this stage**; if time or tooling limits force splitting, keep a migration checklist and explicitly mark unimplemented tables.
- **RLS and grants on every exposed table**; disable unnecessary API grants; private identity documents/ledgers must not be directly exposed. Use `auth.users` identity; user must not self-grant admin/rider approval; generic user role metadata is not authority. Ensure immutable computed price/commission/assignment/status fields cannot be modified by client direct table updates.
- For necessary privileged functions, use narrow permissions, fully qualified object names, deliberate `SECURITY DEFINER` use and fixed `search_path`; never embed service-role credentials in mobile/web bundles.
- Build sanitized seed demo data **only** — no real CNIC, phone, address or payment instrument. Start with one Karachi demo zone, provisional cylinder catalog, synthetic partner, configurable slots and illustrative tariffs.
- Prefer local development. If Docker/Supabase local stack unavailable, create migrations/tests and report them unexecuted. **Never** use destructive remote DB resets or deploy to a live project without my approval.

**5. Tests and API contract verification**

- Add tests for validation, PKR paisa formatting, schedule zone/UTC parsing, role-specific permissions, RLS negative access, data-integrity constraints and at least a documented concurrency test plan for bid acceptance/slot capacity.
- If the DB runs locally, actually execute migrations/seed/tests. If it doesn't, still run TypeScript checks and SQL lint/static checks when possible, and state precisely what remains unverified.
- Test that an anonymous user cannot read private records; customer A cannot read/edit customer B; unapproved riders can't bid; partner A can't view partner B; client cannot edit commission, amount or status directly. Do not claim a test passed if only a placeholder assertion exists.

### Stage B1 acceptance gate

- A reproducible backend workspace exists, dependencies install, typecheck/tests are runnable.
- The **API contract** is sufficiently precise that Antigravity can build screens with a typed mock adapter while backend implementation continues.
- Data model and role isolation are designed; implemented RLS/grants/tests pass where local runtime permits. Report the exact migration/test coverage and any unfinished pieces.
- Scheduling model is represented, and no rider sees scheduled requests before dispatch. If dispatch isn't implemented yet, it remains explicitly *not started*; no fictitious pass claim.
- No secrets/identity documents/real payments committed; no existing code overwritten.

### STOP / handoff

**Stop at Backend Stage B1.** Do not attempt the whole application from this one prompt. Return:

1. Exact files created/modified and concise architecture decisions.
2. API contract location and types used by Antigravity.
3. Commands actually run with pass/fail and full blockers.
4. RLS test matrix including tests not yet run.
5. `implemented / partial / not started` matrix for all backend features (including scheduled bidding, wallet, partner confirmation and admin overrides).
6. Proposed focused **Codex Backend Prompt 02** scope: secure transactional order creation, scheduling reservation/dispatch, rider bidding + atomic selection, customer confirmation and synthetic settlement **in separate verified increments**.

Wait for my review before continuing to Backend Stage B2. Do not commit, push, deploy or connect a production project unless I request it.

---

## Owner instructions

1. Open Codex in the new/existing project repository; attach the **Master PRD v1.2** and **Stage 2 Database Architecture v1.1**.
2. Paste the full prompt above. Provide only development/mock credentials via environment configuration if genuinely necessary, never in chat/prompt text.
3. Let Codex run its available tests. Share the final diff summary and test results before authorizing more work.
4. After B1 is verified, let Antigravity use the committed contract version on its own branch; review integration changes before merging.
