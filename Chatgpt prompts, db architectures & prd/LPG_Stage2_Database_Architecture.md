# LPG Cylinder Platform — Stage 2 Database and Architecture Specification

**Version:** 1.1 | **Date:** 29 November 2026 | **Status:** scheduled-pickup amendment; proposed technical implementation, unimplemented.

## 1. Fixed decisions

- Karachi pilot, **configurable limited demonstration zone**; no claim of live delivery availability.
- One React Native + Expo mobile application with customer/rider role-specific navigation and authorization.
- Next.js for public website, partner and admin dashboards; Supabase PostgreSQL/Auth/Realtime/Storage shared backend.
- Cylinder sizes as admin-managed presets; seed demo sizes only (e.g. 6kg, 11.8kg, 15kg), not verified partner inventory.
- Admin-configurable partner refill price, rider bid floor/ceiling, and platform commission. All rupee values seeded are **illustrative**, not market prices.
- **Customer in-app receipt confirmation** required to complete delivery. An admin can resolve exceptions with reason + audit.
- Customers choose **ASAP** or **Schedule for Later**; scheduled orders reserve a provisional **pickup window**. Cylinder return is an **estimate only**, never a guaranteed booked time.
- Customer wallet and rider earnings account both simulated, explicitly labeled DEMO CREDIT / NOT REAL MONEY; COD simulated as accounting record only.
- Transport/refill is **simulated** until legal/safety/operator requirements are met. No unauthorized LPG transfer or actual delivery in university test.

## 2. Architecture boundaries

`apps/mobile`: Expo, shared customer/rider authenticated shell; `apps/web`: Next.js public pages plus protected `/admin` and `/partner` sections; `packages/shared`: TypeScript domain types, validation schemas and formatting; `supabase/migrations`: immutable SQL migrations; `supabase/seed.sql`: sanitized demo fixture records; `supabase/tests`: pgTAP/RLS tests; `supabase/functions` (optional): privileged workflows that need external services.

Postgres is authoritative for prices, quote expiry, order state and finance. Frontends are presentation clients. Use Supabase Auth identities (`auth.users`) as the basis of user IDs; **never expose Supabase service/secret keys** in either browser or Expo clients. Store these only in protected server/CI environments. Prefer SQL transactions/functions for database-only, multi-row atomic changes. Realtime changes notify clients but are not a separate source of truth. Supabase CLI migrations and seed setup are version-controlled.

## 3. Data conventions

- PKs: UUID (`gen_random_uuid()`); FK to `auth.users(id)` for identity-owned records.
- All timestamps: `timestamptz`, UTC storage. For time windows use named timezone `Asia/Karachi` for customer entry and display; server converts to UTC, validates against server time, and keeps timezone identifier for presentation. Do not trust client clocks.
- Prices: integer **paisa** (`bigint`), never floating point; currency fixed `PKR`. `250000` paisa = Rs 2,500.
- Coordinates: latitude/longitude validated in range; location source tagged `demo_seed`, `user_pin`, or `geocoded`. No assertion of real GPS from demo locations.
- Data lifecycle: prefer status flags/soft archive for operational records; never delete accounting or audit events.
- Identifiers for public receipts: unpredictable unique order code (avoid sequentially exposing private order counts).
- Every write API validates authenticated principal, role, ownership, current state, amount and idempotency key.

## 4. Schemas and access model

Use `public` only for carefully exposed, RLS-enabled tables; use `app_private` for ledger internals, verification artifacts, detailed policies and audit events, inaccessible through the public Data API. Expose client-facing **read projections** through verified RLS-protected tables or purpose-built invoker views/limited functions. Audit effective grants: RLS alone is not a substitute for revoking broad privileges.

### Identity and access

| Table | Main fields | Constraints |
|---|---|---|
| `public.profiles` | `user_id PK/FK`, `display_name`, `avatar_path`, `phone_optional`, `created_at` | User updates own benign profile fields only; role never supplied by client |
| `public.user_roles` | `(user_id, role) PK`, `status`, `granted_by`, `created_at` | Role ∈ customer/rider/partner/admin; privileged grants server/admin only; register default customer safely |
| `public.rider_profiles` | `user_id PK`, `review_status`, `availability`, `completed_count`, `rating_summary` | Approved + active prerequisite for bidding; counts server-managed |
| `app_private.rider_verifications` | `id`, `rider_id`, `private_doc_ref`, `status`, `reviewer_id`, `reviewed_at` | Demo documents only; restricted operator review and private bucket |
| `public.partner_memberships` | `(partner_id,user_id) PK`, `status` | Admin-managed; used for scoped partner queries |

