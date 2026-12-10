-- Merkez ekranı: tesis listesinde asistan paketi, kullanım, bağlı Instagram ve bekleyen paket talebi
create or replace function public.list_facilities() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için platform yöneticisi olmalısınız'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'created_at') desc) from (
    select jsonb_build_object(
      'id', f.id, 'name', f.name, 'slug', coalesce(f.public_slug, ''), 'created_at', f.created_at,
      'paid_until', f.paid_until, 'invite_code', coalesce(f.invite_code, ''), 'note', f.platform_note,
      'users', (select count(*) from public.members m where m.facility_id = f.id and m.active),
      'admin', (select m.username from public.members m where m.facility_id = f.id and m.role = 'admin' and m.active order by m.created_at limit 1),
      'reservations', (select count(*) from public.records r where r.facility_id = f.id and r.kind = 'reservations' and not r.deleted),
      'last_used', (select max(r.updated_at) from public.records r where r.facility_id = f.id),
      'asistan', public._plan_state(f.id),
      'instagram', coalesce((select a.username from public.ig_accounts a where a.facility_id = f.id order by a.created_at limit 1), ''),
      'talep', (select pr.plan from public.plan_requests pr where pr.facility_id = f.id and pr.status = 'bekliyor' order by pr.at desc limit 1)) x
    from public.facilities f) q), '[]'::jsonb);
end $$;

drop function if exists public.set_facility_plan(uuid, text, date);
create or replace function public.set_facility_plan(p_fid uuid, p_plan text, p_until date) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Yetkisiz'; end if;
  if coalesce(p_plan, '') <> '' and not exists (select 1 from jsonb_array_elements(public.plans()) x where x->>'id' = p_plan) then
    raise exception 'Geçersiz paket';
  end if;
  update public.facilities set plan = coalesce(p_plan, ''), plan_until = p_until where id = p_fid;
  update public.plan_requests set status = 'tamam', done_at = now() where facility_id = p_fid and status = 'bekliyor';
  return public.list_facilities();
end $$;
revoke all on function public.set_facility_plan(uuid, text, date) from public, anon;
grant execute on function public.set_facility_plan(uuid, text, date) to authenticated;

select count(*) as bekleyen_talep from public.plan_requests where status = 'bekliyor';
