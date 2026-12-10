-- Herkese açık tesis bilgisi (rezervasyon sayfası ve web sohbeti için): yalnızca ad, yer, adres, web sitesi
create or replace function public.public_fac_info(p_slug text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'slug', f.public_slug,
    'ad', coalesce(nullif(t.data->>'ad', ''), f.name),
    'yer', coalesce(t.data->>'yer', ''),
    'adres', coalesce(t.data->>'adres', ''),
    'web', coalesce(t.data->>'web', ''))
  from public.facilities f
  left join public.records t on t.facility_id = f.id and t.kind = 'settings' and t.rec_id = 'tesis' and not coalesce(t.deleted, false)
  where f.public_slug = lower(p_slug)
  limit 1
$$;
revoke all on function public.public_fac_info(text) from public;
grant execute on function public.public_fac_info(text) to anon, authenticated, service_role;

-- Web sohbeti: slug'a göre tesis kimliği (sunucu kullanır)
create or replace function public._fac_by_slug(p_slug text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('fid', f.id, 'slug', f.public_slug, 'name', f.name)
  from public.facilities f where f.public_slug = lower(p_slug) limit 1
$$;
revoke all on function public._fac_by_slug(text) from public, anon, authenticated;
grant execute on function public._fac_by_slug(text) to service_role;

-- Bir tesisin Instagram hesabı (varsa)
create or replace function public._ig_account_for(p_fid uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select to_jsonb(a) from public.ig_accounts a where a.facility_id = p_fid order by a.created_at limit 1
$$;
revoke all on function public._ig_account_for(uuid) from public, anon, authenticated;
grant execute on function public._ig_account_for(uuid) to service_role;

select public_slug from public.facilities;