### Geographic, catalog and pricing configuration

| Table | Main fields | Constraints |
|---|---|---|
| `public.service_zones` | `id`, `name`, `city`, `center_lat`, `center_lng`, `radius_m`, `enabled`, `demo_only` | MVP uses radius-based Karachi test zone, admin-managed; validate pickup belongs to zone, not an actual coverage promise |
| `public.customer_addresses` | `id`, `customer_id`, `label`, `address_text`, `lat`, `lng`, `source`, `archived_at` | Ownership restricted; archived address remains in historical order snapshot |
| `public.cylinder_sizes` | `id`, `label`, `nominal_kg`, `active`, `sort_order` | Unique active size label, admin-managed |
| `public.partners` | `id`, `name`, `location`, `lat`, `lng`, `zone_id`, `approved`, `active`, `capacity_status`, `demo_only` | Only suitable approved/active partner eligible |
| `public.partner_prices` | `id`, `partner_id`, `cylinder_size_id`, `refill_price_paisa`, `effective_from`, `active` | Positive integer prices; one current tariff per partner/size, enforce overlap/uniqueness |
| `app_private.pricing_policies` | `id`, `zone_id`, `bid_min_paisa`, `bid_max_paisa`, `commission_mode`, `commission_value`, `valid_from`, `enabled` | Nonnegative bounds, min ≤ max; commission capped at/under delivery bid; versioning rather than destructive edits |
| `app_private.schedule_policies` | `id`, `zone_id`, `min_notice_min`, `max_horizon_days`, `slot_duration_min`, `dispatch_lead_min`, `daily_open_local`, `daily_close_local`, `effective_from`, `enabled` | Admin-managed/versioned; positive notice/horizon/duration, dispatch lead bounded by booking rules |
| `public.pickup_slots` | `id`, `zone_id`, `starts_at`, `ends_at`, `capacity`, `reserved_count`, `enabled`, `policy_id` | Time windows generated/validated server-side; unique `(zone_id, starts_at, ends_at)`; `0 ≤ reserved_count ≤ capacity`, atomic reservations |

### Orders, bidding and tracking

| Table | Main fields | Constraints |
|---|---|---|
| `public.orders` | `id`, `public_code`, `customer_id`, `zone_id`, `size_id`, `partner_id`, `assigned_rider_id NULL`, `status`, `fulfillment_mode` (`asap`/`scheduled`), `pickup_slot_id NULL`, `pickup_window_start_at NULL`, `pickup_window_end_at NULL`, `display_timezone`, `schedule_policy_id NULL`, `dispatch_at NULL`, `dispatched_at NULL`, `estimated_return_at NULL`, `pickup_snapshot JSONB`, `dropoff_snapshot JSONB`, `tariff_snapshot_paisa`, `selected_bid_paisa NULL`, `commission_paisa NULL`, `total_paisa NULL`, `pricing_policy_id`, `bid_closes_at`, `accepted_at`, `created_at`, `version` | Scheduled mode requires valid future slot + snapshots; ASAP has no required slot; no client direct price/status/assignment writes |
| `public.rider_bids` | `id`, `order_id`, `rider_id`, `amount_paisa`, `status`, `created_at`, `expires_at` | Unique active bid per `(order_id,rider_id)`; accepted once/order; price bounds server checked |
| `public.order_events` | `id`, `order_id`, `actor_id`, `actor_role`, `event_type`, `from_status`, `to_status`, `metadata`, `created_at` | Append-only, server-only; audit time, source, reason |
| `public.order_delivery_confirmations` | `order_id PK`, `customer_id`, `confirmed_at`, `idempotency_key` | Must match order customer; atomic settlement trigger |
| `app_private.admin_overrides` | `id`, `order_id`, `admin_id`, `action`, `reason`, `old_state`, `new_state`, `created_at` | Reason required; immutable |
| `app_private.order_schedule_events` | `id`, `order_id`, `actor_id`, `action`, `old_slot_id`, `new_slot_id`, `outcome`, `reason`, `created_at` | Append-only reschedule, cancel, missed-window and release audit |

### Financial simulation

