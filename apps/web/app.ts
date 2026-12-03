import "./style.css";
import { createClient, type Session } from "@supabase/supabase-js";
declare const __ROLE__: "customer" | "rider" | "partner" | "admin";
const role = __ROLE__;
const titles = {
  customer: "Customer",
  rider: "Rider",
  partner: "Refill Partner",
  admin: "Admin",
};
const headings = {
  customer: "Your cylinder pickup",
  rider: "Your delivery round",
  partner: "Refill operations",
  admin: "Service operations",
};
const descriptions = {
  customer:
    "Manage pickup addresses and follow your cylinder from collection to return.",
  rider: "Review your approval status and assigned deliveries.",
  partner: "Review cylinders assigned to your refill station.",
  admin: "Monitor orders across the Karachi service area.",
};
const $ = <T extends HTMLElement>(selector: string) =>
  document.querySelector<T>(selector)!;
$("#role").textContent = titles[role];
$("h1").textContent = headings[role];
$("#description").textContent = descriptions[role];
document.title = "Gas Connect " + titles[role];
const screen = $("#screen"),
  message = $("#message");
const url = import.meta.env.VITE_SUPABASE_URL,
  key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
const db =
  url && key
    ? createClient(url, key, {
        auth: { storageKey: "gc-" + role, detectSessionInUrl: false },
      })
    : null;
let revision = 0;
function node(tag: string, text: string) {
  const el = document.createElement(tag);
  el.textContent = text;
  return el;
}
function button(label: string, fn: () => void, secondary = false) {
  const el = document.createElement("button");
  el.type = "button";
  el.textContent = label;
  if (secondary) el.className = "secondary";
  el.onclick = fn;
  return el;
}
function field(
  form: HTMLFormElement,
  title: string,
  type: string,
  name: string,
  autocomplete?: string,
) {
  const label = node("label", title),
    input = document.createElement("input");
  input.type = type;
  input.name = name;
  input.required = true;
  if (autocomplete) input.setAttribute("autocomplete", autocomplete);
  label.append(input);
  form.append(label);
  return input;
}
function submit(
  form: HTMLFormElement,
  label: string,
  action: () => Promise<void>,
) {
  const el = document.createElement("button");
  el.textContent = label;
  form.append(el);
  form.onsubmit = async (e) => {
    e.preventDefault();
    if (el.disabled) return;
    if (!navigator.onLine) {
      message.textContent = "Reconnect before submitting.";
      return;
    }
    el.disabled = true;
    message.textContent = "";
    try {
      await action();
    } catch (error) {
      if (form.isConnected)
        message.textContent =
          error instanceof Error
            ? error.message
            : "Request failed. Please try again.";
    } finally {
      el.disabled = false;
    }
  };
}
function login(register = false) {
  screen.replaceChildren(
    node("h2", register ? "Create customer account" : "Sign in"),
  );
  message.textContent = "";
  const form = document.createElement("form");
  screen.append(form);
  const email = field(form, "Email address", "email", "email", "email"),
    password = field(
      form,
      "Password",
      "password",
      "password",
      register ? "new-password" : "current-password",
    );
  submit(form, register ? "Create account" : "Sign in", async () => {
    if (!db)
      throw Error(
        "This installation needs a Supabase connection. Contact the project administrator.",
      );
    const credentials = { email: email.value.trim(), password: password.value };
    const result = register
      ? await db.auth.signUp(credentials)
      : await db.auth.signInWithPassword(credentials);
    if (result.error) throw result.error;
    if (register && !result.data.session) {
      login();
      message.textContent = "Check your email to confirm registration.";
    }
  });
  if (role === "customer") {
    const actions = node("div", "");
    actions.className = "actions";
    actions.append(
      button(
        register ? "Back to sign in" : "Create account",
        () => login(!register),
        true,
      ),
    );
    screen.append(actions);
  }
}
const tabs = [
  "Orders",
  "Notifications",
  "Profile",
  ...(role === "customer" ? ["Addresses", "Cylinder sizes"] : []),
  ...(role === "rider" ? ["Rider status"] : []),
];
const when = (time: string) =>
  new Intl.DateTimeFormat("en-PK", {
    dateStyle: "medium",
    timeStyle: "short",
    timeZone: "Asia/Karachi",
  }).format(new Date(time)) + " PKT";
