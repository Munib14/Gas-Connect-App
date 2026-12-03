create or replace function app_private.order_projection(p_order_id uuid)
returns jsonb language sql security definer set search_path = '' as $$
  select jsonb_build_object(
    'id',o.id,'public_code',o.public_code,'status',o.status,'fulfillment_mode',o.fulfillment_mode,
    'size_id',o.size_id,'partner_id',o.partner_id,'zone_id',o.zone_id,'assigned_rider_id',o.assigned_rider_id,
    'window',case when o.pickup_window_start_at is null then null else jsonb_build_object(
      'starts_at',to_char(o.pickup_window_start_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'ends_at',to_char(o.pickup_window_end_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'display_timezone','Asia/Karachi') end,
    'estimated_return_at',case when o.estimated_return_at is null then null else to_char(o.estimated_return_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,
    'dispatch_at',case when o.dispatch_at is null then null else to_char(o.dispatch_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,
    'bid_closes_at',case when o.bid_closes_at is null then null else to_char(o.bid_closes_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,
    'refill_paisa',o.tariff_snapshot_paisa,'quote',null,'version',o.version
  ) from public.orders o where o.id = p_order_id
$$;

create or replace function app_private.list_pickup_availability(
  p_zone_id uuid, p_size_id uuid, p_local_date date, p_cursor text, p_limit integer
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_items jsonb;
begin
  if v_uid is null or not exists (select 1 from public.user_roles where user_id=v_uid and role='customer' and status='active') then raise exception 'Customer role required' using errcode='42501'; end if;
  if p_cursor is not null then raise exception 'Cursor pagination is not implemented for availability' using errcode='0A000'; end if;
  if p_limit < 1 or p_limit > 100 then raise exception 'Invalid page limit' using errcode='22023'; end if;
  if not exists (select 1 from public.service_zones where id=p_zone_id and enabled and demo_only) then raise exception 'Zone not found' using errcode='P0002'; end if;
  if not exists (select 1 from public.cylinder_sizes where id=p_size_id and active) then raise exception 'Cylinder size not found' using errcode='P0002'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'zone_id',s.zone_id,'window',jsonb_build_object(
      'starts_at',to_char(s.starts_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'ends_at',to_char(s.ends_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'display_timezone','Asia/Karachi'),'remaining',s.capacity-s.reserved_count) order by s.starts_at,s.id),'[]'::jsonb)
  into v_items from public.pickup_slots s
  where s.zone_id=p_zone_id and s.enabled and s.starts_at > now() and s.reserved_count < s.capacity
    and (s.starts_at at time zone 'Asia/Karachi')::date=p_local_date
    and exists (select 1 from public.partner_prices pp join public.partners p on p.id=pp.partner_id
      where pp.cylinder_size_id=p_size_id and pp.active and pp.effective_from<=now() and p.zone_id=p_zone_id and p.approved and p.active and p.capacity_status='available');
  return jsonb_build_object('items',v_items,'next_cursor',null);
end $$;

create or replace function app_private.reschedule_scheduled_order(p_order_id uuid,p_new_slot_id uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order public.orders%rowtype; v_old public.pickup_slots%rowtype; v_new public.pickup_slots%rowtype; v_result jsonb; v_hash text;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
  v_hash := pg_catalog.md5(p_order_id::text||':'||p_new_slot_id::text);
  select result into v_result from app_private.request_idempotency where actor_id=v_uid and operation='reschedule_scheduled_order' and key=p_key;
  if found then if (select request_hash from app_private.request_idempotency where actor_id=v_uid and operation='reschedule_scheduled_order' and key=p_key)<>v_hash then raise exception 'Idempotency key was reused with a different request' using errcode='40001'; end if; return v_result; end if;
  select * into v_order from public.orders where id=p_order_id and customer_id=v_uid for update;
  if not found then raise exception 'Order not found' using errcode='P0002'; end if;
  if v_order.status <> 'scheduled' or v_order.pickup_slot_id is null or v_order.dispatch_at <= now() then raise exception 'Order can no longer be rescheduled' using errcode='40001'; end if;
  if v_order.pickup_slot_id = p_new_slot_id then return app_private.order_projection(v_order.id); end if;
  if v_order.pickup_slot_id < p_new_slot_id then
    select * into v_old from public.pickup_slots where id=v_order.pickup_slot_id for update;
    select * into v_new from public.pickup_slots where id=p_new_slot_id for update;
  else
    select * into v_new from public.pickup_slots where id=p_new_slot_id for update;
    select * into v_old from public.pickup_slots where id=v_order.pickup_slot_id for update;
  end if;
  if not found or v_new.zone_id<>v_order.zone_id or not v_new.enabled or v_new.starts_at<=now() or v_new.reserved_count>=v_new.capacity then raise exception 'Pickup slot is unavailable' using errcode='P0001'; end if;
  update public.pickup_slots set reserved_count=reserved_count+1 where id=v_new.id;
  update public.pickup_slots set reserved_count=reserved_count-1 where id=v_old.id and reserved_count>0;
  update public.orders set pickup_slot_id=v_new.id,pickup_window_start_at=v_new.starts_at,pickup_window_end_at=v_new.ends_at,schedule_policy_id=v_new.policy_id,dispatch_at=v_new.starts_at-(select make_interval(mins=>dispatch_lead_min) from app_private.schedule_policies where id=v_new.policy_id),version=version+1 where id=v_order.id;
  insert into public.order_events(order_id,actor_id,actor_role,event_type,from_status,to_status,metadata) values(v_order.id,v_uid,'customer','scheduled_order_rescheduled','scheduled','scheduled',jsonb_build_object('old_slot_id',v_old.id,'new_slot_id',v_new.id));
  insert into app_private.order_schedule_events(order_id,actor_id,action,old_slot_id,new_slot_id,outcome) values(v_order.id,v_uid,'reschedule',v_old.id,v_new.id,'accepted');
  v_result := app_private.order_projection(v_order.id);
  insert into app_private.request_idempotency(actor_id,operation,key,request_hash,result) values(v_uid,'reschedule_scheduled_order',p_key,v_hash,v_result);
  return v_result;
end $$;

create or replace function app_private.cancel_scheduled_order(p_order_id uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order public.orders%rowtype; v_result jsonb; v_hash text;
begin
  if v_uid is null then raise exception 'Authentication required' using errcode='42501'; end if;
  v_hash := pg_catalog.md5(p_order_id::text);
  select result into v_result from app_private.request_idempotency where actor_id=v_uid and operation='cancel_scheduled_order' and key=p_key;
  if found then if (select request_hash from app_private.request_idempotency where actor_id=v_uid and operation='cancel_scheduled_order' and key=p_key)<>v_hash then raise exception 'Idempotency key was reused with a different request' using errcode='40001'; end if; return v_result; end if;
  select * into v_order from public.orders where id=p_order_id and customer_id=v_uid for update;
  if not found then raise exception 'Order not found' using errcode='P0002'; end if;
  if v_order.status <> 'scheduled' or v_order.pickup_slot_id is null or v_order.dispatch_at <= now() then raise exception 'Order can no longer be cancelled' using errcode='40001'; end if;
  update public.pickup_slots set reserved_count=reserved_count-1 where id=v_order.pickup_slot_id and reserved_count>0;
  update public.orders set status='cancelled',version=version+1 where id=v_order.id;
  insert into public.order_events(order_id,actor_id,actor_role,event_type,from_status,to_status) values(v_order.id,v_uid,'customer','scheduled_order_cancelled','scheduled','cancelled');
  insert into app_private.order_schedule_events(order_id,actor_id,action,old_slot_id,outcome) values(v_order.id,v_uid,'cancel',v_order.pickup_slot_id,'accepted');
  v_result := app_private.order_projection(v_order.id);
  insert into app_private.request_idempotency(actor_id,operation,key,request_hash,result) values(v_uid,'cancel_scheduled_order',p_key,v_hash,v_result);
  return v_result;
end $$;

create or replace function app_private.release_due_scheduled_orders(p_batch_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_order public.orders%rowtype; v_count integer:=0;
begin
  if p_batch_limit<1 or p_batch_limit>100 then raise exception 'Invalid batch limit' using errcode='22023'; end if;
  for v_order in select * from public.orders where status='scheduled' and dispatch_at<=now() order by dispatch_at,id for update skip locked limit p_batch_limit loop
    update public.orders set status='bidding_open',dispatched_at=now(),bid_closes_at=least(pickup_window_end_at,now()+interval '10 minutes'),version=version+1 where id=v_order.id;
    insert into public.order_events(order_id,event_type,from_status,to_status,metadata) values(v_order.id,'scheduled_dispatch','scheduled','bidding_open',jsonb_build_object('dispatch_at',v_order.dispatch_at));
    v_count:=v_count+1;
  end loop;
  return jsonb_build_object('processed_count',v_count);
end $$;

create or replace function public.list_pickup_availability(
  zone_id uuid, size_id uuid, local_date date, cursor text, "limit" integer
) returns jsonb language sql security definer set search_path = '' as $$
  select app_private.list_pickup_availability(zone_id,size_id,local_date,cursor,"limit")
$$;
create or replace function public.reschedule_scheduled_order(order_id uuid,new_slot_id uuid,idempotency_key uuid)
returns jsonb language sql security definer set search_path = '' as $$ select app_private.reschedule_scheduled_order(order_id,new_slot_id,idempotency_key) $$;
create or replace function public.cancel_scheduled_order(order_id uuid,idempotency_key uuid)
returns jsonb language sql security definer set search_path = '' as $$ select app_private.cancel_scheduled_order(order_id,idempotency_key) $$;

revoke all on function app_private.list_pickup_availability(uuid,uuid,date,text,integer) from public,anon,authenticated;
revoke all on function app_private.reschedule_scheduled_order(uuid,uuid,uuid) from public,anon,authenticated;
revoke all on function app_private.cancel_scheduled_order(uuid,uuid) from public,anon,authenticated;
revoke all on function app_private.release_due_scheduled_orders(integer) from public,anon,authenticated;
revoke all on function public.list_pickup_availability(uuid,uuid,date,text,integer) from public,anon,authenticated;
revoke all on function public.reschedule_scheduled_order(uuid,uuid,uuid) from public,anon,authenticated;
revoke all on function public.cancel_scheduled_order(uuid,uuid) from public,anon,authenticated;
grant execute on function public.list_pickup_availability(uuid,uuid,date,text,integer) to authenticated;
grant execute on function public.reschedule_scheduled_order(uuid,uuid,uuid) to authenticated;
grant execute on function public.cancel_scheduled_order(uuid,uuid) to authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname='service_role') then
    execute 'grant execute on function app_private.release_due_scheduled_orders(integer) to service_role';
  end if;
end $$;