| Table | Main fields | Constraints |
|---|---|---|
| `app_private.wallet_accounts_demo` | `id`, `customer_id UNIQUE`, `currency`, `status` | One account/customer; only simulated credits |
| `app_private.wallet_entries_demo` | `id`, `account_id`, `order_id NULL`, `amount_delta_paisa`, `kind`, `idempotency_key UNIQUE`, `created_at` | Append-only; balance = SUM(entries); debit cannot overdraw |
| `app_private.payment_records_demo` | `id`, `order_id`, `method`, `status`, `total_paisa`, `idempotency_key UNIQUE` | Methods: wallet_demo, online_demo, cod_demo; no real payment credentials |
| `app_private.rider_earnings_demo` | `id`, `order_id UNIQUE`, `rider_id`, `fare_paisa`, `commission_paisa`, `rider_net_paisa`, `status` | Exact once/order; net = fare − commission |
| `app_private.platform_entries_demo` | `id`, `order_id`, `type`, `amount_paisa`, `idempotency_key UNIQUE` | Append-only synthetic commission and reversals |

### Operational

`public.support_cases` (reporter/order/status/details, access filtered), `app_private.admin_audit_logs` (actor/action/entity/reason/before-after), `public.notifications` (recipient/read status, optional), and `app_private.request_idempotency` (actor, operation, key, request hash, result) complete the MVP support set.

## 5. Relationship map

```mermaid
erDiagram
    PROFILES ||--o{ USER_ROLES : has
    PROFILES ||--o{ CUSTOMER_ADDRESSES : saves
    PROFILES ||--o{ ORDERS : places
    ORDERS ||--o{ RIDER_BIDS : receives
    ORDERS ||--o{ ORDER_EVENTS : logs
    PICKUP_SLOTS ||--o{ ORDERS : reserved_for
    ORDERS ||--o| DELIVERY_CONFIRMATIONS : confirms
    PARTNERS ||--o{ PARTNER_PRICES : publishes
    CYLINDER_SIZES ||--o{ PARTNER_PRICES : priced_as
    PARTNERS ||--o{ ORDERS : assigned_to
    PROFILES ||--o{ RIDER_BIDS : submits
    ORDERS ||--o| RIDER_EARNINGS_DEMO : settles
```

This is an illustrative conceptual ERD; full exact SQL FKs, indexes and schemas are to be implemented and verified in migrations.

## 6. RLS + grants matrix

**Important:** baseline is `REVOKE ALL` on exposed tables from `anon` and `authenticated` except specifically granted operations, then `ENABLE ROW LEVEL SECURITY`, then minimal policies. Restrict function `EXECUTE` permissions similarly. Supabase's current security guidance emphasizes *both* grants and policies.

| Resource | Customer | Rider | Partner operator | Admin |
|---|---|---|---|---|
| Own profile/addresses | SELECT; limited UPDATE/INSERT for own addresses | Same for own | Own profile | Scoped operational read; privileged account operations |
| Sizes and approved partner public catalog | Read active records | Read approved assigned partner details | Read own tariffs | Manage through server functions |
| Order rows | Read own orders and status/booking windows | Read **redacted currently released bidding feed**; complete assigned order details | Read only assigned partner orders | Read all; override via audited server action |
| Bids | Read bids on own order (public rider card fields) | Read own bids; submit via server function | None | Read all and enforce policy |
| Order events | Read events for own orders | Read assigned order events | Read assigned partner order events | All |
| Partner refill confirmation | None | None | Only own assigned order via transition function | Audited override |
| Wallet entries | Read **own** balance/statement via constrained RPC | None | None | Restricted aggregate/reconciliation view |
| Rider earnings | None | Read **own** earnings/statement | None | Restricted aggregates/settlements |
| Verification documents | None | Upload/read own submission only through private signed routes | None | Authorized reviewer only |
| Config/write ledger/audit | None | None | None | Admin **server-only** functions; no direct client table mutation |
| Pickup slots + schedule policies | Read eligible public availability projection; reserve through order RPC | See selected pickup window only when bidding released | View relevant window on assigned jobs | Configure schedule policies/slot capacity via secure functions |

Keep private fields (addresses, phone numbers, documents) out of the `bidding_open` feed. An authenticated non-winning rider may see only coarse zone, cylinder size and rough distance, not full address or customer contact details. Role policy must use trusted server-managed `user_roles` rather than mutable profile claims/user metadata. `admin` cannot be granted by user signup.

### Policy patterns to implement and test

