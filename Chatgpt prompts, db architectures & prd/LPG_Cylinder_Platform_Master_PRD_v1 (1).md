# Master Product Requirements Document (PRD)

**Product:** LPG Cylinder Refill & Delivery Platform (working name)  
**Version:** 1.2 — scheduled-pickup requirements plus Codex/Antigravity engineering ownership  
**Date:** 30 November 2026  
**Owner:** Munib, entrepreneurship-course project  
**Initial operating market:** Karachi, Pakistan  
**Primary delivery target:** functional university demonstration in approximately 14 days  
**Status:** planning finished enough to begin implementation; **no existing working application asserted**

## 1. Executive summary

The platform connects Karachi households that need their existing LPG cylinders refilled with eligible independent delivery riders and approved LPG refill partners. Customers request pickup, see a transparent refill/delivery quote, compare controlled rider bids, select a rider, follow order progress and complete a simulated or cash-on-delivery transaction. The platform earns a commission **included within the delivery fee**. The rider transports the cylinder to the platform-assigned authorized refill partner and returns it to the customer. The initial demonstration uses simulated logistics and funds; real LPG transport, refill and funds custody are out of scope until necessary licensing, safety, insurance, payment-provider and legal arrangements are validated.

### Locked decisions

- **Karachi** is the intended initial launch city. Actual service neighborhoods remain to be chosen; the demo uses a configurable Karachi test zone.
- **One React Native + Expo app** with separate customer and rider roles; role-specific navigation and permissions. A person with both roles should have explicit account-role switching, or separate accounts if time is tight; never silently grant rider privileges.
- **Customer wallet and rider earnings ledger, both simulated** in the MVP. No real stored value, top-ups, withdrawals or electronic fund transfers.
- **Scheduled pickup is an MVP feature:** customer selects **ASAP** or **Schedule for Later**, specifying a pickup time window; cylinder **return time is estimated, not reserved or guaranteed**. Scheduling rules and slot availability are configurable by admin.
- Partner, admin and website are web applications; one shared backend.
- Customer-approved features: Google/Facebook/email sign-up intent, preset cylinder sizes, saved/map addresses, transparent pricing, controlled rider bidding and comparison, rider profile/ETA, tracking, COD and future online payments.
- Rider-independent onboarding; approved-partner assignment by system; partner confirmation; admin automated management plus manual override; anti-bypass order records.
- Premium, minimalist, clear customer UX.
- **Development ownership:** OpenAI **Codex owns all backend engineering** (Supabase migrations, RLS, Auth/business functions, pricing, scheduling dispatch, bidding, financial simulation, tests, typed contracts); Google **Antigravity owns all frontend engineering** (Expo customer/rider screens, Next.js partner/admin/public website, visual design and UI tests). Shared API contracts are authored and versioned by Codex; both agents work on isolated branches or sequentially in one clean worktree.

### Product success definition

A demonstrator can log in as a customer; select cylinder and address; obtain a quote; create an order; log in as a rider and submit a valid offer; select that offer as the customer; follow pickup/refill/return status; confirm through the partner dashboard; complete delivery; inspect simulated customer wallet or COD record, rider earnings and platform commission; and see/reconcile the same order in the admin dashboard. All events persist in the database across refreshes and roles.

## 2. Scope terminology

| Mark | Meaning |
|---|---|
| **MVP** | Must be functional for the university demonstration (may be explicitly simulated). |
| **Stretch** | Implement only after the core end-to-end journey passes tests. |
| **Future** | Commercial launch/scale feature, not promised for two weeks. |
| **External dependency** | Needs credentials, legal arrangements, payment provider, regulatory validation or third-party approval. |

**Important:** A working screen is not equivalent to a working feature. Each MVP feature must store/read correct database state, obey permissions and pass an acceptance test. Any simulated element must be visibly labeled *Demo / Simulated*.

## 3. Personas and permissions

