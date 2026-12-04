# Antigravity integration contract · 0.1.0

B1 publishes a **typed mock-adapter contract**. B2 now implements the authenticated `preview_order` and `create_order` operations through narrow Supabase RPCs. The remaining operations below are reserved and unimplemented on the server. There is no scheduler, bidding, financial action or Realtime subscription in this version.

Import entity schemas and inferred types from `@gas-connect/contracts`, strict named argument and success schemas from `@gas-connect/contracts/operations`, and `BackendAdapter`, `SchedulerAdapter`, `Input<K>`, `Output<K>` from `@gas-connect/api-client`. The exports are workspace TypeScript source. The schema definitions specify every property, enum, nullable field and numeric bound. Use an adapter method per operation, taking one object with the exact snake_case keys below. No positional parameters. Future transport must preserve these shapes and normalize PostgreSQL timestamps to UTC with Z. A mock may implement only its screen's `Pick<BackendAdapter, ...>`.

```ts
import type { BackendAdapter } from "@gas-connect/api-client";
import { operations } from "@gas-connect/contracts/operations";

const mockAvailability: Pick<BackendAdapter, "list_pickup_availability"> = {
  async list_pickup_availability(args) {
    operations.list_pickup_availability.input.parse(args);
    return { ok: true, data: { items: [], next_cursor: null } };
  },
};
```

**Entities.** Address carries owner, coordinates, location source and archival time. ServiceZone and CylinderSize are editable demo catalog projections. PickupSlot contains a PickupWindow and provisional remaining capacity. Order contains identity, assignment, lifecycle, version and nullable estimate/price snapshots. RiderBid contains only its rider card, quote and offer details. TimelineEvent excludes private metadata. WalletStatement and EarningsStatement carry currency and the mandatory demo label. The request feed contains coarse zone and size, window and deadline only.

**Enums.** Roles are customer, rider, partner and admin. FulfillmentMode is asap or scheduled. OrderStatus is scheduled, bidding_open, rider_assigned, pickup_confirmed, at_partner, refill_confirmed, return_in_progress, delivered, completed, cancelled, expired or failed. PaymentMethod is wallet_demo, online_demo or cod_demo.

**Money and time.** Money is safe integer paisa in PKR. Quote.total_paisa = refill_paisa + delivery_paisa. Quote.rider_net_paisa = delivery_paisa − commission_paisa. Display all payment options, wallets and earnings as **DEMO CREDIT / NOT REAL MONEY**. PickupWindow contains UTC starts_at and ends_at plus display_timezone equal to Asia/Karachi. Availability local_date is a Karachi calendar date. An ASAP checkout sends slot_id null. Scheduled checkout requires a slot UUID. estimated_return_at is nullable and always an estimate. Format with formatKarachi and formatPKR.

**Envelope.** Every method resolves to `{ok:true,data:T}` or `{ok:false,error:{code,message,retryable}}`. Input validators reject extra keys. Codes are UNAUTHENTICATED (missing session), FORBIDDEN (role), NOT_FOUND (including inaccessible IDs), INVALID_ARGUMENT, OUTSIDE_ZONE, NO_PARTNER, SLOT_UNAVAILABLE, STALE_QUOTE, CONFLICT (state or key mismatch), EXPIRED, INSUFFICIENT_DEMO_CREDIT, NOT_IMPLEMENTED and INTERNAL. UI branches on code. With a retryable failure, reuse the same UUID idempotency_key and payload. Changed requests need a fresh key. Mocks should explicitly return NOT_IMPLEMENTED for unsupported actions.

**Pagination.** P below means both cursor (opaque string or null initially) and limit (integer 1–100). A page has items and next_cursor, null at end. Cursors bind to actor, operation, filters and sort. Invalid or mismatched cursors yield INVALID_ARGUMENT. Availability sorts by window start then UUID ascending, events by creation time then UUID ascending, cylinder sizes by sort_order then UUID, histories and bids by creation time then UUID descending. Other lists sort by stable entity UUID ascending. Statements page their entries while balance represents the entire account. All IDs and write keys are UUIDs. K denotes idempotency_key. All user methods require a signed-in principal. Admin and partner memberships and rider approval come from the database.

