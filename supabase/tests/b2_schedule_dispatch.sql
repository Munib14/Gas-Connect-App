begin;
create function pg_temp.assert_true(condition boolean, label text) returns void language plpgsql as $$
begin if condition is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
create function pg_temp.expect_error(statement text, expected text) returns void language plpgsql as $$
begin
  begin execute statement;
  exception when others then if sqlstate = expected then return; end if; raise; end;
  raise exception 'Missing expected SQLSTATE % for %', expected, statement;
end $$;

insert into auth.users(id,raw_user_meta_data) values('cc000000-0000-4000-8000-000000000001','{}');
insert into public.pickup_slots(zone_id,policy_id,starts_at,ends_at,capacity)
select zone_id,policy_id,starts_at+interval '2 hours',ends_at+interval '2 hours',1 from public.pickup_slots limit 1;
select id as old_slot from public.pickup_slots order by starts_at limit 1 \gset slots_
select id as new_slot from public.pickup_slots order by starts_at desc limit 1 \gset slots_
set local role authenticated;
select set_config('request.jwt.claim.sub','cc000000-0000-4000-8000-000000000001',true);
insert into public.customer_addresses(label,address_text,lat,lng,source) values('Schedule test','Synthetic scheduling address',24.861,67.011,'user_pin');
select (((now() at time zone 'Asia/Karachi')::date + 1)::text) as local_date \gset
select public.list_pickup_availability('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',:'local_date',null,100) as availability \gset
select pg_temp.assert_true(jsonb_array_length(:'availability'::jsonb->'items') > 0,'availability returns a future slot');
select 'B2_AVAIL_JSON=' || :'availability';

select (public.preview_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='Schedule test'),'scheduled',:'slots_old_slot')->>'quote_id')::uuid as quote_id \gset
select (public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='Schedule test'),'scheduled',:'slots_old_slot',:'quote_id','cod_demo',gen_random_uuid())->>'id')::uuid as order_id \gset
select ((public.reschedule_scheduled_order(:'order_id',:'slots_new_slot',gen_random_uuid())->'window')->>'starts_at') as new_start \gset
select pg_temp.assert_true(:'new_start' is not null,'reschedule returns new window');
select gen_random_uuid() as cancel_key \gset
select pg_temp.assert_true((public.cancel_scheduled_order(:'order_id',:'cancel_key')->>'status')='cancelled','scheduled cancellation succeeds');
select pg_temp.assert_true((public.cancel_scheduled_order(:'order_id',:'cancel_key')->>'status')='cancelled','cancel retry is idempotent');

reset role;
select pg_temp.assert_true((select reserved_count=0 from public.pickup_slots where id=:'slots_old_slot'),'old slot released');
select pg_temp.assert_true((select reserved_count=0 from public.pickup_slots where id=:'slots_new_slot'),'new slot released');
set local role authenticated;
select set_config('request.jwt.claim.sub','cc000000-0000-4000-8000-000000000001',true);

select (public.preview_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='Schedule test'),'scheduled',:'slots_old_slot')->>'quote_id')::uuid as dispatch_quote \gset
select (public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='Schedule test'),'scheduled',:'slots_old_slot',:'dispatch_quote','cod_demo',gen_random_uuid())->>'id')::uuid as dispatch_order \gset
reset role;
update public.orders set dispatch_at=now()-interval '1 minute' where id=:'dispatch_order';
select (app_private.release_due_scheduled_orders(10)->>'processed_count')::integer as released \gset
select pg_temp.assert_true(:released=1,'one due scheduled order released');
select pg_temp.assert_true((app_private.release_due_scheduled_orders(10)->>'processed_count')::integer=0,'dispatch retry is idempotent');
select pg_temp.assert_true((select status='bidding_open' and dispatched_at is not null from public.orders where id=:'dispatch_order'),'dispatched order opens bidding');
rollback;