| Role | Primary abilities | Prohibitions |
|---|---|---|
| Customer | Own profile/addresses, quote, create/cancel eligible own order, browse bids, select rider, follow own order, wallet test transactions, history | Cannot access other customers' orders, all rider documents, partner price controls or admin features |
| Rider | Apply, upload restricted verification data, change availability after approval, see eligible requests, bid, perform only assigned order milestones, inspect own earnings | Cannot assign arbitrary partner, set refill price, see full details of unassigned customer data, edit commissions |
| Partner operator | See orders assigned to own partner, verify order reference, confirm service/price and handoff | Cannot see unrelated partners/customers, independently reassign rider or edit financial ledger |
| Administrator | Approve/suspend riders, manage partners/catalog/service area, view/support orders, force transitions with audit, configure bid/commission policies, financial reconciliation | Must not alter past financial entries without compensating adjustment and audit trail |

Role checks must run on the backend via Supabase Row-Level Security (RLS), not merely by hiding buttons.

## 4. Core customer experience

| ID | Feature / behavior | Scope | Acceptance |
|---|---|---|---|
| C01 | Email/password registration, login, logout, session persistence | **MVP** | A registered customer can sign out/in; unauthorized session cannot load protected data. |
| C02 | Google and Facebook OAuth | **Stretch**, external configuration | Real provider flows work on configured redirect URLs; never show decorative working-looking social login. |
| C03 | User-friendly account/profile and role-based home | **MVP** | Customer cannot open rider functionality without eligible rider role. |
| C04 | Preset cylinder sizes from an admin-editable catalog | **MVP** | User chooses valid size; order snapshots selected size. Values are seeded for demo and labeled provisional. |
| C05 | Add/view/select/delete saved customer addresses | **MVP** | Only owner can access saved addresses; orders retain address snapshot even when saved address later changes. |
| C06 | Google Maps picker, geocoded location and map preview | **Stretch** with external API key; **MVP fallback:** test-zone seeded coordinates with map-style address selection clearly disclosed | Address has usable coordinate plus text; no fake live location claims. |
| C07 | Itemized, pre-confirmation refill price + estimated delivery range + platform commission policy | **MVP** | No order submitted without user viewing quote; final total recalculates on chosen bid. Commission is *included* in delivery fee. |
| C08 | Create order; view rider offer list (name, image, rating, completed deliveries, fare, ETA); choose one | **MVP** | Only active eligible bids displayed; choosing one atomically locks rider/order, declines competing offers. |
| C09 | Order status timeline and event history | **MVP** | Partner/rider/admin updates appear to customer after refresh, preferably live via Supabase Realtime. |
| C10 | Live GPS rider marker / accurate ETA | **Future**; simulated position timeline may be **Stretch** | Demo never represents seeded positions as a genuine rider location. |
| C11 | COD choice, simulated online payment choice, simulated wallet balance/top-up/debit/refund | **MVP** | No real charges; idempotent ledger entries; balance never negative except explicit admin test correction rule. |
| C12 | Order history, receipt/charge breakdown, support contact information | **MVP** | User sees only own completed/cancelled orders and final fare. |
| C13 | Ratings, push notifications, loyalty/referrals/promotions | **Future** | Excluded from base commitment. |
| C14 | **ASAP or scheduled pickup** with date/window selection, server-validated availability and booking updates | **MVP** | Scheduled orders persist an explicit requested pickup window and do not open bidding until configured dispatch time; customer sees an estimated **return** time clearly marked non-guaranteed. |

### Customer screens

Splash/session check; Login/Sign-up; role selection; Customer home; Cylinder size; Address picker and saved addresses; **ASAP/Schedule for Later chooser; date + available pickup window picker; scheduled booking details and reschedule/cancel actions**; Quote and order review; Waiting for offers; Bid comparison; Rider/order details; Order progress and event timeline; Payment method and simulated wallet; Order completion/receipt; History; Profile/support. Responsive states: loading, empty, validation error, offline/retry, canceled and expired bidding.

## 5. Rider experience

