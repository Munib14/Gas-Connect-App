create schema app_private;
revoke all on schema app_private from public, anon, authenticated;
revoke create on schema public from public, anon, authenticated;

create type public.app_role as enum ('customer','rider','partner','admin');
create type public.order_status as enum ('scheduled','bidding_open','rider_assigned','pickup_confirmed','at_partner','refill_confirmed','return_in_progress','delivered','completed','cancelled','expired','failed');
create type public.fulfillment_mode as enum ('asap','scheduled');
-- Keep JSON numeric amounts exactly representable by the TypeScript clients.
create domain public.paisa as bigint check (value between 0 and 9007199254740991);
create table public.profiles (
  user_id uuid primary key references auth.users, display_name text not null default 'Demo user',
  avatar_path text, phone_optional text, created_at timestamptz not null default now()
);
create table public.user_roles (
  user_id uuid references public.profiles, role public.app_role,
  status text not null default 'active' check (status in ('active','suspended')),
  granted_by uuid references public.profiles, created_at timestamptz not null default now(),
  primary key(user_id,role)
);
create function app_private.register_customer() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(user_id) values (new.id);
  insert into public.user_roles(user_id,role) values (new.id,'customer');
  return new;
end $$;
create trigger register_customer after insert on auth.users for each row execute function app_private.register_customer();
insert into public.profiles(user_id) select id from auth.users on conflict do nothing;
insert into public.user_roles(user_id,role) select user_id,'customer' from public.profiles on conflict do nothing;

