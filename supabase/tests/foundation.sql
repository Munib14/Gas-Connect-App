-- Execute with psql -X -v ON_ERROR_STOP=1 against a disposable seeded local DB.
begin;
create function pg_temp.uid(n integer) returns uuid language sql immutable as $$
  select ('aa000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.assert_true(condition boolean, label text) returns void language plpgsql as $$
begin
  if condition is distinct from true then raise exception 'FAILED: %',label; end if;
end $$;
create function pg_temp.expect_error(statement text, expected text) returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception when others then
    if sqlstate = expected then return; end if;
    raise;
  end;
  raise exception 'Missing expected SQLSTATE % for %',expected,statement;
end $$;

-- A/B customers, pending/approved riders, A/B partner operators and an admin.
insert into auth.users(id,raw_user_meta_data) select pg_temp.uid(n),'{"role":"admin"}' from generate_series(1,7) n;
select pg_temp.assert_true(count(*)=7 and bool_and(role='customer'),'signup ignores role metadata')
  from public.user_roles where user_id in(select pg_temp.uid(n) from generate_series(1,7)n);
insert into public.user_roles(user_id,role) values(pg_temp.uid(3),'rider'),(pg_temp.uid(4),'rider'),(pg_temp.uid(5),'partner'),(pg_temp.uid(6),'partner'),(pg_temp.uid(7),'admin');
insert into public.rider_profiles(user_id,review_status,availability) values(pg_temp.uid(3),'pending',true),(pg_temp.uid(4),'approved',true);
insert into public.partners(id,name,location,lat,lng,zone_id,approved,active,capacity_status)
 select pg_temp.uid(20),'Other private fixture','Test B',0,0,id,false,false,'full' from public.service_zones limit 1;
insert into public.partner_memberships values('30000000-0000-4000-8000-000000000001',pg_temp.uid(5),'active'),(pg_temp.uid(20),pg_temp.uid(6),'active');
insert into public.customer_addresses(customer_id,label,address_text,lat,lng,source)
 select pg_temp.uid(n),'Test','Fixture '||n,0,0,'demo_seed' from generate_series(1,2)n;
insert into public.orders(id,customer_id,zone_id,size_id,partner_id,status,fulfillment_mode,pickup_snapshot,dropoff_snapshot,tariff_snapshot_paisa,pricing_policy_id)
 select pg_temp.uid(30+n),pg_temp.uid(n),p.zone_id,'20000000-0000-4000-8000-000000000001',p.id,'bidding_open','asap','{}','{}',1000,'40000000-0000-4000-8000-000000000001'
 from (values (1,'30000000-0000-4000-8000-000000000001'::uuid),(2,pg_temp.uid(20))) v(n,pid) join public.partners p on p.id=v.pid;
update public.orders set status='rider_assigned',assigned_rider_id=pg_temp.uid(4),selected_bid_paisa=30000,commission_paisa=5000,total_paisa=31000,accepted_at=now() where id=pg_temp.uid(32);
insert into public.orders(id,customer_id,zone_id,size_id,partner_id,status,fulfillment_mode,pickup_slot_id,pickup_window_start_at,pickup_window_end_at,schedule_policy_id,dispatch_at,pickup_snapshot,dropoff_snapshot,tariff_snapshot_paisa,pricing_policy_id)
 select pg_temp.uid(33),pg_temp.uid(1),s.zone_id,'20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','scheduled','scheduled',s.id,s.starts_at,s.ends_at,s.policy_id,s.starts_at-interval '1 hour','{}','{}',1000,'40000000-0000-4000-8000-000000000001'
 from public.pickup_slots s where s.starts_at>now() order by s.starts_at limit 1;
select pg_temp.assert_true(exists(select from public.orders where id=pg_temp.uid(33)),'future scheduled fixture exists');
insert into public.order_events(order_id,event_type) values(pg_temp.uid(32),'fixture');
insert into public.support_cases(reporter_id,order_id,status,details) values(pg_temp.uid(2),pg_temp.uid(32),'open','Test');
insert into public.rider_bids(order_id,rider_id,amount_paisa,status,expires_at) values(pg_temp.uid(32),pg_temp.uid(4),30000,'accepted',now()+interval '5 minutes');
select pg_temp.expect_error($q$insert into public.rider_bids(order_id,rider_id,amount_paisa,status,expires_at) values(pg_temp.uid(32),pg_temp.uid(3),30000,'accepted',now()+interval '5 minutes')$q$,'23505');
select pg_temp.expect_error('update public.orders set total_paisa=36000 where id=pg_temp.uid(32)','23514');
select pg_temp.expect_error('update public.pickup_slots set reserved_count=capacity+1','23514');
select pg_temp.expect_error('update public.orders set dispatched_at=now() where id=pg_temp.uid(33)','23514');
select pg_temp.expect_error('delete from public.order_events where order_id=pg_temp.uid(32)','23514');
select pg_temp.expect_error('insert into public.order_delivery_confirmations values(pg_temp.uid(32),pg_temp.uid(1),now(),gen_random_uuid())','23503');
insert into app_private.wallet_accounts_demo(id,customer_id) values(pg_temp.uid(40),pg_temp.uid(2));
insert into app_private.wallet_entries_demo(account_id,amount_delta_paisa,kind,idempotency_key) values(pg_temp.uid(40),100,'test_credit',pg_temp.uid(41));
select pg_temp.expect_error('update app_private.wallet_entries_demo set amount_delta_paisa=200','23514');
select pg_temp.expect_error('insert into app_private.wallet_entries_demo(account_id,amount_delta_paisa,kind,idempotency_key) values(pg_temp.uid(40),100,''test_credit'',pg_temp.uid(41))','23505');
select pg_temp.expect_error('insert into app_private.rider_earnings_demo(order_id,rider_id,fare_paisa,commission_paisa,rider_net_paisa,status) values(pg_temp.uid(32),pg_temp.uid(4),30000,5000,30000,''test'')','23514');
select pg_temp.expect_error('insert into app_private.admin_overrides(order_id,admin_id,action,reason,old_state,new_state) values(pg_temp.uid(32),pg_temp.uid(7),''cancel'',''  '',''{}'',''{}'')','23514');
select pg_temp.assert_true(bool_and(relrowsecurity),'RLS on private tables') from pg_class
 where relnamespace='app_private'::regnamespace and relkind='r';
select pg_temp.assert_true(bool_and(relrowsecurity),'RLS on public application tables') from pg_class
 where relnamespace='public'::regnamespace and relkind='r';

set local role anon;
select pg_temp.expect_error('select * from public.customer_addresses','42501');
select pg_temp.expect_error('select * from public.orders','42501');
select pg_temp.expect_error('select * from public.rider_bids','42501');
select pg_temp.expect_error('select * from app_private.wallet_entries_demo','42501');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.uid(1)::text,true);
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(1))::text,true);
select pg_temp.assert_true(count(*)=1 and bool_and(customer_id=pg_temp.uid(1)),'A sees own address only') from public.customer_addresses;
with edited as (update public.customer_addresses set label='blocked' where customer_id=pg_temp.uid(2) returning id)
 select pg_temp.assert_true(count(*)=0,'B address edit filtered') from edited;
