-- Bot çok tesisli: bütün bağlı hesaplar, Labella'nın web sohbeti için öncelikli hesap, tesis ayarlarından WhatsApp/Google
create or replace function public._ig_accounts_all()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at), '[]'::jsonb) from public.ig_accounts a
$$;

create or replace function public._ig_account_any()
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(a) from public.ig_accounts a order by (a.slug = 'labella') desc, a.created_at limit 1
$$;

-- Asistan ayarı + (boşsa) tesis bilgilerindeki WhatsApp, Google ve web sitesi
create or replace function public._ig_cfg(p_fid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  with x as (
    select coalesce((select r.data from public.records r where r.facility_id = p_fid and r.kind = 'settings'
                      and r.rec_id = 'instagram_bot' and not coalesce(r.deleted, false)), '{}'::jsonb) as bot,
           coalesce((select r.data from public.records r where r.facility_id = p_fid and r.kind = 'settings'
                      and r.rec_id = 'tesis' and not coalesce(r.deleted, false)), '{}'::jsonb) as t)
  select bot || jsonb_strip_nulls(jsonb_build_object(
      'whatsapp', case when coalesce(bot->>'whatsapp', '') = '' then nullif(t->>'whatsapp', '') end,
      'google',   case when coalesce(bot->>'google', '') = '' then nullif(t->>'google', '') end,
      'web',      case when coalesce(bot->>'web', '') = '' then nullif(t->>'web', '') end))
    from x
$$;

revoke all on function public._ig_accounts_all() from public, anon, authenticated;
grant execute on function public._ig_accounts_all() to service_role;
select jsonb_array_length(public._ig_accounts_all()) as hesap, public._ig_account_any()->>'username' as ana_hesap;
