grant usage on schema public to authenticated;
grant select on public.profiles, public.user_roles, public.rider_profiles, public.customer_addresses,
  public.partner_memberships, public.service_zones, public.cylinder_sizes, public.partners, public.partner_prices,
  public.orders, public.rider_bids, public.order_delivery_confirmations, public.support_cases, public.notifications to authenticated;
grant select(id,order_id,event_type,from_status,to_status,created_at) on public.order_events to authenticated;
grant update(display_name,avatar_path) on public.profiles to authenticated;
grant insert(label,address_text,lat,lng,source), update(label,address_text,lat,lng,source,archived_at) on public.customer_addresses to authenticated;

create policy own_roles on public.user_roles for select to authenticated using(user_id=(select auth.uid()));
create function app_private.has_role(wanted public.app_role) returns boolean language sql stable security invoker set search_path='' as $$
  select exists(select 1 from public.user_roles where user_id=(select auth.uid()) and role=wanted and status='active')
$$;
-- Stored policies resolve this function by OID; clients cannot look up names in app_private.
revoke all on function app_private.has_role(public.app_role) from public,anon,authenticated;
grant execute on function app_private.has_role(public.app_role) to authenticated;
create policy own_profile on public.profiles for select to authenticated using(user_id=(select auth.uid()));
create policy edit_profile on public.profiles for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy own_addresses on public.customer_addresses for all to authenticated
  using(customer_id=(select auth.uid()) and (select app_private.has_role('customer')))
  with check(customer_id=(select auth.uid()) and (select app_private.has_role('customer')));
create policy own_membership on public.partner_memberships for select to authenticated using(user_id=(select auth.uid()) and (select app_private.has_role('partner')));
create policy own_rider on public.rider_profiles for select to authenticated using(user_id=(select auth.uid()));
create policy enabled_zones on public.service_zones for select to authenticated using(enabled);
create policy active_sizes on public.cylinder_sizes for select to authenticated using(active);
create policy partner_catalog on public.partners for select to authenticated using((approved and active) or exists
  (select 1 from public.partner_memberships m where m.partner_id=partners.id and m.status='active'));
create policy tariffs on public.partner_prices for select to authenticated using(exists
  (select 1 from public.partner_memberships m where m.partner_id=partner_prices.partner_id and m.status='active'));
create policy scoped_orders on public.orders for select to authenticated using(
  (customer_id=(select auth.uid()) and (select app_private.has_role('customer')))
  or (assigned_rider_id=(select auth.uid()) and status<>'scheduled' and (select app_private.has_role('rider'))
    and exists(select 1 from public.rider_profiles r where r.user_id=orders.assigned_rider_id and r.review_status='approved'))
  or exists(select 1 from public.partner_memberships m where m.partner_id=orders.partner_id and m.status='active')
  or (select app_private.has_role('admin'))
);
create policy visible_bids on public.rider_bids for select to authenticated using(
  (rider_id=(select auth.uid()) and (select app_private.has_role('rider'))) or (select app_private.has_role('admin'))
  or exists(select 1 from public.orders o where o.id=rider_bids.order_id and o.customer_id=(select auth.uid()))
);
create policy visible_events on public.order_events for select to authenticated using(exists(select 1 from public.orders o where o.id=order_events.order_id));
create policy own_receipt on public.order_delivery_confirmations for select to authenticated using(customer_id=(select auth.uid()) or (select app_private.has_role('admin')));
create policy own_cases on public.support_cases for select to authenticated using(reporter_id=(select auth.uid()) or (select app_private.has_role('admin')));
create policy own_notice on public.notifications for select to authenticated using(recipient_id=(select auth.uid()));

create function app_private.reject_history_change() returns trigger language plpgsql set search_path='' as $$
begin
  raise exception 'history is append-only' using errcode='23514';
end $$;
revoke all on function app_private.reject_history_change() from public,anon,authenticated;
do $$
declare rel regclass;
begin
  foreach rel in array array['public.order_events'::regclass,'public.order_delivery_confirmations'::regclass,
    'app_private.admin_overrides'::regclass,'app_private.order_schedule_events'::regclass,'app_private.wallet_entries_demo'::regclass,
    'app_private.rider_earnings_demo'::regclass,'app_private.platform_entries_demo'::regclass,'app_private.admin_audit_logs'::regclass]
  loop
    execute format('create trigger protect_history before update or delete on %s for each row execute function app_private.reject_history_change()',rel);
  end loop;
end $$;
