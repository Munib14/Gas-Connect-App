import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { operations } from "@gas-connect/contracts/operations";

const key = process.env.B1_LOCAL_ANON_KEY;
assert.ok(key, "Supply the local Supabase anon key");
async function post(path, body, token = key, expected = 200) {
  const response = await fetch("http://127.0.0.1:54321" + path, {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(15000),
    headers: { apikey: key, Authorization: "Bearer " + token, "Content-Type": "application/json", Prefer: "return=representation" },
    body: JSON.stringify(body),
  });
  const result = await response.json();
  assert.equal(response.status, expected, path + " status, code " + (result?.code ?? "none"));
  return result;
}
async function signup() {
  const session = await post("/auth/v1/signup", {
    email: "bid-" + randomUUID() + "@example.com", password: randomUUID(),
  });
  assert.match(session.user.id, /^[0-9a-f-]{36}$/);
  assert.ok(session.access_token);
  return { id: session.user.id, token: session.access_token };
}
async function rpc(name, args, actor, expected = 200) {
  const result = await post("/rest/v1/rpc/" + name, operations[name].input.parse(args), actor.token, expected);
  return expected === 200 ? operations[name].output.parse(result) : result;
}
const [customer, outsider, rider, rival] = await Promise.all(Array.from({ length: 4 }, signup));
const zone = "10000000-0000-4000-8000-000000000001";
execFileSync("docker", ["exec", "-i", "supabase_db_gas-connect-demo", "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1"], {
  input: `begin;
    insert into public.user_roles(user_id,role) values ('${rider.id}','rider'),('${rival.id}','rider');
    insert into public.rider_profiles(user_id,zone_id,review_status,availability)
      values ('${rider.id}','${zone}','approved',true),('${rival.id}','${zone}','approved',true);
    commit;`,
});
const [address] = await post("/rest/v1/customer_addresses", {
  label: "Synthetic bidding test", address_text: "Demo address", lat: 24.861, lng: 67.011, source: "demo_seed",
}, customer.token, 201);
const checkout = { address_id: address.id, size_id: "20000000-0000-4000-8000-000000000001", fulfillment_mode: "asap", slot_id: null };
const quote = await rpc("preview_order", checkout, customer);
const order = await rpc("create_order", {
  ...checkout, quote_id: quote.quote_id, payment_method: "cod_demo", idempotency_key: randomUUID(),
}, customer);
const page = { cursor: null, limit: 100 };
await rpc("list_rider_requests", page, {}, 401);
await rpc("list_rider_requests", page, outsider, 403);
assert.ok((await rpc("list_rider_requests", page, rider)).items.some(item => item.order_id === order.id));
const bidArgs = { order_id: order.id, amount_paisa: quote.bid_min_paisa, idempotency_key: randomUUID() };
await rpc("submit_bid", { ...bidArgs, amount_paisa: 0 }, rider, 400);
const bid = await rpc("submit_bid", bidArgs, rider);
const second = await rpc("submit_bid", { ...bidArgs, idempotency_key: randomUUID() }, rival);
assert.equal((await rpc("submit_bid", bidArgs, rider)).id, bid.id);
const listArgs = { ...page, order_id: order.id };
assert.equal((await rpc("list_order_bids", listArgs, outsider, 500)).code, "P0002");
assert.equal((await rpc("list_order_bids", listArgs, customer)).items.length, 2);
const accept = { order_id: order.id, bid_id: bid.id, idempotency_key: randomUUID() };
assert.equal((await rpc("accept_bid", accept, outsider, 500)).code, "P0002");
const [assigned, retry] = await Promise.all([rpc("accept_bid", accept, customer), rpc("accept_bid", accept, customer)]);
assert.deepEqual(assigned, retry);
assert.equal(assigned.status, "rider_assigned");
assert.equal(assigned.assigned_rider_id, rider.id);
assert.deepEqual(assigned.quote, bid.quote);
assert.equal((await rpc("accept_bid", { ...accept, bid_id: second.id, idempotency_key: randomUUID() }, customer, 500)).code, "40001");
const final = (await rpc("list_order_bids", listArgs, customer)).items;
assert.equal(final.filter(item => item.status === "accepted").length, 1);
assert.equal(final.find(item => item.id === second.id).status, "declined");
console.log("HTTP passed: checkout, rider feed, role denial, bid bounds, retries, ownership, parallel acceptance and one winner.");