async function workspace(session: Session, tab = "Orders") {
  const run = ++revision;
  screen.replaceChildren(node("p", "Checking account access…"));
  message.textContent = "";
  if (!db) return;
  const exit = button(
    "Sign out",
    async () => {
      const { error } = await db!.auth.signOut({ scope: "local" });
      if (error) message.textContent = error.message;
    },
    true,
  );
  try {
    const { data, error } = await db
      .from("user_roles")
      .select("role")
      .eq("user_id", session.user.id)
      .eq("role", role)
      .eq("status", "active")
      .maybeSingle();
    if (run !== revision) return;
    if (error) throw error;
    if (!data) {
      screen.replaceChildren(
        node("h2", "Access unavailable"),
        node("p", "Your account needs an active " + titles[role] + " role."),
        exit,
      );
      return;
    }
    const nav = document.createElement("nav");
    nav.ariaLabel = "Workspace";
    for (const t of tabs) {
      const b = button(t, () => void workspace(session, t), t !== tab);
      if (t === tab) b.setAttribute("aria-current", "page");
      nav.append(b);
    }
    screen.replaceChildren(nav, node("h2", tab), node("p", "Loading…"), exit);
    const result = await readTab(tab, session.user.id);
    if (run !== revision) return;
    if (result.error) throw result.error;
    const list = node("div", "");
    for (const row of result.data ?? []) {
      const item = node("article", "");
      for (const [label, value] of Object.entries(row)) {
        if (value === null) continue;
        const text = label.endsWith("_at")
          ? when(String(value))
          : String(value).replaceAll("_", " ");
        item.append(node("p", label.replaceAll("_", " ") + ": " + text));
      }
      list.append(item);
    }
    if (!list.children.length)
      list.append(
        node("p", "No " + tab.toLowerCase() + " available for this account."),
      );
    screen.replaceChildren(nav, node("h2", tab), list);
    if (tab === "Addresses") addressForm(() => void workspace(session, tab));
    if (tab === "Profile") {
      const form = document.createElement("form"),
        name = field(form, "Display name", "text", "name");
      screen.append(form);
      submit(form, "Save name", async () => {
        const { error } = await db!
          .from("profiles")
          .update({ display_name: name.value.trim() })
          .eq("user_id", session.user.id);
        if (error) throw error;
        await workspace(session, tab);
      });
    }
    screen.append(exit);
  } catch (error) {
    if (run === revision) {
      screen.replaceChildren(
        node("h2", "Workspace unavailable"),
        button("Try again", () => void workspace(session, tab)),
        exit,
      );
      message.textContent =
        error && typeof error === "object" && "message" in error
          ? String(error.message)
          : "Could not load this workspace.";
    }
  }
}
async function readTab(tab: string, id: string) {
  const client = db!;
  switch (tab) {
    case "Notifications":
      return client
        .from("notifications")
        .select("type,read_at")
        .eq("recipient_id", id)
        .limit(100);
    case "Profile":
      return client.from("profiles").select("display_name").eq("user_id", id);
    case "Addresses":
      return client
        .from("customer_addresses")
        .select("label,address_text")
        .eq("customer_id", id)
        .is("archived_at", null)
        .order("label");
    case "Cylinder sizes":
      return client
        .from("cylinder_sizes")
        .select("label,nominal_kg")
        .eq("active", true)
        .order("sort_order");
    case "Rider status":
      return client
        .from("rider_profiles")
        .select("review_status,availability,completed_count")
        .eq("user_id", id);
    default: {
      let query = client
        .from("orders")
        .select(
          "public_code,status,fulfillment_mode,pickup_window_start_at,pickup_window_end_at,estimated_return_at",
        );
      if (role === "customer") query = query.eq("customer_id", id);
      if (role === "rider") query = query.eq("assigned_rider_id", id);
      if (role === "partner") {
        const memberships = await client
          .from("partner_memberships")
          .select("partner_id")
          .eq("user_id", id)
          .eq("status", "active");
        if (memberships.error) throw memberships.error;
        if (!memberships.data.length) return { data: [], error: null };
        query = query.in(
          "partner_id",
          memberships.data.map((m) => m.partner_id),
        );
      }
      return query.order("created_at", { ascending: false }).limit(100);
    }
  }
}
function addressForm(done: () => void) {
  const form = document.createElement("form");
  screen.append(form);
  const label = field(form, "Address label", "text", "label"),
    address = field(form, "Street address", "text", "address");
  const lat = field(form, "Latitude", "number", "lat"),
    lng = field(form, "Longitude", "number", "lng");
  for (const [input, max] of [
    [lat, 90],
    [lng, 180],
  ] as const) {
    input.min = String(-max);
    input.max = String(max);
    input.step = "any";
  }
  submit(form, "Add address", async () => {
    const { error } = await db!
      .from("customer_addresses")
      .insert({
        label: label.value.trim(),
        address_text: address.value.trim(),
        lat: lat.valueAsNumber,
        lng: lng.valueAsNumber,
        source: "user_pin",
      });
    if (error) throw error;
    done();
  });
}
function connectivity() {
  $("#connection").textContent = navigator.onLine
    ? ""
    : "Offline · Reconnect to load account data or submit changes.";
}
addEventListener("offline", connectivity);
addEventListener("online", connectivity);
connectivity();
if (db) {
  db.auth.onAuthStateChange((_event, session) => {
    revision++;
    if (session)
      setTimeout(() => {
        if (session && revision === generation) void workspace(session);
      }, 0);
    else login();
    const generation = revision;
  });
} else login();
if ("serviceWorker" in navigator) {
  navigator.serviceWorker
    .register("./sw.js")
    .then((reg) => {
      function offer() {
        if (!reg.waiting || !navigator.serviceWorker.controller) return;
        const update = button("Refresh to update", () =>
          reg.waiting?.postMessage("activate"),
        );
        document.querySelector("footer")!.replaceChildren(update);
      }
      offer();
      reg.addEventListener("updatefound", () =>
        reg.installing?.addEventListener("statechange", offer),
      );
      navigator.serviceWorker.addEventListener(
        "controllerchange",
        () => location.reload(),
        { once: true },
      );
    })
    .catch(() => {
      $("#connection").textContent =
        "Offline app installation is unavailable in this browser.";
    });
}
