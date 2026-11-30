-- Synthetic demo configuration only. No real identities, addresses, inventory or payment data.
insert into public.service_zones(id,name,city,center_lat,center_lng,radius_m)
values ('10000000-0000-4000-8000-000000000001','Synthetic Karachi test zone','Karachi',24.86,67.01,2500)
on conflict do nothing;

insert into public.cylinder_sizes(id,label,nominal_kg,sort_order) values
 ('20000000-0000-4000-8000-000000000001','Demo 6 kg',6,1),
 ('20000000-0000-4000-8000-000000000002','Demo 11.8 kg',11.8,2),
 ('20000000-0000-4000-8000-000000000003','Demo 15 kg',15,3)
on conflict do nothing;

insert into public.partners(id,name,location,lat,lng,zone_id,approved,active,capacity_status)
values ('30000000-0000-4000-8000-000000000001','Synthetic refill partner','Demo point A',24.861,67.011,
        '10000000-0000-4000-8000-000000000001',true,true,'available')
on conflict do nothing;

insert into public.partner_prices(partner_id,cylinder_size_id,refill_price_paisa,effective_from)
select '30000000-0000-4000-8000-000000000001',id,sort_order*125000,'2026-01-01T00:00:00Z'
from public.cylinder_sizes where id in (
 '20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003')
on conflict do nothing;

insert into app_private.pricing_policies(id,zone_id,bid_min_paisa,bid_max_paisa,commission_mode,commission_value,valid_from)
values ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',20000,50000,'fixed_paisa',5000,'2026-01-01T00:00:00Z')
on conflict do nothing;

insert into app_private.schedule_policies(id,zone_id,min_notice_min,max_horizon_days,slot_duration_min,dispatch_lead_min,daily_open_local,daily_close_local,effective_from)
values ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',120,7,60,60,'09:00','17:00','2026-01-01T00:00:00Z')
on conflict do nothing;

with demo_day as (select (now() at time zone 'Asia/Karachi')::date + 1 as tomorrow)
insert into public.pickup_slots(zone_id,policy_id,starts_at,ends_at,capacity)
select '10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001',
       (tomorrow + time '10:00') at time zone 'Asia/Karachi',
       (tomorrow + time '11:00') at time zone 'Asia/Karachi',2
from demo_day on conflict do nothing;
