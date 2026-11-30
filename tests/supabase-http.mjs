import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";

// Use only this project's loopback stack. Supply its local anon key through the environment.
const base = "http://127.0.0.1:54321";
const apikey = process.env.B1_LOCAL_ANON_KEY;
assert.ok(apikey, "B1_LOCAL_ANON_KEY is required");
const fixtures = [];
async function request(path, { token, method = "GET", body } = {}) {
  return fetch(base + path, { method, redirect: "error", headers: {
    apikey, Authorization: "Bearer " + (token ?? apikey), "Content-Type": "application/json",
  }, body: body && JSON.stringify(body) });
}
try {
  for (let i = 0; i < 2; i++) {
    const response = await request("/auth/v1/signup", { method: "POST", body: {
      email: "b1-" + randomUUID() + "@example.com", password: randomUUID(), data: { role: "admin" },
    } });
    assert.equal(response.status, 200, "local signup must succeed");
    const session = await response.json();
    assert.match(session.user.id, /^[0-9a-f-]{36}$/);
    fixtures.push({ id: session.user.id, token: session.access_token });
    assert.ok(session.access_token, "local signup must return a session");
  }
  const [a,b] = fixtures;
  const roles = await request("/rest/v1/user_roles?select=role,user_id", a);
  assert.equal(roles.status, 200);
  assert.deepEqual(await roles.json(), [{ role: "customer", user_id: a.id }]);
  const insert = await request("/rest/v1/customer_addresses", { token: b.token, method: "POST", body: {
    label: "HTTP test", address_text: "Synthetic HTTP fixture", lat: 0, lng: 0, source: "demo_seed",
  } });
  assert.equal(insert.status, 201);
  for (const [principal, count] of [[a,0],[b,1]]) {
    const rows = await request("/rest/v1/customer_addresses?select=id&customer_id=eq." + b.id, principal);
    assert.equal(rows.status, 200);
    assert.equal((await rows.json()).length, count);
  }
  const anon = await request("/rest/v1/customer_addresses?select=id");
  assert.ok([401,403].includes(anon.status));
  console.log("Local Auth signup, JWT role isolation, owner address access and anonymous denial passed.");
} finally {
  for (const { id } of fixtures) {
    execFileSync("docker", ["exec", "-i", "supabase_db_gas-connect-demo", "psql", "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1"], {
      input: `begin; delete from public.customer_addresses where customer_id='${id}';
        delete from public.user_roles where user_id='${id}'; delete from public.profiles where user_id='${id}';
        delete from auth.users where id='${id}'; commit;`, stdio: ["pipe","ignore","inherit"],
    });
  }
}
