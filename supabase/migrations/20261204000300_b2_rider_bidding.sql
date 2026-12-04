create or replace function app_private.bid_projection(p_bid_id uuid)
returns jsonb language sql security definer set search_path = '' as $$
  select jsonb_build_object(
    'id',b.id,'order_id',b.order_id,'rider_id',b.rider_id,'display_name',coalesce(p.display_name,'Demo rider'),
    'avatar_path',p.avatar_path,'rating',r.rating_summary,'completed_count',r.completed_count,'eta_minutes',null,
    'quote',jsonb_build_object('currency','PKR','label','DEMO CREDIT / NOT REAL MONEY','refill_paisa',o.tariff_snapshot_paisa,
      'delivery_paisa',b.amount_paisa,'commission_paisa',case when pp.commission_mode='fixed_paisa' then pp.commission_value else round(b.amount_paisa::numeric*pp.commission_value/10000)::bigint end,
      'rider_net_paisa',b.amount_paisa-case when pp.commission_mode='fixed_paisa' then pp.commission_value else round(b.amount_paisa::numeric*pp.commission_value/10000)::bigint end,
      'total_paisa',o.tariff_snapshot_paisa+b.amount_paisa),
    'expires_at',to_char(b.expires_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'status',b.status
  ) from public.rider_bids b join public.orders o on o.id=b.order_id
    join public.rider_profiles r on r.user_id=b.rider_id join public.profiles p on p.user_id=b.rider_id
    join app_private.pricing_policies pp on pp.id=o.pricing_policy_id
  where b.id=p_bid_id
$$;

create or replace function app_private.list_rider_requests(p_cursor text,p_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_zone uuid; v_items jsonb;
begin
  if v_uid is null or not exists (select 1 from public.user_roles where user_id=v_uid and role='rider' and status='active') then raise exception 'Rider role required' using errcode='42501'; end if;
  if not exists (select 1 from public.rider_profiles where user_id=v_uid and review_status='approved' and availability) then raise exception 'Rider is not eligible to bid' using errcode='42501'; end if;
  if p_cursor is not null then raise exception 'Cursor pagination is not implemented for rider requests' using errcode='0A000'; end if;
  if p_limit < 1 or p_limit > 100 then raise exception 'Invalid page limit' using errcode='22023'; end if;
  select zone_id into v_zone from public.rider_profiles where user_id=v_uid;
  select coalesce(jsonb_agg(jsonb_build_object('order_id',o.id,'zone_id',o.zone_id,'size_id',o.size_id,
    'window',case when o.pickup_window_start_at is null then null else jsonb_build_object('starts_at',to_char(o.pickup_window_start_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'ends_at',to_char(o.pickup_window_end_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'display_timezone','Asia/Karachi') end,
    'bid_closes_at',to_char(o.bid_closes_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')) order by o.created_at,o.id),'[]'::jsonb)
  into v_items from (select candidate.* from public.orders candidate
    where candidate.zone_id=v_zone and candidate.status='bidding_open' and candidate.bid_closes_at>statement_timestamp()
    and not exists (select 1 from public.rider_bids b where b.order_id=candidate.id and b.rider_id=v_uid and b.status in ('offered','accepted'))
    order by candidate.created_at,candidate.id limit p_limit) o;
  return jsonb_build_object('items',v_items,'next_cursor',null);
end $$;

create or replace function app_private.submit_bid(p_order_id uuid,p_amount_paisa bigint,p_key uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order public.orders%rowtype; v_rider public.rider_profiles%rowtype; v_policy app_private.pricing_policies%rowtype; v_bid public.rider_bids%rowtype; v_result jsonb; v_hash text;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_order_id is null or p_key is null or p_amount_paisa is null or p_amount_paisa < 0 then raise exception 'Invalid bid request' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || ':submit_bid:' || p_key::text,0));
  v_hash := pg_catalog.md5(p_order_id::text||':'||p_amount_paisa::text);
  select result into v_result from app_private.request_idempotency where actor_id=v_uid and operation='submit_bid' and key=p_key;
  if found then if (select request_hash from app_private.request_idempotency where actor_id=v_uid and operation='submit_bid' and key=p_key)<>v_hash then raise exception 'Idempotency key was reused with a different request' using errcode='40001'; end if; return v_result; end if;
  select * into v_rider from public.rider_profiles where user_id=v_uid and review_status='approved' and availability
    and exists(select 1 from public.user_roles where user_id=v_uid and role='rider' and status='active');
  if not found then raise exception 'Rider is not eligible to bid' using errcode='42501'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'Order not found' using errcode='P0002'; end if;
  if v_order.status<>'bidding_open' or v_order.bid_closes_at is null or v_order.bid_closes_at<=clock_timestamp() then raise exception 'Bidding is closed' using errcode='40001'; end if;
  if v_order.zone_id is distinct from v_rider.zone_id then raise exception 'Order is outside rider service zone' using errcode='22023'; end if;
  select * into v_policy from app_private.pricing_policies where id=v_order.pricing_policy_id;
  if p_amount_paisa < v_policy.bid_min_paisa or p_amount_paisa > v_policy.bid_max_paisa then raise exception 'Bid is outside configured limits' using errcode='22023'; end if;
  insert into public.rider_bids(order_id,rider_id,amount_paisa,status,expires_at) values(v_order.id,v_uid,p_amount_paisa,'offered',v_order.bid_closes_at) returning * into v_bid;
  v_result := app_private.bid_projection(v_bid.id);
  insert into app_private.request_idempotency(actor_id,operation,key,request_hash,result) values(v_uid,'submit_bid',p_key,v_hash,v_result);
  return v_result;
exception when unique_violation then raise exception 'Rider already has an active bid for this order' using errcode='40001';
end $$;

create or replace function app_private.list_order_bids(p_order_id uuid,p_cursor text,p_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_items jsonb;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_cursor is not null then raise exception 'Cursor pagination is not implemented for order bids' using errcode='0A000'; end if;
  if p_limit < 1 or p_limit > 100 then raise exception 'Invalid page limit' using errcode='22023'; end if;
  if not exists (select 1 from public.orders o where o.id=p_order_id and (o.customer_id=v_uid or exists(select 1 from public.user_roles r where r.user_id=v_uid and r.role='admin' and r.status='active'))) then raise exception 'Order not found' using errcode='P0002'; end if;
  select coalesce(jsonb_agg(app_private.bid_projection(b.id) order by b.created_at desc,b.id desc),'[]'::jsonb)
  into v_items from (select id,created_at from public.rider_bids where order_id=p_order_id order by created_at desc,id desc limit p_limit) b;
  return jsonb_build_object('items',v_items,'next_cursor',null);
end $$;

create or replace function app_private.accept_bid(p_order_id uuid,p_bid_id uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order public.orders%rowtype; v_bid public.rider_bids%rowtype; v_policy app_private.pricing_policies%rowtype; v_commission bigint; v_result jsonb; v_hash text;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
  v_hash := pg_catalog.md5(p_order_id::text||':'||p_bid_id::text);
  if p_order_id is null or p_bid_id is null or p_key is null then raise exception 'Invalid acceptance request' using errcode='22023'; end if;
  if not exists (select 1 from public.user_roles where user_id=v_uid and role='customer' and status='active') then raise exception 'Customer role required' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || ':accept_bid:' || p_key::text,0));
  select result into v_result from app_private.request_idempotency where actor_id=v_uid and operation='accept_bid' and key=p_key;
  if found then if (select request_hash from app_private.request_idempotency where actor_id=v_uid and operation='accept_bid' and key=p_key)<>v_hash then raise exception 'Idempotency key was reused with a different request' using errcode='40001'; end if; return v_result; end if;
  select * into v_order from public.orders where id=p_order_id and customer_id=v_uid for update;
  if not found then raise exception 'Order not found' using errcode='P0002'; end if;
  if v_order.status<>'bidding_open' or v_order.bid_closes_at is null or v_order.bid_closes_at<=clock_timestamp() then raise exception 'Order is not accepting bids' using errcode='40001'; end if;
  select * into v_bid from public.rider_bids where id=p_bid_id and order_id=p_order_id for update;
  if not found or v_bid.status<>'offered' or v_bid.expires_at<=now() then raise exception 'Bid is no longer available' using errcode='40001'; end if;
  if not exists(select 1 from public.rider_profiles r join public.user_roles ur on ur.user_id=r.user_id
    where r.user_id=v_bid.rider_id and r.review_status='approved' and r.availability and r.zone_id=v_order.zone_id
    and ur.role='rider' and ur.status='active') then raise exception 'Rider is no longer eligible' using errcode='42501'; end if;
  select * into v_policy from app_private.pricing_policies where id=v_order.pricing_policy_id;
  v_commission := case when v_policy.commission_mode='fixed_paisa' then v_policy.commission_value else round(v_bid.amount_paisa::numeric*v_policy.commission_value/10000)::bigint end;
  if v_commission>v_bid.amount_paisa then raise exception 'Commission exceeds rider bid' using errcode='22023'; end if;
  update public.orders set assigned_rider_id=v_bid.rider_id,status='rider_assigned',selected_bid_paisa=v_bid.amount_paisa,commission_paisa=v_commission,total_paisa=tariff_snapshot_paisa+v_bid.amount_paisa,accepted_at=now(),version=version+1 where id=v_order.id;
  update public.rider_bids set status=case when id=v_bid.id then 'accepted' else 'declined' end where order_id=v_order.id and status='offered';
  insert into public.order_events(order_id,actor_id,actor_role,event_type,from_status,to_status,metadata) values(v_order.id,v_uid,'customer','bid_accepted','bidding_open','rider_assigned',jsonb_build_object('bid_id',v_bid.id,'rider_id',v_bid.rider_id));
  v_result := app_private.order_projection(v_order.id) || jsonb_build_object('quote',app_private.bid_projection(v_bid.id)->'quote');
  insert into app_private.request_idempotency(actor_id,operation,key,request_hash,result) values(v_uid,'accept_bid',p_key,v_hash,v_result);
  return v_result;
end $$;

create or replace function public.list_rider_requests(cursor text, "limit" integer)
returns jsonb language sql security definer set search_path = '' as $$ select app_private.list_rider_requests(cursor,"limit") $$;
create or replace function public.submit_bid(order_id uuid,amount_paisa bigint,idempotency_key uuid)
returns jsonb language sql security definer set search_path = '' as $$ select app_private.submit_bid(order_id,amount_paisa,idempotency_key) $$;
create or replace function public.list_order_bids(order_id uuid,cursor text,"limit" integer)
returns jsonb language sql security definer set search_path = '' as $$ select app_private.list_order_bids(order_id,cursor,"limit") $$;
create or replace function public.accept_bid(order_id uuid,bid_id uuid,idempotency_key uuid)
returns jsonb language sql security definer set search_path = '' as $$ select app_private.accept_bid(order_id,bid_id,idempotency_key) $$;

revoke all on function app_private.bid_projection(uuid) from public,anon,authenticated;
revoke all on function app_private.list_rider_requests(text,integer) from public,anon,authenticated;
revoke all on function app_private.submit_bid(uuid,bigint,uuid) from public,anon,authenticated;
revoke all on function app_private.list_order_bids(uuid,text,integer) from public,anon,authenticated;
revoke all on function app_private.accept_bid(uuid,uuid,uuid) from public,anon,authenticated;
revoke all on function public.list_rider_requests(text,integer) from public,anon,authenticated;
revoke all on function public.submit_bid(uuid,bigint,uuid) from public,anon,authenticated;
revoke all on function public.list_order_bids(uuid,text,integer) from public,anon,authenticated;
revoke all on function public.accept_bid(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.list_rider_requests(text,integer) to authenticated;
grant execute on function public.submit_bid(uuid,bigint,uuid) to authenticated;
grant execute on function public.list_order_bids(uuid,text,integer) to authenticated;
grant execute on function public.accept_bid(uuid,uuid,uuid) to authenticated;
