-- Forward-only B2 integration fix. The original B2 migration remains unchanged.
create or replace function public.preview_order(
  size_id uuid, address_id uuid, fulfillment_mode public.fulfillment_mode, slot_id uuid default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare raw jsonb;
begin
  raw := app_private.preview_order(size_id,address_id,fulfillment_mode,slot_id);
  return jsonb_build_object(
    'quote_id',raw->'quote_id','partner_id',raw->'partner_id','refill_paisa',raw->'refill_paisa',
    'bid_min_paisa',raw->'bid_min_paisa','bid_max_paisa',raw->'bid_max_paisa',
    'commission_mode',raw->'commission_mode','commission_value',raw->'commission_value',
    'expires_at',to_char((raw->>'expires_at')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'display_timezone','Asia/Karachi'
  );
end $$;

create or replace function public.create_order(
  size_id uuid, address_id uuid, fulfillment_mode public.fulfillment_mode, slot_id uuid,
  quote_id uuid, payment_method text, idempotency_key uuid
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare raw jsonb; win jsonb;
begin
  raw := app_private.create_order(size_id,address_id,fulfillment_mode,slot_id,quote_id,payment_method,idempotency_key);
  win := raw->'window';
  return jsonb_build_object(
    'id',raw->'id','public_code',raw->'public_code','status',raw->'status',
    'fulfillment_mode',raw->'fulfillment_mode','size_id',raw->'size_id',
    'partner_id',raw->'partner_id','zone_id',raw->'zone_id',
    'assigned_rider_id',raw->'assigned_rider_id',
    'window',case when win is null or win = 'null'::jsonb then null else jsonb_build_object(
      'starts_at',to_char((win->>'starts_at')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'ends_at',to_char((win->>'ends_at')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'display_timezone','Asia/Karachi') end,
    'estimated_return_at',case when raw->>'estimated_return_at' is null then null else to_char((raw->>'estimated_return_at')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,
    'dispatch_at',case when raw->>'dispatch_at' is null then null else to_char((raw->>'dispatch_at')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,
    'bid_closes_at',case when raw->>'bid_closes_at' is null then null else to_char((raw->>'bid_closes_at')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,
    'refill_paisa',raw->'refill_paisa','quote',raw->'quote','version',raw->'version'
  );
end $$;

revoke all on function app_private.quote_order(uuid,uuid,public.fulfillment_mode,uuid) from public, anon, authenticated;
revoke all on function app_private.create_order_from_quote(uuid,text,uuid) from public, anon, authenticated;
revoke all on function app_private.preview_order(uuid,uuid,public.fulfillment_mode,uuid) from public, anon, authenticated;
revoke all on function app_private.create_order(uuid,uuid,public.fulfillment_mode,uuid,uuid,text,uuid) from public, anon, authenticated;
revoke all on function public.preview_order(uuid,uuid,public.fulfillment_mode,uuid) from public, anon, authenticated;
revoke all on function public.create_order(uuid,uuid,public.fulfillment_mode,uuid,uuid,text,uuid) from public, anon, authenticated;
grant usage on schema public to authenticated;
grant execute on function public.preview_order(uuid,uuid,public.fulfillment_mode,uuid) to authenticated;
grant execute on function public.create_order(uuid,uuid,public.fulfillment_mode,uuid,uuid,text,uuid) to authenticated;