```sql
-- Example conceptual policy for one safe table, not a complete migration.
alter table public.customer_addresses enable row level security;
revoke all on public.customer_addresses from anon, authenticated;
grant select, insert, update on public.customer_addresses to authenticated;
create policy addresses_own_select on public.customer_addresses
  for select to authenticated using (customer_id = (select auth.uid()));
create policy addresses_own_insert on public.customer_addresses
  for insert to authenticated with check (customer_id = (select auth.uid()));
create policy addresses_own_update on public.customer_addresses
  for update to authenticated
  using (customer_id = (select auth.uid()))
  with check (customer_id = (select auth.uid()));
```

**Hardening note:** table-level `UPDATE` in this example is intentionally incomplete for production: columns such as `customer_id` need immutable constraints or column-level grants/server function so users cannot change ownership; grant only explicitly editable columns and test the actual exposure. Read-only fields and financial/order status columns must not be user-writable. A policy protecting row ownership is *not* column authorization.

Do **not** use `SECURITY DEFINER` casually. For necessary server-only functions, fully qualify objects, `SET search_path = ''`, restrict `EXECUTE` grants, verify `auth.uid()`/role and supplied IDs inside function, avoid unsafe dynamic SQL, log privileged mutations, and test with anon/customer/rider/partner/admin identities. Expose narrow RPC endpoints rather than generic `update_order` methods.

## 7. Canonical state machine

| Current | Event / authenticated actor | Next | Guards |
|---|---|---|---|
| New ASAP checkout | Customer `create_order` | `bidding_open` | Current demo zone/size/partner/pricing valid |
| New scheduled checkout | Customer `create_order` | `scheduled` | Valid slot inside booking horizon, notice, configured hours, remaining capacity; reserve in same transaction |
| `scheduled` | Due backend dispatch job (or audited admin demo release) | `bidding_open` | Server time ≥ `dispatch_at`, booking not cancelled, slot still valid; idempotent release |
| `scheduled` | Customer reschedule | `scheduled` | New slot valid and reserved atomically; old slot capacity released; audit |
| `scheduled` | Customer cancel | `cancelled` | Release held slot once, no automatic fee/debit |
| `bidding_open` | Bid cutoff reached/server process | `expired` | No selected rider; no money debited |
| `bidding_open` | Customer selects valid offered rider | `rider_assigned` | Bid belongs to order, rider currently approved/online, offer unexpired/in bounds; row lock + atomic compare-and-set |
| `rider_assigned` | Assigned rider confirms collection | `pickup_confirmed` | Rider ID matches order |
| `pickup_confirmed` | Assigned rider marks at assigned partner | `at_partner` | Partner ID remains trusted |
| `at_partner` | Partner operator confirms refill against order reference | `refill_confirmed` | Operator belongs to assigned partner; price snapshot preserved |
| `refill_confirmed` | Assigned rider confirms pickup/return leg | `return_in_progress` | Rider ID matches |
| `return_in_progress` | **Customer confirms physical receipt** | `delivered` | Actor is customer; idempotency key, verified delivery milestone |
| `delivered` | Trusted server posts settlement (in same transaction when feasible) | `completed` | Exactly one wallet/payment/earnings/commission posting as applicable |

`cancelled`, `failed`, `expired` are terminal or recoverable only by approved recovery action; reassign may create a new bid round with explicit new assignment version and customer consent when fare/partner price changes. Never delete event history. Admin override cannot assert a customer confirmation; it records a distinct *admin-resolved delivery* action with explicit reason/evidence. Customer can cancel freely before pickup (unless a demonstrable booking charge has been expressly approved); after pickup admin review is mandatory. Nothing assumes an automatic cancellation fee.

### Scheduled pickup semantics and dispatch