| ID | Feature | Scope | Acceptance |
|---|---|---|---|
| R01 | Rider application/profile and verification submission | **MVP** | Rider begins pending; cannot bid before admin approval. Demo uses dummy documents, never real CNIC images. |
| R02 | Manual admin approval/rejection/suspension | **MVP** | Suspended rider immediately loses new bidding permission. |
| R03 | Online/offline toggle; nearby eligible order feed | **MVP** | Offline/unapproved rider cannot bid; feed restricted to configured demo zone. |
| R04 | Submit/withdraw controlled quote within min/max | **MVP** | Database rejects bids outside limits, duplicates as defined, or bids after expiry. |
| R05 | View pickup details after assignment, assigned partner address, delivery destination | **MVP** | Only winning rider obtains protected full route details. |
| R06 | Route launch via map links / native map | **Stretch** | Can open direction to each stage when Maps configured. |
| R07 | Pickup, partner arrival, refilled pickup, drop-off and delivery confirmation | **MVP** | State transitions validated; partner confirms actual refill stage within demo workflow. |
| R08 | Earnings history and settlement ledger | **MVP simulated** | Completed order yields exactly one earning and one commission record; no actual cash-out. |
| R09 | Continuous background tracking and push notifications | **Future** | Needs device permissions, reliable infrastructure and compliance checks. |
| R10 | Scheduled request feed and pickup-window display | **MVP** | Scheduled orders appear only when the dispatch window opens; rider sees scheduled pickup window before bidding and cannot accept a pickup slot that has already elapsed. |

### Rider screens

Application/verification; Pending approval; Rider home/availability; Nearby requests; Bid submission and active bids; Assigned delivery details; Stage confirmation; Earnings summary and ledger; Completed deliveries; Profile.

## 6. Refill partner dashboard

| ID | Feature | Scope | Acceptance |
|---|---|---|---|
| P01 | Partner operator login scoped to assigned partner | **MVP** | Operator cannot see unrelated partner orders. |
| P02 | Incoming/current/completed order lists with order code | **MVP** | Only orders assigned to partner. |
| P03 | Confirm accepted cylinder, approved refill price and refill completion | **MVP simulated** | Refilling event requires correct assigned order/partner; creates auditable event. |
| P04 | View partner's configured price catalog | **MVP** | Prices used by future quotes; order preserves booked price snapshot. |
| P05 | Partner self-service price changes, capacity and inventory | **Future** | Admin controls demo prices; actual price changes need approval rules. |

### Partner screens

Login; Orders queue; Order details/confirmation; Completed orders; Price list; Partner profile.

## 7. Admin dashboard

| ID | Feature | Scope | Acceptance |
|---|---|---|---|
| A01 | Protected admin login and summary: order counts, stages, illustrative gross value and commissions | **MVP** | Aggregates reflect database orders, not static cards. |
| A02 | User/rider roster, manual approval/suspension | **MVP** | Every approval records actor/time. |
| A03 | Partner activation, location and size-based refill price management | **MVP** | Price changes affect new quotes, not historical order receipts. |
| A04 | Order list/detail, cancel/reassign rider/partner and complaint notes | **MVP** | Override requires reason and writes audit event; invalid transitions blocked. |
| A05 | Define bid min/max, expiry, test service zone, platform commission formula | **MVP** | Config changes validated and reflected in new bids/quotes. |
| A06 | Simulated transactions, commissions, rider payouts, balance reconciliation | **MVP** | No direct ledger edits; adjustments append reversing entries. |
| A07 | Automated ID verification, predictive dispatch, advanced analytics | **Future** | Not represented as implemented. |
| A08 | Schedule settings and missed-window resolution | **MVP** | Admin configures booking horizon, minimum notice, slot duration/capacity and dispatch lead time; can audit/resolve missed slots without silently changing the customer's booking. |

### Admin screens

Login; KPI overview; Live order table/order detail; Riders and approvals; Partners and catalogs; Pricing/configuration; Finance/ledger; Complaints/support; Audit history.

## 8. Public website

**MVP:** premium, minimalist, mobile-responsive Next.js landing page with clear headline, how it works, customer/rider/partner explanations, transparent example charge breakdown explicitly marked illustrative, Karachi test availability disclaimer, safety commitment, FAQ, contact and app/demo access. **Stretch:** enquiry form and direct web ordering. **Future:** production SEO, content management and partner acquisition portal. Do not advertise guaranteed live LPG service during the university prototype.

## 9. Order lifecycle and business rules

