import { z } from "zod";

export const Id = z.uuid();
export const Utc = z.iso.datetime();
export const Timezone = z.literal("Asia/Karachi");
export const DemoLabel = z.literal("DEMO CREDIT / NOT REAL MONEY");
export const Paisa = z.int().nonnegative();
export const Role = z.enum(["customer", "rider", "partner", "admin"]);
export const FulfillmentMode = z.enum(["asap", "scheduled"]);
export const OrderStatus = z.enum(["scheduled", "bidding_open", "rider_assigned", "pickup_confirmed", "at_partner",
  "refill_confirmed", "return_in_progress", "delivered", "completed", "cancelled", "expired", "failed"]);
export const PaymentMethod = z.enum(["wallet_demo", "online_demo", "cod_demo"]);
export const Address = z.strictObject({
  id: Id, customer_id: Id, label: z.string().trim().min(1), address_text: z.string().trim().min(1),
  lat: z.number().min(-90).max(90), lng: z.number().min(-180).max(180),
  source: z.enum(["demo_seed", "user_pin", "geocoded"]), archived_at: Utc.nullable(),
});
export const CylinderSize = z.strictObject({ id: Id, label: z.string(), nominal_kg: z.number().positive(), sort_order: z.int(), active: z.boolean() });
export const ServiceZone = z.strictObject({
  id: Id, name: z.string(), city: z.literal("Karachi"), center_lat: Address.shape.lat, center_lng: Address.shape.lng,
  radius_m: z.int().positive(), enabled: z.boolean(), demo_only: z.literal(true),
});
export const PickupWindow = z.strictObject({ starts_at: Utc, ends_at: Utc, display_timezone: Timezone })
  .refine(w => Date.parse(w.starts_at) < Date.parse(w.ends_at), "Pickup must end after it starts");
export const PickupSlot = z.strictObject({ id: Id, zone_id: Id, window: PickupWindow, remaining: z.int().positive() });
export const Quote = z.strictObject({
  currency: z.literal("PKR"), label: DemoLabel, refill_paisa: Paisa, delivery_paisa: Paisa,
  commission_paisa: Paisa, rider_net_paisa: Paisa, total_paisa: Paisa,
}).refine(q => q.refill_paisa + q.delivery_paisa === q.total_paisa && q.delivery_paisa - q.commission_paisa === q.rider_net_paisa,
  "Total and rider net must reconcile");
export const RiderBid = z.strictObject({
  id: Id, order_id: Id, rider_id: Id, display_name: z.string(), avatar_path: z.string().nullable(),
  rating: z.number().min(0).max(5).nullable(), completed_count: z.int().nonnegative(), eta_minutes: z.int().nonnegative().nullable(),
  quote: Quote, expires_at: Utc, status: z.enum(["offered", "accepted", "declined", "withdrawn", "expired"]),
});
export const Order = z.strictObject({
  id: Id, public_code: z.string(), status: OrderStatus, fulfillment_mode: FulfillmentMode,
  size_id: Id, partner_id: Id, zone_id: Id, assigned_rider_id: Id.nullable(), window: PickupWindow.nullable(),
  estimated_return_at: Utc.nullable(), dispatch_at: Utc.nullable(), bid_closes_at: Utc.nullable(),
  refill_paisa: Paisa, quote: Quote.nullable(), version: z.int().positive(),
}).refine(o => o.fulfillment_mode === "scheduled" ? !!o.window && !!o.dispatch_at : !o.window && !o.dispatch_at && o.status !== "scheduled");
export const TimelineEvent = z.strictObject({ id: Id, order_id: Id, event_type: z.string(), from_status: OrderStatus.nullable(), to_status: OrderStatus.nullable(), created_at: Utc });
export const PageInput = z.strictObject({ cursor: z.string().min(1).nullable(), limit: z.int().min(1).max(100) });
export const page = <T extends z.ZodType>(item: T) => z.strictObject({ items: z.array(item), next_cursor: z.string().nullable() });
export const WalletEntry = z.strictObject({ id: Id, order_id: Id.nullable(), kind: z.string(), amount_delta_paisa: z.int(), created_at: Utc });
export const WalletStatement = z.strictObject({ label: DemoLabel, currency: z.literal("PKR"), balance_paisa: Paisa, entries: page(WalletEntry) });
export const RiderEarning = z.strictObject({ order_id: Id, fare_paisa: Paisa, commission_paisa: Paisa, rider_net_paisa: Paisa })
  .refine(e => e.fare_paisa - e.commission_paisa === e.rider_net_paisa);
export const EarningsStatement = z.strictObject({ label: DemoLabel, currency: z.literal("PKR"), entries: page(RiderEarning) });
export const ApiError = z.strictObject({
  code: z.enum(["UNAUTHENTICATED", "FORBIDDEN", "NOT_FOUND", "INVALID_ARGUMENT", "OUTSIDE_ZONE", "NO_PARTNER",
    "SLOT_UNAVAILABLE", "STALE_QUOTE", "CONFLICT", "EXPIRED", "INSUFFICIENT_DEMO_CREDIT", "NOT_IMPLEMENTED", "INTERNAL"]),
  message: z.string(), retryable: z.boolean(),
});
export const envelope = <T extends z.ZodType>(data: T) => z.discriminatedUnion("ok", [
  z.strictObject({ ok: z.literal(true), data }), z.strictObject({ ok: z.literal(false), error: ApiError }),
]);

export function formatPKR(paisa: number): string {
  const amount = BigInt(z.int().parse(paisa));
  const magnitude = amount < 0n ? -amount : amount;
  return (amount < 0n ? "-PKR " : "PKR ") + (magnitude / 100n).toLocaleString("en-US") + "." + String(magnitude % 100n).padStart(2, "0");
}

export function formatKarachi(utc: string): string {
  return new Intl.DateTimeFormat("en-GB", { timeZone: Timezone.value, dateStyle: "medium", timeStyle: "short" }).format(new Date(Utc.parse(utc)));
}

export type Role = z.infer<typeof Role>;
export type FulfillmentMode = z.infer<typeof FulfillmentMode>;
export type OrderStatus = z.infer<typeof OrderStatus>;
export type Address = z.infer<typeof Address>;
export type CylinderSize = z.infer<typeof CylinderSize>;
export type ServiceZone = z.infer<typeof ServiceZone>;
export type PickupSlot = z.infer<typeof PickupSlot>;
export type RiderBid = z.infer<typeof RiderBid>;
export type Quote = z.infer<typeof Quote>;
export type Order = z.infer<typeof Order>;
export type TimelineEvent = z.infer<typeof TimelineEvent>;
export type WalletStatement = z.infer<typeof WalletStatement>;
export type EarningsStatement = z.infer<typeof EarningsStatement>;
export type ApiError = z.infer<typeof ApiError>;
export type Result<T> = { ok: true; data: T } | { ok: false; error: ApiError };