insert into public.customer_addresses(label,address_text,lat,lng,source) values('Owned','Synthetic',1,2,'user_pin');
with edited as (update public.customer_addresses set label='Updated fixture' where customer_id=pg_temp.uid(1) returning id)
 select pg_temp.assert_true(count(*)=2,'own address edits allowed') from edited;
select pg_temp.expect_error('update public.customer_addresses set customer_id=pg_temp.uid(2)','42501');
select pg_temp.assert_true(count(*)=2 and bool_and(customer_id=pg_temp.uid(1)),'A sees only own orders') from public.orders;
select pg_temp.assert_true(count(*)=0,'B timeline hidden') from (select id from public.order_events) e;
select pg_temp.assert_true(count(*)=0,'B support hidden') from public.support_cases;
select pg_temp.expect_error('insert into public.user_roles(user_id,role) values(pg_temp.uid(1),''admin'')','42501');
select pg_temp.expect_error('update public.orders set status=''completed''','42501');
select pg_temp.expect_error('update public.orders set assigned_rider_id=pg_temp.uid(4)','42501');
select pg_temp.expect_error('update public.orders set commission_paisa=0','42501');
select pg_temp.expect_error('update public.orders set total_paisa=0','42501');
select pg_temp.expect_error('update public.rider_bids set amount_paisa=0','42501');
select pg_temp.expect_error('select * from app_private.wallet_entries_demo','42501');
select pg_temp.expect_error('select * from app_private.rider_verifications','42501');
select pg_temp.expect_error('select * from app_private.rider_earnings_demo','42501');

select set_config('request.jwt.claim.sub',pg_temp.uid(3)::text,true);
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(3))::text,true);
select pg_temp.assert_true(count(*)=0,'pending rider sees no customer requests') from public.orders;
select pg_temp.expect_error('insert into public.rider_bids(order_id,rider_id,amount_paisa,status,expires_at) values(pg_temp.uid(31),pg_temp.uid(3),30000,''offered'',now()+interval ''1 hour'')','42501');
select pg_temp.expect_error('update public.rider_profiles set review_status=''approved''','42501');

select set_config('request.jwt.claim.sub',pg_temp.uid(4)::text,true);
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(4))::text,true);
select pg_temp.assert_true(count(*)=1 and bool_and(id=pg_temp.uid(32)),'approved rider sees assigned only, scheduled and unassigned hidden') from public.orders;
select pg_temp.expect_error('select * from public.pickup_slots','42501');

select set_config('request.jwt.claim.sub',pg_temp.uid(5)::text,true);
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(5))::text,true);
select pg_temp.assert_true(count(*)=2 and bool_and(partner_id='30000000-0000-4000-8000-000000000001'),'operator A sees A orders only') from public.orders;
select pg_temp.assert_true(count(*)=0,'private partner B hidden') from public.partners where id=pg_temp.uid(20);
select pg_temp.assert_true(count(*)=0,'other partner membership hidden') from public.partner_memberships where user_id=pg_temp.uid(6);
select pg_temp.expect_error('update public.orders set status=''refill_confirmed''','42501');

select set_config('request.jwt.claim.sub',pg_temp.uid(7)::text,true);
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.uid(7))::text,true);
select pg_temp.assert_true(count(*)=3,'trusted admin sees fixture orders') from public.orders where id in(pg_temp.uid(31),pg_temp.uid(32),pg_temp.uid(33));
select pg_temp.expect_error('update public.orders set status=''cancelled''','42501');
rollback;