### Canonical state machine

1. `draft` — quote built locally, no accepted order yet.
2. `scheduled` — scheduled-pickup order accepted as a **provisional booking**, pending dispatch; no rider is guaranteed and bidding has not begun. ASAP orders skip this state.
3. `bidding_open` — ASAP order submitted, **or** scheduled order released by an idempotent dispatch job at configured time; eligible riders may bid until expiry.
4. `rider_assigned` — customer selected exactly one valid bid.
5. `pickup_confirmed` — rider confirms possession (demo action).
6. `at_partner` — rider reached assigned authorized refill partner.
7. `refill_confirmed` — partner confirms refill against order reference.
8. `return_in_progress` — rider has collected refilled cylinder.
9. `delivered` — customer drop-off confirmed; settlement posting initiated.
10. `completed` — all required financial/demo entries posted once.

Terminal alternatives: `cancelled`, `expired`, `failed` (with reason and permitted refund/settlement reversal). Each order retains an append-only event history. Allowed state transitions depend on role; only the assigned rider confirms pickup/return, only assigned partner confirms refill, only trusted server transition completes accounting; admin override must record actor, reason, previous and new state.

### Key edge cases

- **No bids:** countdown expires, mark `expired`, customer may retry; no rider assigned, no wallet debit.
- **Scheduled order before dispatch:** customer may reschedule or cancel while status is `scheduled`; validate fresh slot availability in one transaction and keep prior values in audit. No booking fee or wallet debit is assumed.
- **Schedule change after bidding/assignment:** customer requests a change; do not alter the window or abandon accepted bid silently. Require rider reconfirmation or admin-managed cancellation/rebidding, and customer consent to any fare change.
- **Missed pickup window / rider late:** mark a schedule exception (`missed_window` event), notify customer in-app, offer reschedule/cancel with admin intervention when rider already assigned. Do not automatically mark delivery completed or apply invented penalties.
- **Duplicate bids/select clicks:** unique constraints and transactional conditional update allow exactly one rider assignment.
- **Rider cancellation after selection:** admin/recovery workflow reopens bidding or cancels with customer notice; quote may change and must be reconfirmed.
- **Partner unavailable:** choose next *suitable approved* partner and reprice only with customer consent; never silently increase charges.
- **Customer cancellation:** allowed freely before pickup; after pickup requires manual review of liability/fees, no automatic charge assumptions.
- **Payment failure:** simulated wallet debit is atomic with final accounting; rejection leaves order in recoverable state, no partial ledger posting.
- **Refund:** append reversal/credit entry tied to original debit; do not mutate/delete prior ledger entries.
- **Dispute or unconfirmed delivery:** block final settlement until admin resolution.
- **Network loss:** show retry state; idempotency key prevents duplicate order, payment and transition events.

### Scheduled pickup — MVP contract

- **Mode:** `asap` follows the existing immediate bidding flow. `scheduled` requires a customer-selected pickup start and end; return time is **estimated only** and updated as progress changes.
- **Window and availability:** show discrete slots in the configured Karachi demo zone, based on admin-approved operating hours, partner support, capacity and minimum notice/maximum booking horizon. Do **not** present a slot as guaranteed rider availability; the order remains provisional until a rider is selected. Example demo defaults (not locked business policies): 60-minute pickup slots, at least 2 hours' notice, book up to 7 days ahead, and configurable per-slot demo capacity.
- **Time storage:** accept user choice in named zone `Asia/Karachi`, validate nonexistent/ambiguous times if other zones are introduced, then persist UTC `timestamptz` start/end plus display zone `Asia/Karachi`. Never rely on browser/device clock for scheduling or dispatch.
- **Bidding timing:** ASAP orders open bidding immediately. Scheduled orders stay `scheduled`; an idempotent backend job moves them to `bidding_open` at `pickup_window_start - dispatch_lead_minutes` (illustrative default 60 minutes, admin configurable). Do not open bids during booking, nor automatically assign a rider. Restrict bid expiry to a point before the selected pickup window ends; notify/recover if no eligible rider is selected in time.
- **Dispatcher reliability:** persisted scheduled jobs must be retriable; admin can manually release/resolve a due order during the MVP demo if the scheduler is unavailable. Avoid duplicate bid rounds on repeated job execution.
- **Changes:** customer can cancel/reschedule before bidding starts, provided new slot is valid and capacity is available. Once bidding begins or rider is assigned, show a change request and require coordinated rider/admin decision; record old/new window, actor, timestamp and reason.
- **ETA:** display *estimated return* only when inputs permit; it depends on partner processing and travel, and is **not** a customer-selected delivery promise. Do not invent live GPS or an accurate ETA from mock positions.
- **Stretch/Future:** recurring bookings, exact guaranteed return slots, optimization across rider shifts, automatic SMS/push reminders, live operating hours and external partner inventory; these are **not** MVP obligations.