| Operation | Arguments | Success | Actor / guard when implemented |
|---|---|---|---|
| list_addresses | P | page(Address) | Own customer |
| list_cylinder_sizes / list_service_zones | P | page(CylinderSize) / page(ServiceZone) | Authenticated, active catalog |
| list_pickup_availability | zone_id, size_id, local_date, P | page(PickupSlot) | Customer, eligible capacity |
| preview_order | size_id, address_id, fulfillment_mode, slot_id | quote_id, partner_id, refill_paisa, bid_min_paisa, bid_max_paisa, commission_mode, commission_value, expires_at | Customer, platform chooses partner |
| create_order | preview_order arguments, quote_id, payment_method, K | Order | Own customer; reject stale quote |
| get_order / list_orders | order_id / P | Order / page(Order) | Visible orders only |
| list_order_events | order_id, P | page(TimelineEvent) | Visible order |
| list_rider_requests | P | page(coarse feed item) | Approved available rider in zone, released only |
| list_order_bids | order_id, P | page(RiderBid) | Own customer or admin |
| submit_bid | order_id, amount_paisa, K | RiderBid | Approved available in-zone rider; offer within bounds |
| accept_bid | order_id, bid_id, K | Order | Own customer; exact quoted bid, still valid |
| reschedule_scheduled_order | order_id, new_slot_id, K | Order | Owner before dispatch |
| cancel_scheduled_order | order_id, K | Order | Owner before dispatch |
| release_due_scheduled_orders / flag_missed_pickup_windows | batch_limit (1–100) | processed_count | Trusted scheduler only, repeat-safe by order |
| transition_rider_order | order_id, event, K | Order | Assigned rider; confirm_pickup, arrive_at_partner or start_return |
| confirm_partner_refill | order_id, public_code, K | Order | Active assigned partner operator; at_partner |
| confirm_customer_receipt | order_id, K | Order | Owner; return_in_progress |
| admin_override | order_id, action, reason, K | Order | Active admin, nonblank reason; cancel, flag_failed or resolve_delivery. Resolution records independent audit |
| read_my_wallet_demo / read_my_earnings_demo | P | WalletStatement / EarningsStatement | Owner customer / rider respectively |

No client subscribes to raw tables in B1. Future authorized notifications should invalidate and refetch the scoped projection using the current session. Never expose addresses or ledgers through a channel. On reconnect, refetch order and timeline. Transport/channel names will ship with a verified integration version. B1 mocks can refresh after a local action.

Role guards in the table are requirements for future server behavior. The SQL access matrix and evidence are in [the B1 report](../backend/B1.md). Version any change to a published signature, provide migration notes and obtain review before Antigravity adopts it.

## B2 implemented RPC behavior

### Rider bidding

Use an authenticated session and call the public RPCs with the exact keys in the operation table. The four bidding methods return their strict success payloads directly. The adapter maps PostgREST errors into the shared envelope. Map SQLSTATE `42501` to `FORBIDDEN` for authenticated callers, `P0002` to `NOT_FOUND`, `22023` to `INVALID_ARGUMENT`, and business conflicts with `40001` to `CONFLICT`. An anonymous HTTP 401 maps to `UNAUTHENTICATED`.

The feed contains coarse order fields. Submit an integer-paisa amount and a UUID idempotency key. The owner sees the bid comparison and accepts an offer by ID. Acceptance returns `rider_assigned` with the winning quote and rider ID. Reuse the same key and arguments to retry. Both list RPCs currently support the first page with `cursor: null` and enforce the supplied limit. Cursor continuation is pending.

The bidding migration targets local verification. Hosted rollout requires separate approval.

Authenticated customers call the public Data API wrappers `public.preview_order(size_id, address_id, fulfillment_mode, slot_id)` and `public.create_order(size_id, address_id, fulfillment_mode, slot_id, quote_id, payment_method, idempotency_key)`. The wrappers are the only client-executable functions. They call protected `app_private` helpers internally, while direct client `EXECUTE` on those helpers is revoked. The preview chooses the nearest approved active synthetic partner with an active size tariff, validates the address against an enabled Karachi demo zone, and returns integer-paisa price bounds with a ten-minute expiry. Order creation revalidates the quote, snapshots the address and tariff, creates ASAP orders in `bidding_open`, creates scheduled orders in `scheduled`, and reserves scheduled capacity under a row lock. Repeating an identical create request with the same key returns the original result. Reusing a key with a different quote or payment method returns a conflict. The wrappers return only the strict published projection with UTC `Z` timestamps and never expose private tables or service-role credentials.

The original B2 functions are implemented in `supabase/migrations/20261203000100_b2_quote_and_order.sql`. Public exposure, effective grant hardening, and strict JSON/timestamp projection are implemented in the forward-only `supabase/migrations/20261204000100_b2_public_rpc_contract_fix.sql`. The public `list_pickup_availability(zone_id,size_id,local_date,cursor,limit)`, `reschedule_scheduled_order(order_id,new_slot_id,idempotency_key)`, and `cancel_scheduled_order(order_id,idempotency_key)` wrappers are implemented in `supabase/migrations/20261204000200_b2_schedule_dispatch.sql`. Availability returns strict `page(PickupSlot)` JSON for future capacity-bearing Karachi slots. Rescheduling locks old and new slots in deterministic UUID order, reserves the new slot before releasing the old slot, and is allowed only before dispatch. Cancellation releases the reserved slot exactly once. `app_private.release_due_scheduled_orders(batch_limit)` is server-only and repeat-safe. Rider bidding, lifecycle, settlement, notification, location and admin workflows remain mocked or planned.