create table public.service_zones (
  id uuid primary key default gen_random_uuid(), name text not null, city text not null check(city='Karachi'),
  center_lat numeric not null check(center_lat between -90 and 90), center_lng numeric not null check(center_lng between -180 and 180),
  radius_m integer not null check(radius_m>0), enabled boolean not null default true, demo_only boolean not null default true check(demo_only)
);
create table public.rider_profiles (
  user_id uuid primary key references public.profiles, zone_id uuid references public.service_zones,
  review_status text not null default 'pending' check(review_status in ('pending','approved','rejected','suspended')),
  availability boolean not null default false, completed_count integer not null default 0 check(completed_count>=0),
  rating_summary numeric check(rating_summary between 0 and 5)
);
create table app_private.rider_verifications (
  id uuid primary key default gen_random_uuid(), rider_id uuid not null references public.rider_profiles,
  private_doc_ref text not null, status text not null, reviewer_id uuid references public.profiles, reviewed_at timestamptz
);
create table public.customer_addresses (
  id uuid primary key default gen_random_uuid(), customer_id uuid not null default auth.uid() references public.profiles,
  label text not null check(trim(label)<>''), address_text text not null check(trim(address_text)<>''),
  lat numeric not null check(lat between -90 and 90), lng numeric not null check(lng between -180 and 180),
  source text not null check(source in ('demo_seed','user_pin','geocoded')), archived_at timestamptz
);
create table public.cylinder_sizes (
  id uuid primary key default gen_random_uuid(), label text not null, nominal_kg numeric not null check(nominal_kg>0),
  active boolean not null default true, sort_order integer not null
);
create unique index active_size_label on public.cylinder_sizes(lower(label)) where active;
create table public.partners (
  id uuid primary key default gen_random_uuid(), name text not null, location text not null,
  lat numeric not null check(lat between -90 and 90), lng numeric not null check(lng between -180 and 180),
  zone_id uuid not null references public.service_zones, approved boolean not null default false,
  active boolean not null default false, capacity_status text not null check(capacity_status in ('available','full')),
  demo_only boolean not null default true check(demo_only), unique(id,zone_id)
);
create table public.partner_memberships (
  partner_id uuid references public.partners, user_id uuid references public.profiles, status text not null check(status in ('active','suspended')),
  primary key(partner_id,user_id)
);
create table public.partner_prices (
  id uuid primary key default gen_random_uuid(), partner_id uuid not null references public.partners,
  cylinder_size_id uuid not null references public.cylinder_sizes, refill_price_paisa public.paisa not null check(refill_price_paisa>0),
  effective_from timestamptz not null, active boolean not null default true
);
create unique index current_tariff on public.partner_prices(partner_id,cylinder_size_id) where active;
create table app_private.pricing_policies (
  id uuid primary key default gen_random_uuid(), zone_id uuid not null references public.service_zones,
  bid_min_paisa public.paisa not null, bid_max_paisa public.paisa not null check(bid_max_paisa>=bid_min_paisa),
  commission_mode text not null, commission_value public.paisa not null,
  check ((commission_mode='fixed_paisa' and commission_value<=bid_min_paisa) or (commission_mode='percentage_bps' and commission_value<=10000)),
  valid_from timestamptz not null, enabled boolean not null default true, unique(id,zone_id)
);
create unique index current_pricing on app_private.pricing_policies(zone_id) where enabled;
create table app_private.schedule_policies (
  id uuid primary key default gen_random_uuid(), zone_id uuid not null references public.service_zones,
  min_notice_min integer not null check(min_notice_min>0), max_horizon_days integer not null check(max_horizon_days>0),
  slot_duration_min integer not null check(slot_duration_min>0), dispatch_lead_min integer not null check(dispatch_lead_min between 0 and min_notice_min),
  daily_open_local time not null, daily_close_local time not null check(daily_close_local>daily_open_local),
  effective_from timestamptz not null, enabled boolean not null default true, unique(id,zone_id)
);
create unique index current_schedule on app_private.schedule_policies(zone_id) where enabled;
create table public.pickup_slots (
  id uuid primary key default gen_random_uuid(), zone_id uuid not null references public.service_zones, policy_id uuid not null,
  starts_at timestamptz not null, ends_at timestamptz not null check(ends_at>starts_at), capacity integer not null check(capacity>=0),
  reserved_count integer not null default 0 check(reserved_count between 0 and capacity), enabled boolean not null default true,
  unique(zone_id,starts_at,ends_at), unique(id,zone_id,policy_id,starts_at,ends_at),
  foreign key(policy_id,zone_id) references app_private.schedule_policies(id,zone_id)
);
create table public.orders (
  id uuid primary key default gen_random_uuid(), public_code text not null unique default gen_random_uuid()::text,
  customer_id uuid not null references public.profiles, zone_id uuid not null references public.service_zones,
  size_id uuid not null references public.cylinder_sizes, partner_id uuid not null, assigned_rider_id uuid references public.rider_profiles,
  status public.order_status not null, fulfillment_mode public.fulfillment_mode not null,
  pickup_slot_id uuid, pickup_window_start_at timestamptz, pickup_window_end_at timestamptz,
  display_timezone text not null default 'Asia/Karachi' check(display_timezone='Asia/Karachi'), schedule_policy_id uuid,
  dispatch_at timestamptz, dispatched_at timestamptz, estimated_return_at timestamptz,
  pickup_snapshot jsonb not null check(jsonb_typeof(pickup_snapshot)='object'), dropoff_snapshot jsonb not null check(jsonb_typeof(dropoff_snapshot)='object'),
  tariff_snapshot_paisa public.paisa not null check(tariff_snapshot_paisa>0), selected_bid_paisa public.paisa, commission_paisa public.paisa, total_paisa public.paisa,
  pricing_policy_id uuid not null, bid_closes_at timestamptz, accepted_at timestamptz,
  created_at timestamptz not null default now(), version integer not null default 1 check(version>0),
  foreign key(partner_id,zone_id) references public.partners(id,zone_id),
  foreign key(pricing_policy_id,zone_id) references app_private.pricing_policies(id,zone_id),
  foreign key(pickup_slot_id,zone_id,schedule_policy_id,pickup_window_start_at,pickup_window_end_at)
    references public.pickup_slots(id,zone_id,policy_id,starts_at,ends_at),
  unique(id,customer_id), unique(id,assigned_rider_id),
  check ((fulfillment_mode='asap' and num_nonnulls(pickup_slot_id,schedule_policy_id,pickup_window_start_at,pickup_window_end_at,dispatch_at)=0)
    or (fulfillment_mode='scheduled' and num_nonnulls(pickup_slot_id,schedule_policy_id,pickup_window_start_at,pickup_window_end_at,dispatch_at)=5
    and pickup_window_start_at>created_at and dispatch_at<=pickup_window_start_at and (dispatched_at is null or dispatched_at>=dispatch_at)
    and (bid_closes_at is null or bid_closes_at<=pickup_window_end_at))),
  check(status<>'scheduled' or (fulfillment_mode='scheduled' and dispatched_at is null and assigned_rider_id is null)),
  check(fulfillment_mode<>'scheduled' or status in ('scheduled','expired','failed','cancelled') or dispatched_at is not null),
  check(status not in ('scheduled','bidding_open') or assigned_rider_id is null),
  check(status not in ('rider_assigned','pickup_confirmed','at_partner','refill_confirmed','return_in_progress','delivered','completed') or assigned_rider_id is not null),
  check(num_nonnulls(assigned_rider_id,selected_bid_paisa,commission_paisa,total_paisa,accepted_at) in (0,5)),
  check(commission_paisa<=selected_bid_paisa and total_paisa=tariff_snapshot_paisa+selected_bid_paisa)
);
create index due_orders on public.orders(dispatch_at) where status='scheduled';
create index customer_history on public.orders(customer_id,status,created_at);
create index assigned_orders on public.orders(assigned_rider_id);
create index partner_orders on public.orders(partner_id,status);
create index available_riders on public.rider_profiles(zone_id) where availability and review_status='approved';
create table public.rider_bids (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders, rider_id uuid not null references public.rider_profiles,
  amount_paisa public.paisa not null, status text not null check(status in ('offered','accepted','declined','withdrawn','expired')),
  created_at timestamptz not null default now(), expires_at timestamptz not null check(expires_at>created_at)
);
create unique index one_offer on public.rider_bids(order_id,rider_id) where status in ('offered','accepted');
create unique index one_winner on public.rider_bids(order_id) where status='accepted';
create index bid_list on public.rider_bids(order_id,status);
create table public.order_events (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders, actor_id uuid references public.profiles,
  actor_role public.app_role, event_type text not null, from_status public.order_status, to_status public.order_status,
  metadata jsonb not null default '{}', created_at timestamptz not null default now()
);
create table public.order_delivery_confirmations (
  order_id uuid primary key, customer_id uuid not null, confirmed_at timestamptz not null default now(), idempotency_key uuid not null,
  foreign key(order_id,customer_id) references public.orders(id,customer_id)
);
create table app_private.admin_overrides (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders, admin_id uuid not null references public.profiles,
  action text not null, reason text not null check(trim(reason)<>''), old_state jsonb not null, new_state jsonb not null, created_at timestamptz not null default now()
);
create table app_private.order_schedule_events (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders, actor_id uuid references public.profiles,
  action text not null, old_slot_id uuid references public.pickup_slots, new_slot_id uuid references public.pickup_slots,
  outcome text not null, reason text, created_at timestamptz not null default now()
);
create table app_private.wallet_accounts_demo (
  id uuid primary key default gen_random_uuid(), customer_id uuid not null unique references public.profiles,
  currency text not null default 'PKR' check(currency='PKR'), status text not null default 'active'
);
create table app_private.wallet_entries_demo (
  id uuid primary key default gen_random_uuid(), account_id uuid not null references app_private.wallet_accounts_demo,
  order_id uuid references public.orders, amount_delta_paisa bigint not null check(amount_delta_paisa between -9007199254740991 and 9007199254740991 and amount_delta_paisa<>0),
  kind text not null, reverses_id uuid references app_private.wallet_entries_demo, idempotency_key uuid not null unique, created_at timestamptz not null default now()
);
create table app_private.payment_records_demo (
  id uuid primary key default gen_random_uuid(), order_id uuid not null unique references public.orders,
  method text not null check(method in ('wallet_demo','online_demo','cod_demo')), status text not null,
  total_paisa public.paisa not null, idempotency_key uuid not null unique
);
create table app_private.rider_earnings_demo (
  id uuid primary key default gen_random_uuid(), order_id uuid not null unique, rider_id uuid not null,
  foreign key(order_id,rider_id) references public.orders(id,assigned_rider_id),
  fare_paisa public.paisa not null, commission_paisa public.paisa not null, rider_net_paisa public.paisa not null,
  check(rider_net_paisa=fare_paisa-commission_paisa), status text not null
);
create table app_private.platform_entries_demo (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders, type text not null,
  amount_paisa bigint not null, reverses_id uuid references app_private.platform_entries_demo, idempotency_key uuid not null unique,
  created_at timestamptz not null default now()
);
create table public.support_cases (
  id uuid primary key default gen_random_uuid(), reporter_id uuid not null references public.profiles, order_id uuid references public.orders,
  status text not null, details text not null
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(), recipient_id uuid not null references public.profiles, type text not null, payload jsonb not null, read_at timestamptz
);
create table app_private.admin_audit_logs (
  id uuid primary key default gen_random_uuid(), actor_id uuid references public.profiles, action text not null, entity_type text not null,
  entity_id uuid not null, reason text not null check(trim(reason)<>''), before_state jsonb, after_state jsonb, created_at timestamptz not null default now()
);
create table app_private.request_idempotency (
  actor_id uuid references public.profiles, operation text, key uuid, request_hash text not null, result jsonb not null,
  primary key(actor_id,operation,key)
);

-- The project starts with an application-owned public schema. Scope changes to B1 objects.
do $$
declare rel text;
begin
  foreach rel in array array['profiles','user_roles','rider_profiles','customer_addresses','partner_memberships',
    'service_zones','cylinder_sizes','partners','partner_prices','pickup_slots','orders','rider_bids','order_events',
    'order_delivery_confirmations','support_cases','notifications']
  loop
    execute format('alter table public.%I enable row level security',rel);
    execute format('revoke all on public.%I from public, anon, authenticated',rel);
  end loop;
end $$;
revoke all on all tables in schema app_private from public, anon, authenticated;
do $$
declare rel regclass;
begin
  for rel in select oid::regclass from pg_class where relnamespace='app_private'::regnamespace and relkind='r'
  loop
    execute format('alter table %s enable row level security',rel);
  end loop;
end $$;
alter default privileges in schema app_private revoke all on tables from anon, authenticated;
revoke all on function app_private.register_customer() from public, anon, authenticated;