## 10. Pricing and financial model

**Customer total = assigned partner LPG refill price + customer-selected rider delivery bid.**  
**Rider net earnings = selected delivery bid − platform commission.**  
The commission is part of, not additional to, the delivery charge. Commission must be capped so that the rider share cannot be negative.

Admin sets per-size partner refill tariff, base estimated delivery fee, permitted bid lower/upper range and commission policy (fixed PKR amount **or** percent, one validated policy per order). Customer sees estimated price before bidding and **final exact breakdown before final rider selection**. Partner tariff, chosen bid and commission rate/value are snapshotted at booking/assignment.

Sample only: refill PKR 2,500 + rider bid PKR 300 = total PKR 2,800; commission PKR 50 is contained in PKR 300; rider earns PKR 250. All numbers are **fictional UI examples**, not actual Karachi LPG prices or confirmed business rules.

### Payment modes and simulation boundaries

- `cod_demo`: records customer selection of COD; no physical cash is handled by software. Demo settlement can be marked received by authorized actor.
- `online_demo`: records synthetic success/failure; **never** asks for a real card, PIN, OTP or payment credential.
- `wallet_demo`: app stores **test credits only**, permits seeded credit, simulated debits, simulated refunds and transaction history; clearly displays **NOT REAL MONEY**. Ledger is server-side; cannot mint credit from untrusted client code.
- Rider earnings/settlement is a separate simulated payable account with delivery fee, commission and payment status; avoid treating it as withdrawable real money.
- Admin financial ledger records synthetic payable/receivable movements. Actual online gateway, real customer stored-value balance and rider cash-out are **Future + external dependencies**.

## 11. Data model — initial table architecture

All identifiers use UUIDs unless otherwise specified; timestamps UTC; financial values in **integer Pakistani paisa** to avoid floating-point rounding; `currency='PKR'`. Sensitive fields are protected, retention and access minimized.

