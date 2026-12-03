begin;
create function pg_temp.assert_true(condition boolean, label text) returns void language plpgsql as $$
begin if condition is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
create function pg_temp.expect_error(statement text, expected text) returns void language plpgsql as $$
begin
  begin execute statement;
  exception when others then if sqlstate = expected then return; end if; raise; end;
  raise exception 'Missing expected SQLSTATE % for %', expected, statement;
end $$;

insert into auth.users(id,raw_user_meta_data) values('bb000000-0000-4000-8000-000000000001','{"role":"admin"}');
select id as slot_id from public.pickup_slots limit 1 \gset slot_
set local role authenticated;
select set_config('request.jwt.claim.sub','bb000000-0000-4000-8000-000000000001',true);
insert into public.customer_addresses(label,address_text,lat,lng,source)
values('B2 inside','Synthetic Karachi address',24.861,67.011,'user_pin'),('B2 outside','Synthetic outside address',0,0,'user_pin');

select pg_temp.expect_error($q$select app_private.quote_order('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000000','asap',null)$q$,'P0002');
select (app_private.preview_order('20000000-0000-4000-8000-000000000001',
  (select id from public.customer_addresses where label='B2 inside'),'asap',null)->>'quote_id')::uuid as asap_quote \gset
select pg_temp.assert_true((app_private.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'asap',null,:'asap_quote','cod_demo',gen_random_uuid())->>'status') = 'bidding_open','ASAP opens bidding');

select pg_temp.expect_error($q$select app_private.quote_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 outside'),'asap',null)$q$,'22023');
select (app_private.preview_order('20000000-0000-4000-8000-000000000001',
  (select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id')->>'quote_id')::uuid as scheduled_quote \gset
select gen_random_uuid() as idem \gset
select (app_private.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id',:'scheduled_quote','wallet_demo',:'idem')->>'status') as scheduled_status \gset
select pg_temp.assert_true(:'scheduled_status' = 'scheduled','scheduled order remains hidden');
select pg_temp.assert_true((app_private.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id',:'scheduled_quote','wallet_demo',:'idem')->>'status') = 'scheduled','same idempotency key returns same order');
select pg_temp.assert_true((select count(*) = 2 from public.orders where customer_id = 'bb000000-0000-4000-8000-000000000001'),'one ASAP and one scheduled order');

set local role anon;
select pg_temp.expect_error($q$select app_private.quote_order('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000000','asap',null)$q$,'42501');
rollback;
