import { spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { randomBytes } from "node:crypto";
import { createServer } from "node:net";

// Always start a new loopback-only cluster. Never consume a project/database URL.
const dir = mkdtempSync(join(tmpdir(), "gas-connect-b1-"));
const data = join(dir, "data");
const password = randomBytes(32).toString("hex");
const passwordFile = join(dir, "bootstrap-password");
writeFileSync(passwordFile, password, { mode: 0o600 });
const probe = createServer();
await new Promise((resolve, reject) => probe.once("error", reject).listen(0, "127.0.0.1", resolve));
const port = String(probe.address().port);
await new Promise(resolve => probe.close(resolve));
const env = { ...process.env, PGPASSWORD: password, PGCLIENTENCODING: "UTF8" };
function run(bin, args, input) {
  console.log("Running", bin, args.includes("-f") ? args.at(-1) : "");
  // On Windows a postmaster can inherit pg_ctl's pipes and keep the caller waiting.
  const stdio = bin === "pg_ctl" ? "ignore" : ["pipe", "pipe", "pipe"];
  const result = spawnSync(bin, args, { env, input, timeout: 60000, encoding: "utf8", stdio });
  if (result.error || result.status !== 0) throw new Error(result.error?.message ?? (result.stderr || result.stdout || bin + " failed"));
  return result;
}
const sql = ["-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", port, "-U", "postgres", "-d", "postgres"];
let running = false;
try {
  run("initdb", ["-D", data, "-U", "postgres", "-A", "scram-sha-256", "--pwfile", passwordFile, "--no-locale", "-E", "UTF8"]);
  run("pg_ctl", ["-D", data, "-l", join(dir,"postgres.log"), "-o", "-h 127.0.0.1 -p " + port, "-w", "start"]);
  running = true;
  run("psql", sql, `
    create role anon; create role authenticated;
    create schema auth;
    create table auth.users(id uuid primary key, raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid
    $$;
    grant usage on schema auth to anon,authenticated;
    alter default privileges in schema public grant all on tables to anon,authenticated;
  `);
  for (const name of readdirSync("supabase/migrations").sort()) {
    run("psql", [...sql, "-1", "-f", "supabase/migrations/" + name]);
    console.log("Applied", name);
  }
  for (let i = 0; i < 2; i++) run("psql", [...sql, "-1", "-f", "supabase/seed.sql"]);
  run("psql", [...sql, "-f", "supabase/tests/foundation.sql"]);
  const b2 = run("psql", [...sql, "-At", "-f", "supabase/tests/b2_quote_order.sql"]);
  const orderJson = b2.stdout.match(/B2_ORDER_JSON=(\{[^\r\n]+\})/)?.[1];
  const previewJson = b2.stdout.match(/B2_PREVIEW_JSON=(\{[^\r\n]+\})/)?.[1];
  if (!orderJson || !previewJson) throw new Error("B2 contract JSON sentinel was not emitted");
  const { Order } = await import("@gas-connect/contracts");
  const { operations } = await import("@gas-connect/contracts/operations");
  Order.parse(JSON.parse(orderJson));
  operations.preview_order.output.parse(JSON.parse(previewJson));
  console.log("B2 preview_order and create_order results passed strict runtime contract parsing.");
  const schedule = run("psql", [...sql, "-At", "-f", "supabase/tests/b2_schedule_dispatch.sql"]);
  const availabilityJson = schedule.stdout.match(/B2_AVAIL_JSON=(\{[^\r\n]+\})/)?.[1];
  if (!availabilityJson) throw new Error("B2 availability JSON sentinel was not emitted");
  const { PickupSlot, page } = await import("@gas-connect/contracts");
  page(PickupSlot).parse(JSON.parse(availabilityJson));
  console.log("B2 availability result passed strict runtime contract parsing.");
  console.log("Seed replay and PostgreSQL foundation assertions passed.");
} finally {
  if (running) run("pg_ctl", ["-D", data, "-m", "fast", "-w", "stop"]);
  rmSync(dir, { recursive: true, force: true });
}