| Table | Key columns (indicative) | Purpose |
|---|---|---|
| `profiles` | `id` (auth.users FK), name, avatar_url, phone, created_at | Shared account identity |
| `user_roles` | user_id, role, status | Explicit customer/rider/partner/admin permissions |
| `rider_profiles` | user_id, verification_status, availability, rating_cache, completed_count | Rider metadata; actual identity documents private |
| `rider_verifications` | rider_id, document_private_path, status, reviewed_by, reviewed_at | Restricted demo identity flow |
| `customer_addresses` | id, customer_id, label, formatted_address, lat, lng | Saved map addresses |
| `cylinder_sizes` | id, label, nominal_kg, active | Preset sizes |
| `partners` | id, name, address, lat, lng, approved, active, capacity_hint | Approved refill provider |
| `partner_users` | partner_id, user_id | Operator membership |
| `partner_prices` | partner_id, cylinder_size_id, price_paisa, effective_at, active | Price catalog per partner/size |
| `service_zones` | id, name, geometry_or_radius, active | Limited Karachi pilot/demonstration area |
| `pricing_rules` | id, min_bid_paisa, max_bid_paisa, commission_type, commission_value, effective_at | Versioned configurable price/bid policy |
| `schedule_policies` | id, zone_id, minimum_notice_minutes, booking_horizon_days, slot_minutes, dispatch_lead_minutes, active | Admin-configurable scheduling limits, versioned |
| `pickup_slots` | id, zone_id, start_at_utc, end_at_utc, capacity, reserved_count | Demo slot availability; bookings reserved atomically, cancelled bookings release capacity |
| `orders` | id, code, customer_id, cylinder_size_id, assigned_partner_id, rider_id, status, address_snapshot, partner_price_paisa, bid_paisa, commission_paisa, total_paisa, payment_mode, created_at | Canonical order; immutable booked price snapshots |
| `order_schedule_changes` | id, order_id, actor_id, old_window, new_window, decision, reason, created_at | Append-only reschedule/cancellation/exception audit |
| `rider_bids` | id, order_id, rider_id, bid_paisa, status, expires_at | Controlled offers; unique per rider/order as policy |
| `order_events` | id, order_id, actor_id, actor_role, from_status, to_status, note, created_at | Append-only status and override audit |
| `payment_intents_demo` | id, order_id, mode, status, amount_paisa, idempotency_key | Synthetic payment intents; no payment instrument details |
| `wallet_accounts_demo` | customer_id, currency, status | Customer demo wallet; balance computed from ledger |
| `wallet_entries_demo` | id, account_id, order_id, delta_paisa, reason, idempotency_key | Append-only test credits/debits/refunds |
| `rider_earnings_demo` | id, rider_id, order_id, gross_paisa, commission_paisa, net_paisa, settlement_status | Exactly one settlement entry per completed order |
| `platform_ledger_demo` | id, order_id, type, amount_paisa, reference_id | Commission and synthetic reconciliation |
| `notifications` | id, recipient_id, type, payload, read_at | In-app status notifications if time permits |
| `support_cases` | id, order_id, reporter_id, status, notes | Customer/partner/rider disputes |
| `admin_audit_logs` | id, actor_id, action, entity_type, entity_id, changes, reason, created_at | Operational audit trail |

### Relationships and constraints

- One customer → many saved addresses and orders; one order → many bids/events; order → zero or one assigned rider and **one** partner chosen by system at quote/booking; partner → many price rows and assigned orders; rider → many bids and completed earnings.
- Use foreign keys, check constraints on nonnegative amounts and valid states, uniqueness on order codes and idempotency keys; enforce one accepted bid per order using transactional database function/constraint.
- Never trust a client-calculated commission, total, price, actor role or order state. Use server-side Supabase RPC/Edge Functions for `create_order`, `place_bid`, `accept_bid`, `advance_order`, `confirm_partner_refill`, `complete_order`, `wallet_demo_operation` and `admin_override`.
- Index bids by order/status, orders by customer/status/created_at, rider availability/zone, partner approved status and partner-price composite key.
- Extend `orders` with `fulfillment_mode` (`asap`/`scheduled`), nullable `pickup_slot_id`, `pickup_window_start_at`, `pickup_window_end_at`, `display_timezone`, `dispatch_at`, `dispatch_started_at`, `return_eta_at` (nullable estimate) and schedule policy snapshot/version. Validate scheduled start < end, future lead/horizon and UTC time handling on server; ASAP orders have no required pickup slot. Index scheduled due orders by `(status, dispatch_at)`; lock slots and orders during reservation/dispatch, and use per-order idempotency keys.
- Use storage buckets with separate private rider identity documents and public/validated avatars. Avoid putting CNIC numbers/photos in analytics, logs or demo fixtures.

## 12. Partner selection logic

On quote/order creation, filter partners by active/approved status, supported cylinder size, current capacity/availability and demo service zone, then rank by **route distance** if Maps routing is configured, otherwise **geographic proximity as an explicitly disclosed demo approximation**. Select the nearest *suitable* partner, not blindly the geographically closest. Save partner assignment and tariff snapshot. If no eligible provider exists, block order and explain. Partner changes after customer price confirmation require repricing and customer acceptance if the amount increases.

## 13. Security, privacy, reliability and observability

