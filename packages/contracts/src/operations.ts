import { z } from "zod";
import { Address, CylinderSize, EarningsStatement, FulfillmentMode, Id, Order, PageInput, Paisa, PaymentMethod,
  PickupSlot, PickupWindow, RiderBid, ServiceZone, TimelineEvent, Utc, WalletStatement, page } from "./index.ts";

const key = { idempotency_key: Id };
const order = { order_id: Id };
const change = z.strictObject({ ...order, ...key });
const checkout = z.strictObject({
  size_id: Id, address_id: Id, fulfillment_mode: FulfillmentMode, slot_id: Id.nullable(),
}).refine(a => (a.fulfillment_mode === "scheduled") === (a.slot_id !== null), "Scheduled checkout requires a slot");
const batch = z.strictObject({ batch_limit: z.int().min(1).max(100) });
const batchResult = z.strictObject({ processed_count: z.int().nonnegative() });
const operation = <I extends z.ZodType, O extends z.ZodType>(input: I, output: O) => ({ input, output });
const feedItem = z.strictObject({ order_id: Id, zone_id: Id, size_id: Id, window: PickupWindow.nullable(), bid_closes_at: Utc });
export const operations = {
  list_addresses: operation(PageInput, page(Address)),
  list_cylinder_sizes: operation(PageInput, page(CylinderSize)),
  list_service_zones: operation(PageInput, page(ServiceZone)),
  list_pickup_availability: operation(PageInput.extend({ zone_id: Id, size_id: Id, local_date: z.iso.date() }), page(PickupSlot)),
  preview_order: operation(checkout, z.strictObject({ quote_id: Id, partner_id: Id, refill_paisa: Paisa,
    bid_min_paisa: Paisa, bid_max_paisa: Paisa, commission_mode: z.enum(["fixed_paisa","percentage_bps"]), commission_value: Paisa, expires_at: Utc,
    display_timezone: z.literal("Asia/Karachi") })),
  create_order: operation(checkout.safeExtend({ quote_id: Id, payment_method: PaymentMethod, ...key }), Order),
  get_order: operation(z.strictObject(order), Order),
  list_orders: operation(PageInput, page(Order)),
  list_order_events: operation(PageInput.extend(order), page(TimelineEvent)),
  list_rider_requests: operation(PageInput, page(feedItem)),
  list_order_bids: operation(PageInput.extend(order), page(RiderBid)),
  submit_bid: operation(change.extend({ amount_paisa: Paisa }), RiderBid),
  accept_bid: operation(change.extend({ bid_id: Id }), Order),
  reschedule_scheduled_order: operation(change.extend({ new_slot_id: Id }), Order),
  cancel_scheduled_order: operation(change, Order),
  release_due_scheduled_orders: operation(batch, batchResult),
  flag_missed_pickup_windows: operation(batch, batchResult),
  transition_rider_order: operation(change.extend({ event: z.enum(["confirm_pickup","arrive_at_partner","start_return"]) }), Order),
  confirm_partner_refill: operation(change.extend({ public_code: z.string().min(1) }), Order),
  confirm_customer_receipt: operation(change, Order),
  admin_override: operation(change.extend({ action: z.enum(["cancel","flag_failed","resolve_delivery"]), reason: z.string().trim().min(1) }), Order),
  read_my_wallet_demo: operation(PageInput, WalletStatement),
  read_my_earnings_demo: operation(PageInput, EarningsStatement),
} as const;

export type Operation = keyof typeof operations;
export type Input<K extends Operation> = z.input<(typeof operations)[K]["input"]>;
export type Output<K extends Operation> = z.output<(typeof operations)[K]["output"]>;
