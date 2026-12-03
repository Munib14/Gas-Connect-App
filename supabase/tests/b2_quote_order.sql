begin;
create function pg_temp.assert_true(condition boolean, label text) returns void language plpgsql as $$
begin if condition is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
create function pg_temp.expect_error(statement text, expected text) returns void language plpgsql as $$
begin
  begin execute statement;
  exception when others then if sqlstate = expected then return; end if; raise; end;
  raise exception 'Missing expected SQLSTATE % for %', expected, statement;
end $$;

insert into auth.users(id,raw_user_meta_data) values('bb000000-0000-4000-8000-000000000001','{"role":"admin"}'),('bb000000-0000-4000-8000-000000000002','{}'),('bb000000-0000-4000-8000-000000000003','{}');
delete from public.user_roles where user_id = 'bb000000-0000-4000-8000-000000000003' and role = 'customer';
insert into public.user_roles(user_id,role) values('bb000000-0000-4000-8000-000000000003','rider');
insert into public.customer_addresses(customer_id,label,address_text,lat,lng,source)
values('bb000000-0000-4000-8000-000000000002','Other customer','Synthetic other address',24.861,67.011,'user_pin') returning id \gset other_
select id as slot_id from public.pickup_slots limit 1 \gset slot_
select pg_temp.assert_true(not has_function_privilege('authenticated','app_private.preview_order(uuid,uuid,public.fulfillment_mode,uuid)','EXECUTE'),'authenticated cannot execute internal preview helper');
select pg_temp.assert_true(has_function_privilege('authenticated','public.preview_order(uuid,uuid,public.fulfillment_mode,uuid)','EXECUTE'),'authenticated can execute public preview wrapper');
select pg_temp.assert_true(not has_function_privilege('anon','public.preview_order(uuid,uuid,public.fulfillment_mode,uuid)','EXECUTE'),'anon cannot execute public preview wrapper');
set local role authenticated;
select set_config('request.jwt.claim.sub','bb000000-0000-4000-8000-000000000001',true);
insert into public.customer_addresses(label,address_text,lat,lng,source)
values('B2 inside','Synthetic Karachi address',24.861,67.011,'user_pin'),('B2 outside','Synthetic outside address',0,0,'user_pin');
select pg_temp.expect_error($q$select app_private.preview_order('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000000','asap',null)$q$,'42501');
select pg_temp.expect_error('select public.preview_order(''20000000-0000-4000-8000-000000000001'',''' || :'other_id' || ''',''asap'',null)','P0002');

select pg_temp.expect_error($q$select public.preview_order('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000000','asap',null)$q$,'P0002');
select (public.preview_order('20000000-0000-4000-8000-000000000001',
  (select id from public.customer_addresses where label='B2 inside'),'asap',null)->>'quote_id')::uuid as asap_quote \gset
select 'B2_PREVIEW_JSON=' || (public.preview_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'asap',null))::text;
select pg_temp.assert_true((public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'asap',null,:'asap_quote','cod_demo',gen_random_uuid())->>'status') = 'bidding_open','ASAP opens bidding');

select pg_temp.expect_error($q$select public.preview_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 outside'),'asap',null)$q$,'22023');
select (public.preview_order('20000000-0000-4000-8000-000000000001',
  (select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id')->>'quote_id')::uuid as scheduled_quote \gset
select gen_random_uuid() as idem \gset
select (public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id',:'scheduled_quote','wallet_demo',:'idem')->>'status') as scheduled_status \gset
select pg_temp.assert_true(:'scheduled_status' = 'scheduled','scheduled order remains hidden');
select pg_temp.assert_true((public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id',:'scheduled_quote','wallet_demo',:'idem')->>'status') = 'scheduled','same idempotency key returns same order');
select 'B2_ORDER_JSON=' || (public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id',:'scheduled_quote','wallet_demo',:'idem'))::text;
select (public.preview_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id')->>'quote_id')::uuid as second_quote \gset
select pg_temp.assert_true((public.create_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'scheduled',:'slot_slot_id',:'second_quote','cod_demo',gen_random_uuid())->>'status') = 'scheduled','second scheduled order fills capacity');
select pg_temp.expect_error('select public.preview_order(''20000000-0000-4000-8000-000000000001'',''' || (select id from public.customer_addresses where label='B2 inside') || ''',''scheduled'', ''' || :'slot_slot_id' || ''')','P0001');
select (public.preview_order('20000000-0000-4000-8000-000000000001',(select id from public.customer_addresses where label='B2 inside'),'asap',null)->>'quote_id')::uuid as stale_quote \gset
reset role;
update app_private.order_quotes set expires_at = now() - interval '1 minute' where id = :'stale_quote';
set local role authenticated;
select set_config('request.jwt.claim.sub','bb000000-0000-4000-8000-000000000001',true);
select pg_temp.expect_error('select public.create_order(''20000000-0000-4000-8000-000000000001'',''' || (select id from public.customer_addresses where label='B2 inside') || ''',''asap'',null,''' || :'stale_quote' || ''',''cod_demo'',gen_random_uuid())','22007');
select pg_temp.assert_true((select count(*) = 3 from public.orders where customer_id = 'bb000000-0000-4000-8000-000000000001'),'one ASAP and two scheduled orders');

set local role anon;
select pg_temp.expect_error($q$select public.preview_order('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000000','asap',null)$q$,'42501');
set local role authenticated;
select set_config('request.jwt.claim.sub','bb000000-0000-4000-8000-000000000003',true);
select pg_temp.expect_error($q$select public.preview_order('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000000','asap',null)$q$,'42501');
rollback;