- Supabase Auth for real accounts; RLS for **every** customer, rider, partner and admin data table. User client receives only public anon key; no `service_role` key in app or browser.
- Credentials and tokens stored as development secrets; no production keys committed. Use environment-specific demo/test projects when possible.
- Identity-document upload should use synthetic files for coursework. Real CNIC collection is a future privacy decision with access, retention and lawful-processing requirements.
- Validate inputs server-side (currency, address, bid, permission, order state). Rate-limit bidding and login-sensitive endpoints; use transaction/idempotency protections.
- Keep full security/audit record for admin overrides and payments; restrict display of customer phone/address before rider selection and redact in general analytics.
- Maps SDK/Expo tracking must request consent and disclose precision/retention; MVP timeline-only tracking is not advertised as live GPS.
- User-visible errors, loading states, retry controls, basic monitoring and a seed script to reset demo dataset.

## 14. Nonfunctional goals

- Responsive mobile Android/iOS demo using Expo Go/development build as supported by selected libraries; one codebase, two navigation trees.
- Accessible contrast, touch target and readable Urdu/English-compatible layouts; English is MVP default, Urdu localization is **Future** unless specifically requested.
- No crash in primary happy-path and defined failure tests; price/commission computations deterministic.
- End-to-end demonstration works without requiring real rider movements or LPG deliveries; seeded accounts and data clearly labeled.
- User data isolation is a release-blocker, not a future nicety.

## 15. MVP demo acceptance test (release gate)

1. Admin signs in, creates/activates a Karachi demo service zone, cylinder size, approved partner price, and bid/commission policy.
2. Customer creates account, saves address, selects cylinder, reviews quote and submits order.
3. Unapproved rider cannot bid; admin approves dummy rider; rider goes online and submits a bid within configured limits.
4. Out-of-range bid is rejected; customer sees rider profile/offer and confirms final exact total.
5. Two bid acceptance requests cannot assign two riders. Losing rider loses access to private route.
6. Rider completes pickup; partner validates order code and confirms refill; rider returns and confirms delivery in valid order.
7. Customer sees state timeline and a receipt; unrelated customer cannot see that order.
8. Simulated wallet payment posts exactly one debit and matching synthetic financial entries; repeating the same request has no effect. Demo COD can alternatively record outstanding/received status.
9. Rider earnings equal bid minus commission; admin dashboard aggregate reconciles with the order; no negative or double-posted amounts.
10. Admin manually cancels/reassigns a separate test order with reason and visible audit trail; invalid unapproved transitions are rejected.
11. Partner operator cannot view another partner's queue; unauthenticated client cannot fetch user data.
12. Website loads on desktop/mobile, honestly states prototype availability and links to the demo/app.
13. Customer can choose ASAP or a valid future pickup slot in Karachi local time; a full/invalid/past slot is refused server-side even if a stale client displays it.
14. Scheduled order stays `scheduled` without rider bids until dispatch time; two dispatch retries produce exactly one bidding round; customer can reschedule/cancel before dispatch and slot capacity is correctly released.
15. Missed pickup windows follow auditable reschedule/cancel recovery; the UI never promises a guaranteed cylinder return time.

## 16. Prioritization and delivery plan

| Day(s) | Deliverable | Exit condition |
|---|---|---|
| 1–2 | Final PRD review, design tokens/wireframes, monorepo skeleton, Supabase project and environments | Screens/roles/states confirmed; app and web boot |
| 3–4 | Database migrations, RLS, seed dataset, auth, admin foundational tools | Cross-role permission tests and schema constraints pass |
| 5–6 | Customer flow: sizes, address, **ASAP/scheduled slot**, quote, order, bids list | Customer can create immediate and scheduled persisted orders |
| 7–8 | Rider approval, availability, **scheduled dispatch**, offers, selected order lifecycle | Scheduled bidding starts on time; valid bid/assignment and pickup state work |
| 9 | Partner dashboard and refill confirmation | Partner can confirm only own assigned order |
| 10 | Admin intervention and configurable pricing | Rules and audit work end-to-end |
| 11 | Simulated wallet + rider/platform ledgers | Exactly-once settlement and refund test |
| 12 | Public website, status synchronization, integration | Full customer→rider→partner→customer journey |
| 13 | E2E tests, security validation, repairs | Release gates pass with seed reset |
| 14 | Demo accounts, rehearsal, pitch evidence/screenshots | Instructor can run scripted demo unaided |