1. **ASAP** uses the immediate `bidding_open` path; **Schedule for Later** stores `fulfillment_mode=scheduled`, reserved slot, UTC window and named `Asia/Karachi` display timezone, and begins in `scheduled` state. Return timing remains estimated, never reserved or promised.
2. **Availability** is derived from admin-configured Karachi demo operating hours, lead time, booking horizon, partner-size support, slot capacity and already reserved orders. It is **not a guarantee** of rider availability. Proposed configurable **demo defaults** only: 60-minute slots, 120-minute minimum advance notice, up to 7 days ahead, dispatch 60 minutes before start; all are editable and not agreed operating promises.
3. **Atomic reservation:** lock slot row when booking; increment reserved_count under capacity check; reschedule locks old/new slots in stable deterministic order to avoid deadlocks, reserves new before releasing old in same transaction; cancel/expiry release once. Alternatively derive used capacity by locking slot and counting active scheduled orders; do not mix approaches without synchronization tests.
4. **Bidding:** scheduled orders remain hidden from rider request feed until `dispatch_at = pickup_window_start_at - dispatch_lead`. A retriable scheduler invokes `release_due_scheduled_orders` and transitions only still-scheduled due orders to bidding. Seeded **manual admin release** is the documented MVP fallback if a production-grade scheduler is unavailable. Each release creates one event/bid round; ensure unique operation key, row locks and repeat-safe updates. Bid deadline may not exceed pickup-window end; if no rider is assigned in time, mark exception and offer customer reschedule/cancel.
5. **Changes:** customers self-serve cancel/reschedule only while `scheduled` (before bidding); `bidding_open` or later requires explicit change request and admin/rider coordination, preserving booked prices and prior events. A rider is never silently reassigned or charged for a changed slot.
6. **Missed slot:** backend detects no pickup by window end, emits a single `missed_window` event and notifies customer in-app; admin resolves reschedule/cancel/rebid; do not automatically complete delivery, assign liability or invent fees.
7. **Estimated return:** nullable `estimated_return_at` derived from available partner/routing assumptions; update as progress arrives, mark **Estimate only** in UI; it may initially be unavailable. No exact delivery-slot guarantee in the MVP.
8. **Future:** recurring scheduled pickups, guaranteed return slots, shift-aware dispatch optimization, automatic reminders/push, real partner hours and capacity feeds.

### Concurrency and idempotency

- `accept_bid(order_id,bid_id,idempotency_key)` transaction: lock order `FOR UPDATE`; require status bidding_open; validate bid ownership/expiry, rider; compute final total/commission on server; set selected rider/bid; mark other bids not selected; append event; return stable result. Unique accepted bid/order constraint. Two simultaneous customers clicks cannot create two winners.
- `confirm_delivery(order_id,key)`: lock order and verify customer/status, append immutable confirmation and event; settle synthetic transaction atomically or use idempotent retriable settlement state; never duplicate financial entries.
- Requests keyed by actor + operation + user-supplied UUID; repeated exact request returns same result; reused key with different payload is rejected.
- Orders store tariff and policy **snapshots** so later admin edits cannot rewrite historical totals.
- Customer must see exact final quote **before** accepting bid; if partner/pricing changes, require new consent.
- `create_order`/`reschedule_order` and `cancel_order` use transactions to maintain pickup-slot capacity; `release_due_scheduled_orders` is idempotent and not available for arbitrary client invocation. Never compute dispatch timing on mobile or assume the rider is already assigned when a slot is booked.

## 8. Price + partner assignment rules

1. Confirm customer address falls within enabled Karachi *demo* service zone.
2. Filter partner candidates: approved, active, zone supported, supported cylinder size, tariff effective, capacity available. Rank by route distance if a Maps routing API is configured; fallback to haversine straight-line proximity labeled approximation.
3. Choose nearest **suitable** candidate; if none, block creation with explanatory error.
4. Show partner refill tariff and estimated delivery bid band. Admin chooses `fixed_paisa` or `percentage` commission policy, not both, and enforces commission ≤ accepted bid.
5. Final customer total in paisa = booked partner tariff + selected rider bid. Rider net = selected bid − commission. Platform commission **included** within delivery fee.
6. Example **fictional**: Rs 2,500 refill, Rs 300 bid, Rs 50 platform share, Rs 250 rider earning, Rs 2,800 total. No actual prices selected yet.

## 9. Simulated payments and ledger

- Wallet demo top-up is a **server-authorized test credit**, not a gateway deposit; never accept real cards, PINs or bank credentials.
- Customer balance derived as sum of immutable wallet entries, no direct client balance update. Reject attempted negative balances; lock account for debits. Optional `wallet_demo` preauthorization on order acceptance, then debit on delivery or defined earlier policy; for MVP choose **debit once at order completion** and recheck sufficient balance before allowing wallet selection. If insufficient, customer chooses COD/online_demo before final completion; no completed settlement without valid payment mode.
- COD/online_demo records describe **simulated** cash receipt/success only. Rider earnings + platform commission entries generated exactly once per completed order and reconciled with selected bid.
- Refunds/reversals append compensating entries, never edit a prior ledger row; all timestamps, actor, original entry linkage and reasons retained.
- Real online provider integration, customer funds custody, rider withdrawals and cash settlement arrangements are **future** legal/payment-provider decisions.

