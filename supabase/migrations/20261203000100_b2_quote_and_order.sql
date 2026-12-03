create table app_private.order_quotes (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.profiles,
  size_id uuid not null references public.cylinder_sizes,
  address_id uuid not null references public.customer_addresses,
  fulfillment_mode public.fulfillment_mode not null,
  pickup_slot_id uuid,
  zone_id uuid not null references public.service_zones,
  partner_id uuid not null references public.partners,
  pricing_policy_id uuid not null references app_private.pricing_policies,
  refill_paisa public.paisa not null check (refill_paisa > 0),
  bid_min_paisa public.paisa not null,
  bid_max_paisa public.paisa not null check (bid_max_paisa >= bid_min_paisa),
  commission_mode text not null check (commission_mode in ('fixed_paisa','percentage_bps')),
  commission_value public.paisa not null,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now(),
  check ((fulfillment_mode = 'asap' and pickup_slot_id is null) or
         (fulfillment_mode = 'scheduled' and pickup_slot_id is not null))
);
alter table app_private.order_quotes enable row level security;
revoke all on app_private.order_quotes from public, anon, authenticated;

create or replace function app_private.quote_order(
  p_size_id uuid,
  p_address_id uuid,
  p_fulfillment_mode public.fulfillment_mode,
  p_slot_id uuid default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_address public.customer_addresses%rowtype;
  v_zone public.service_zones%rowtype;
  v_partner public.partners%rowtype;
  v_price public.partner_prices%rowtype;
  v_policy app_private.pricing_policies%rowtype;
  v_slot public.pickup_slots%rowtype;
  v_quote app_private.order_quotes%rowtype;
  v_distance double precision;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if not exists (select 1 from public.user_roles r where r.user_id = v_uid and r.role = 'customer' and r.status = 'active') then
    raise exception 'Customer role required' using errcode = '42501';
  end if;
  select * into v_address from public.customer_addresses where id = p_address_id and customer_id = v_uid and archived_at is null;
  if not found then raise exception 'Address not found' using errcode = 'P0002'; end if;
  select z.* into v_zone from public.service_zones z
  where z.enabled and z.demo_only
    and 6371000 * acos(least(1.0, cos(radians(z.center_lat)) * cos(radians(v_address.lat)) *
      cos(radians(v_address.lng) - radians(z.center_lng)) + sin(radians(z.center_lat)) * sin(radians(v_address.lat)))) <= z.radius_m
  order by z.id limit 1;
  if not found then raise exception 'Address is outside the configured demo zone' using errcode = '22023'; end if;
  select pp.* into v_price from public.partner_prices pp
  join public.partners p on p.id = pp.partner_id
  where pp.cylinder_size_id = p_size_id and pp.active and pp.effective_from <= now()
    and p.zone_id = v_zone.id and p.approved and p.active and p.demo_only and p.capacity_status = 'available'
  order by (6371000 * acos(least(1.0, cos(radians(p.lat)) * cos(radians(v_address.lat)) *
      cos(radians(v_address.lng) - radians(p.lng)) + sin(radians(p.lat)) * sin(radians(v_address.lat))))), pp.id limit 1;
  if not found then raise exception 'No suitable refill partner' using errcode = 'P0001'; end if;
  select p.* into v_partner from public.partners p where p.id = v_price.partner_id;
  select pp.* into v_policy from app_private.pricing_policies pp where pp.zone_id = v_zone.id and pp.enabled and pp.valid_from <= now() order by pp.valid_from desc limit 1;
  if not found then raise exception 'No active pricing policy' using errcode = 'P0001'; end if;
  if p_fulfillment_mode = 'scheduled' then
    if p_slot_id is null then raise exception 'Scheduled checkout requires a pickup slot' using errcode = '22023'; end if;
    select * into v_slot from public.pickup_slots where id = p_slot_id and zone_id = v_zone.id and enabled;
    if not found or v_slot.starts_at <= now() or v_slot.starts_at > now() + interval '7 days'
       or v_slot.starts_at < now() + make_interval(mins => (select min_notice_min from app_private.schedule_policies where id = v_slot.policy_id))
       or v_slot.reserved_count >= v_slot.capacity
       or (v_slot.starts_at at time zone 'Asia/Karachi')::time < (select daily_open_local from app_private.schedule_policies where id = v_slot.policy_id)
       or (v_slot.ends_at at time zone 'Asia/Karachi')::time > (select daily_close_local from app_private.schedule_policies where id = v_slot.policy_id)
    then raise exception 'Pickup slot is unavailable' using errcode = 'P0001'; end if;
  elsif p_slot_id is not null then
    raise exception 'ASAP checkout cannot include a pickup slot' using errcode = '22023';
  end if;
  insert into app_private.order_quotes(customer_id,size_id,address_id,fulfillment_mode,pickup_slot_id,zone_id,partner_id,pricing_policy_id,refill_paisa,bid_min_paisa,bid_max_paisa,commission_mode,commission_value,expires_at)
  values(v_uid,p_size_id,p_address_id,p_fulfillment_mode,p_slot_id,v_zone.id,v_partner.id,v_policy.id,v_price.refill_price_paisa,v_policy.bid_min_paisa,v_policy.bid_max_paisa,v_policy.commission_mode,v_policy.commission_value,now()+interval '10 minutes') returning * into v_quote;
  return jsonb_build_object('quote_id',v_quote.id,'partner_id',v_partner.id,'refill_paisa',v_quote.refill_paisa,'bid_min_paisa',v_quote.bid_min_paisa,'bid_max_paisa',v_quote.bid_max_paisa,'commission_mode',v_quote.commission_mode,'commission_value',v_quote.commission_value,'expires_at',v_quote.expires_at,'display_timezone','Asia/Karachi');
end $$;

create or replace function app_private.create_order_from_quote(
  p_quote_id uuid,
  p_payment_method text,
  p_idempotency_key uuid
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_quote app_private.order_quotes%rowtype;
  v_slot public.pickup_slots%rowtype;
  v_address public.customer_addresses%rowtype;
  v_order public.orders%rowtype;
  v_result jsonb;
  v_request_hash text := pg_catalog.md5(p_quote_id::text || ':' || p_payment_method);
begin
  if v_uid is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if p_payment_method not in ('wallet_demo','online_demo','cod_demo') then raise exception 'Invalid demo payment method' using errcode = '22023'; end if;
  select result into v_result from app_private.request_idempotency where actor_id = v_uid and operation = 'create_order' and key = p_idempotency_key;
  if found then
    if (select request_hash from app_private.request_idempotency where actor_id = v_uid and operation = 'create_order' and key = p_idempotency_key) <> v_request_hash then
      raise exception 'Idempotency key was reused with a different request' using errcode = '40001';
    end if;
    return v_result;
  end if;
  select * into v_quote from app_private.order_quotes where id = p_quote_id and customer_id = v_uid for update;
  if not found then raise exception 'Quote not found' using errcode = 'P0002'; end if;
  if v_quote.used_at is not null or v_quote.expires_at <= now() then raise exception 'Quote expired or already used' using errcode = '22007'; end if;
  select * into v_address from public.customer_addresses where id = v_quote.address_id and customer_id = v_uid and archived_at is null;
  if v_quote.fulfillment_mode = 'scheduled' then
    select * into v_slot from public.pickup_slots where id = v_quote.pickup_slot_id for update;
    if not found or v_slot.reserved_count >= v_slot.capacity then raise exception 'Pickup slot is unavailable' using errcode = 'P0001'; end if;
    update public.pickup_slots set reserved_count = reserved_count + 1 where id = v_slot.id;
  end if;
  insert into public.orders(customer_id,zone_id,size_id,partner_id,status,fulfillment_mode,pickup_slot_id,pickup_window_start_at,pickup_window_end_at,display_timezone,schedule_policy_id,dispatch_at,pickup_snapshot,dropoff_snapshot,tariff_snapshot_paisa,pricing_policy_id,bid_closes_at)
  select v_uid,v_quote.zone_id,v_quote.size_id,v_quote.partner_id,case when v_quote.fulfillment_mode = 'scheduled' then 'scheduled'::public.order_status else 'bidding_open'::public.order_status end,v_quote.fulfillment_mode,v_slot.id,v_slot.starts_at,v_slot.ends_at,'Asia/Karachi',v_slot.policy_id,case when v_quote.fulfillment_mode = 'scheduled' then v_slot.starts_at - (select make_interval(mins => dispatch_lead_min) from app_private.schedule_policies where id = v_slot.policy_id) end,jsonb_build_object('partner_id',v_quote.partner_id),jsonb_build_object('address_id',v_address.id,'label',v_address.label,'address_text',v_address.address_text,'lat',v_address.lat,'lng',v_address.lng,'source',v_address.source),v_quote.refill_paisa,v_quote.pricing_policy_id,case when v_quote.fulfillment_mode = 'asap' then now()+interval '10 minutes' else null end
  returning * into v_order;
  update app_private.order_quotes set used_at = now() where id = v_quote.id;
  insert into public.order_events(order_id,actor_id,actor_role,event_type,to_status,metadata) values(v_order.id,v_uid,'customer', 'order_created',v_order.status,jsonb_build_object('payment_method',p_payment_method,'quote_id',v_quote.id));
  v_result := to_jsonb(v_order) || jsonb_build_object('refill_paisa',v_order.tariff_snapshot_paisa,'quote',null,'window',case when v_order.pickup_window_start_at is null then null else jsonb_build_object('starts_at',v_order.pickup_window_start_at,'ends_at',v_order.pickup_window_end_at,'display_timezone','Asia/Karachi') end,'estimated_return_at',null);
  insert into app_private.request_idempotency(actor_id,operation,key,request_hash,result) values(v_uid,'create_order',p_idempotency_key,v_request_hash,v_result);
  return v_result;
end $$;

create or replace function app_private.preview_order(
  p_size_id uuid, p_address_id uuid, p_fulfillment_mode public.fulfillment_mode, p_slot_id uuid default null
) returns jsonb language sql security definer set search_path = '' as $$
  select app_private.quote_order(p_size_id,p_address_id,p_fulfillment_mode,p_slot_id)
$$;

create or replace function app_private.create_order(
  p_size_id uuid, p_address_id uuid, p_fulfillment_mode public.fulfillment_mode, p_slot_id uuid,
  p_quote_id uuid, p_payment_method text, p_idempotency_key uuid
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_quote app_private.order_quotes%rowtype;
begin
  select * into v_quote from app_private.order_quotes where id = p_quote_id and customer_id = (select auth.uid());
  if not found or v_quote.size_id <> p_size_id or v_quote.address_id <> p_address_id or v_quote.fulfillment_mode <> p_fulfillment_mode or v_quote.pickup_slot_id is distinct from p_slot_id then
    raise exception 'Quote does not match checkout' using errcode = '40001';
  end if;
  return app_private.create_order_from_quote(p_quote_id,p_payment_method,p_idempotency_key);
end $$;

revoke all on function app_private.quote_order(uuid,uuid,public.fulfillment_mode,uuid) from public, anon, authenticated;
revoke all on function app_private.create_order_from_quote(uuid,text,uuid) from public, anon, authenticated;
revoke all on function app_private.preview_order(uuid,uuid,public.fulfillment_mode,uuid) from public, anon, authenticated;
revoke all on function app_private.create_order(uuid,uuid,public.fulfillment_mode,uuid,uuid,text,uuid) from public, anon, authenticated;
grant usage on schema app_private to authenticated;
grant execute on function app_private.quote_order(uuid,uuid,public.fulfillment_mode,uuid) to authenticated;
grant execute on function app_private.create_order_from_quote(uuid,text,uuid) to authenticated;
grant execute on function app_private.preview_order(uuid,uuid,public.fulfillment_mode,uuid) to authenticated;
grant execute on function app_private.create_order(uuid,uuid,public.fulfillment_mode,uuid,uuid,text,uuid) to authenticated;
