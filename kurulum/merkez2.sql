-- Yönetim paneli: tesis listesine tür, e-posta, bu ayın yapay zekâ maliyeti ve paket fiyatı eklenir
create or replace function public.list_facilities() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_ay text := public._this_month();
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için platform yöneticisi olmalısınız'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'created_at') desc) from (
    select jsonb_build_object(
      'id', f.id, 'name', f.name, 'slug', coalesce(f.public_slug, ''), 'created_at', f.created_at,
      'kind', coalesce(f.kind, ''),
      'paid_until', f.paid_until, 'invite_code', coalesce(f.invite_code, ''), 'note', f.platform_note,
      'users', (select count(*) from public.members m where m.facility_id = f.id and m.active),
      'admin', (select m.username from public.members m where m.facility_id = f.id and m.role = 'admin' and m.active order by m.created_at limit 1),
      'email', (select u.email from public.members m join auth.users u on u.id = m.user_id
                where m.facility_id = f.id and m.role = 'admin' and m.active order by m.created_at limit 1),
      'reservations', (select count(*) from public.records r where r.facility_id = f.id and r.kind = 'reservations' and not r.deleted),
      'last_used', (select max(r.updated_at) from public.records r where r.facility_id = f.id),
      'asistan', public._plan_state(f.id),
      'fiyat', coalesce((select (p->>'fiyat')::int from jsonb_array_elements(public.plans()) p
                         where p->>'id' = f.plan and (f.plan_until is null or f.plan_until >= current_date)), 0),
      'maliyet_usd', coalesce((select round(sum(k.cost_usd)::numeric, 4) from public.ai_kullanim k where k.facility_id = f.id and k.ay = v_ay), 0),
      'cagri', coalesce((select sum(k.calls) from public.ai_kullanim k where k.facility_id = f.id and k.ay = v_ay), 0),
      'instagram', coalesce((select a.username from public.ig_accounts a where a.facility_id = f.id order by a.created_at limit 1), ''),
      'talep', (select pr.plan from public.plan_requests pr where pr.facility_id = f.id and pr.status = 'bekliyor' order by pr.at desc limit 1)) x
    from public.facilities f) q), '[]'::jsonb);
end $$;
revoke all on function public.list_facilities() from public, anon;
grant execute on function public.list_facilities() to authenticated;

-- Panel özeti: dolar kuru ve ay
create or replace function public.platform_ozet() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Yetkisiz'; end if;
  return jsonb_build_object('ay', public._this_month(), 'usd_try', public._usd_try(),
    'maliyet_usd', coalesce((select round(sum(cost_usd)::numeric, 4) from public.ai_kullanim where ay = public._this_month()), 0));
end $$;
revoke all on function public.platform_ozet() from public, anon;
grant execute on function public.platform_ozet() to authenticated;

select count(*) as tesis from public.facilities;