## 10. Backend function contract (to build incrementally)

| Function | Privilege/actor | Core effect |
|---|---|---|
| `list_pickup_availability(zone,size,date)` | customer | Return server-validated available demo slots and labels, no claim of rider guarantee |
| `create_order(size,address,fulfillment_mode,slot_id_or_null,key)` | customer | Validate zone, partner, tariff; **ASAP → bidding_open**, **scheduled → atomic slot reservation + scheduled** |
| `reschedule_scheduled_order(order,new_slot,key)` | own customer | Only pre-dispatch; validate and atomically switch slot, preserve audit |
| `cancel_scheduled_order(order,key)` | own customer | Only pre-dispatch; release slot once and audit |
| `release_due_scheduled_orders(batch_limit)` | trusted scheduler/admin demo path | Lock due scheduled rows; open one bidding round; idempotent, audit actor |
| `flag_missed_pickup_windows(batch_limit)` | trusted scheduler/admin demo path | Append one exception event, mark for admin/customer recovery |
| `submit_bid(order,amount,key)` | approved available rider | Verify zone/status/range, record valid offer |
| `accept_bid(order,bid,key)` | customer order owner | Atomically assign one rider and final exact price |
| `transition_rider_order(order,event,key)` | assigned rider | Only allowed pickup/at_partner/return transitions |
| `confirm_refill(order,code,key)` | assigned partner operator | Mark refill_confirmed, append event |
| `confirm_customer_receipt(order,key)` | customer order owner | Confirm delivered; initiate idempotent synthetic settlement |
| `admin_override(order,action,reason,key)` | admin | Validate recovery policy, append audit/events |
| `wallet_demo_credit(amount,key)` | **admin/dev sandbox only** | Seed explicit synthetic funds, no public self-mint |
| `read_my_wallet_demo`, `read_my_earnings_demo` | respective owner | Return constrained ledger view without exposing underlying private tables |

MVP implementation may split some functions for testing, but never move trust-critical price/assignment/settlement logic into the Expo client.

## 11. Verification gates

1. Migrations apply cleanly to a fresh local database, seed is reproducible, and all tables have intended grants/RLS.
2. Anonymous access cannot read customer orders, addresses, bidding details or wallets.
3. Customer A cannot read/alter Customer B's address, order, wallet, support or event records.
4. Unapproved rider cannot see private pickup address or place bid. Approved rider cannot bid outside zone/bid limits.
5. Non-winning rider cannot inspect delivery details after winner selected.
6. Partner operator A cannot view/confirm partner B's refill order.
7. Direct client attempts to change `orders.total_paisa`, assignment, `status`, `commission_paisa` are rejected.
8. Two parallel bid-accept requests yield one selected winner.
9. Rider cannot mark complete; customer delivery confirmation is necessary absent audited admin exception.
10. Duplicate confirmation or financial request cannot create duplicate earnings/commission/debits.
11. Commission + rider earning = selected bid; partner tariff + selected bid = total; admin changes do not mutate history.
12. Admin override requires privileged role, reason and immutable audit record.
13. Demo wallet has clear NOT REAL MONEY label and no real payment inputs.
14. ASAP order opens bidding immediately; scheduled booking persists a valid future window with correct Asia/Karachi display but UTC storage.
15. Past, over-capacity, outside-hours, too-near and too-far slots are rejected server-side; two simultaneous reservations cannot exceed capacity.
16. Scheduled order remains hidden from riders until dispatch; repeated scheduling job/manual release creates only one bid round and event.
17. Pre-dispatch reschedule atomically reserves new capacity/releases old; cancellation frees capacity exactly once. Post-dispatch changes cannot silently alter rider commitment.
18. Missed window produces one auditable exception and recovery path; return ETA is clearly **estimated**, not guaranteed.

## 12. References (official, checked November 2026)

- Supabase RLS + grants: https://supabase.com/docs/guides/database/postgres/row-level-security
- Securing the Data API: https://supabase.com/docs/guides/api/securing-your-api
- Database functions / safe `search_path`: https://supabase.com/docs/guides/database/functions
- CLI/local development: https://supabase.com/docs/guides/local-development
- Migration workflow: https://supabase.com/docs/guides/local-development/database-migrations

**Next:** create project skeleton; then implement and test migrations/RLS before any business-critical screen. This document is architecture, not executed SQL; actual function/policy implementation must be verified against the running Supabase version.