**Fallback if behind schedule:** preserve email authentication, seeded addresses, basic quote, persisted **ASAP and scheduled** orders, capacity-checked slot selection, a reliable **manual demo dispatch control** if automated scheduling is unavailable, controlled bidding, partner confirmation, admin overrides and simulated finance. Defer social login, live GPS, real geocoding/routing, push, advanced charts, wallet UI polish and public website ordering. **Never** defer role isolation, transactional bid assignment, slot validation or transparent demo labeling.

## 17. Dual-agent development instructions — phased work order

Use one repository with `apps/mobile` (Expo), `apps/web` (Next.js public/admin/partner routes), Codex-owned `packages/contracts` and `packages/api-client` (types/validation/API wrapper), and `supabase/migrations`, `supabase/seed`, `supabase/functions`. Alternative structures are allowed if justified before coding. TypeScript strongly preferred throughout. Backend and frontend agents must **not edit the same files concurrently**; use separate branches/PRs or clean sequential handoffs.

1. **Codex Backend B1 — repository foundation and API contract:** create shared repo/tooling, types (including scheduling), Supabase schema/migration/RLS foundation and backend checks. Publish a typed, versioned API handshake before frontend begins.
2. **Antigravity Frontend F1 — interface foundation:** use the *same* repo and Codex-owned contracts to build Expo and Next.js shells, screens, visual system, mock adapters and UI tests. Do not edit schema/RPC/RLS.
3. **Codex Backend B2+ — core business services:** implement and verify secure Auth, slot reservation/UTC handling, idempotent scheduled dispatch and manual fallback, customer orders, partner assignment, rider bidding/atomic selection, order-state transitions, admin overrides and simulated financial ledgers in focused stages.
4. **Antigravity Frontend F2+ — integration:** connect real typed backend operations for customer/rider/partner/admin, replace mocks and verify all client states including missed pickup windows.
5. **Joint integration reviews:** merge only verified changes; run end-to-end tests, security checks, build tests and demo rehearsals. Codex owns fixes to backend tests/contracts, Antigravity fixes UI; user approves cross-boundary changes.

For **each** prompt: (a) explicitly list owned files and acceptance criteria; (b) require that agent to summarize changes; (c) run build/typecheck/tests; (d) record errors and fixes; (e) commit to GitHub only after verification and authorization. Do not ask either agent to invent real LPG rates, license status or live banking integration. The earlier combined **Antigravity Prompt 01 — Project Foundation** is superseded by the separate **Codex Backend Prompt 01** and **Antigravity Frontend Prompt 01**.

## 18. Open decisions / assumptions requiring explicit confirmation

1. **Service zone:** which Karachi neighborhoods are available in the first demo? Default: an explicitly labeled synthetic test zone, no unverified actual coverage.
2. **Cylinder catalog:** precise permitted sizes and types from qualified local partners; seed sample entries only for the MVP.
3. **Branding:** business/app name, logo, colors; use a neutral temporary name until chosen.
4. **Commission formula and bidding bounds:** no numeric rates agreed. Use admin-configurable illustrative seed defaults, clearly marked noncommercial.
5. **Definition of delivery proof:** recipient OTP, photograph or manual confirmation; safest minimal demo is explicit customer confirmation event without collecting real personal media.
6. **Maps billing/provider credentials:** Google API key availability for Maps; if unavailable, use honest seeded-location fallback.
7. **OAuth provider setup:** Google/Facebook credentials and store redirects; email/password remains functional MVP path.
8. **Financial settlement practice:** who collects COD and what happens to partner payments in real life is *not* settled; do not fabricate rules.
9. **Legal/compliance review:** Karachi/Pakistan authorized LPG marketing/distribution, transportation, rider training, liability/insurance and payment services must be confirmed by competent authorities/partners before real operations.

## 19. Change control

This PRD establishes a **scope baseline**, not evidence of implementation. Any change should record date, proposed change, reason, MVP impact, security/operational risk and explicit decision. Keep the locked choices intact unless Munib changes them. Maintain a feature checklist with columns `not started / in progress / tested / deferred` and exact test evidence. Project stages progress only after acceptance gates.
