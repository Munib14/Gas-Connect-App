import test from "node:test";
import assert from "node:assert/strict";
import { formatPKR, formatKarachi, Utc, PickupWindow, Paisa, Quote, DemoLabel, envelope, ApiError } from "@gas-connect/contracts";
import { operations } from "@gas-connect/contracts/operations";

const id = "11000000-0000-4000-8000-000000000001";
test("PKR uses integer paisa including negative and safe upper bound", () => {
  assert.equal(formatPKR(250000), "PKR 2,500.00");
  assert.equal(formatPKR(-1), "-PKR 0.01");
  assert.equal(formatPKR(Number.MAX_SAFE_INTEGER), "PKR 90,071,992,547,409.91");
  for (const n of [-1, 1.5, Number.MAX_SAFE_INTEGER + 1]) assert.equal(Paisa.safeParse(n).success, false);
});
test("UTC wire format and Karachi date rollover", () => {
  assert.match(formatKarachi("2026-11-30T20:00:00Z"), /1 Dec 2026.*01:00/);
  for (const s of ["2026-11-30T20:00:00", "2026-11-30T20:00:00+05:00"]) assert.equal(Utc.safeParse(s).success, false);
  assert.equal(PickupWindow.safeParse({ starts_at: "2026-11-30T20:00:00Z", ends_at: "2026-11-30T20:00:00Z", display_timezone: "Asia/Karachi" }).success, false);
});
test("booking requires the correct slot shape and rejects client-supplied prices", () => {
  const args = { address_id: id, size_id: id, fulfillment_mode: "scheduled", slot_id: id, quote_id: id, payment_method: "wallet_demo", idempotency_key: id };
  const schema = operations.create_order.input;
  assert.ok(schema.safeParse(args).success);
  for (const patch of [{ slot_id: null }, { fulfillment_mode: "asap" }, { total_paisa: 1 }]) assert.equal(schema.safeParse({ ...args, ...patch }).success, false);
  assert.ok(schema.safeParse({ ...args, slot_id: null, fulfillment_mode: "asap" }).success);
});
test("commission is already included in fare", () => {
  const q = { label: DemoLabel.value, currency: "PKR", refill_paisa: 250000, delivery_paisa: 30000, commission_paisa: 5000, rider_net_paisa: 25000, total_paisa: 280000 };
  assert.ok(Quote.safeParse(q).success);
  assert.equal(Quote.safeParse({ ...q, total_paisa: 285000 }).success, false);
});
test("strict envelope, pagination and required override reason", () => {
  assert.ok(envelope(Quote).safeParse({ ok: false, error: ApiError.parse({ code: "NOT_IMPLEMENTED", message: "B2 pending", retryable: false }) }).success);
  assert.equal(operations.list_orders.input.safeParse({ cursor: null, limit: 101 }).success, false);
  assert.equal(operations.admin_override.input.safeParse({ order_id: id, idempotency_key: id, action: "cancel", reason: " " }).success, false);
});
