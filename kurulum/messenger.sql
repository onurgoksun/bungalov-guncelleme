-- Facebook Messenger: Facebook sayfası mesajları aynı botla cevaplanır (ig_accounts.kanal = 'messenger')
alter table public.ig_accounts add column if not exists kanal text not null default 'instagram';

drop function if exists public._ig_account_set(text, uuid, text, text, text, text, boolean, text);
create or replace function public._ig_account_set(p_ig text, p_fid uuid, p_slug text, p_username text, p_token text, p_env_sig text, p_refreshed boolean, p_mode text default 'ig', p_kanal text default 'instagram')
returns void language sql security definer set search_path = public as $$
  insert into public.ig_accounts (ig_id, facility_id, slug, username, token, env_sig, token_at, mode, kanal)
  values (p_ig, p_fid, coalesce(p_slug, ''), coalesce(p_username, ''), p_token, coalesce(p_env_sig, ''), case when p_refreshed then now() end,
          case when p_mode = 'fb' then 'fb' else 'ig' end, case when p_kanal = 'messenger' then 'messenger' else 'instagram' end)
  on conflict (ig_id) do update set facility_id = excluded.facility_id, slug = excluded.slug,
    username = case when excluded.username <> '' then excluded.username else ig_accounts.username end,
    token = excluded.token, env_sig = excluded.env_sig, mode = excluded.mode, kanal = excluded.kanal,
    token_at = case when p_refreshed then now() else ig_accounts.token_at end
$$;
revoke all on function public._ig_account_set(text, uuid, text, text, text, text, boolean, text, text) from public, anon, authenticated;
grant execute on function public._ig_account_set(text, uuid, text, text, text, text, boolean, text, text) to service_role;

create or replace function public.my_plan() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  return public._plan_state(v_fid) || jsonb_build_object(
    'paketler', public.plans(),
    'talep', (select jsonb_build_object('plan', plan, 'at', at) from public.plan_requests
               where facility_id = v_fid and status = 'bekliyor' order by at desc limit 1),
    'instagram', coalesce((select username from public.ig_accounts where facility_id = v_fid and kanal = 'instagram' order by created_at limit 1), ''),
    'messenger', coalesce((select username from public.ig_accounts where facility_id = v_fid and kanal = 'messenger' order by created_at limit 1), ''));
end $$;

-- Bağlantı kaldırma: Instagram ya da Facebook ayrı ayrı
create or replace function public.ig_disconnect() returns void
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  delete from public.ig_accounts where facility_id = v_fid and kanal = 'instagram';
end $$;
create or replace function public.fb_disconnect() returns void
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  delete from public.ig_accounts where facility_id = v_fid and kanal = 'messenger';
end $$;
revoke all on function public.fb_disconnect() from public, anon;
grant execute on function public.fb_disconnect() to authenticated;

create or replace function public.ig_panel()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid := public.my_facility(); v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  return jsonb_build_object(
    'bagli', exists (select 1 from public.ig_accounts where facility_id = v_fid),
    'hesap', coalesce((select username from public.ig_accounts where facility_id = v_fid and kanal = 'instagram' order by created_at limit 1), ''),
    'bugun_musteri', (select count(*) from public.ig_messages m join public.ig_threads t using (ig_id, user_id)
                       where t.facility_id = v_fid and m.role = 'musteri' and (m.at at time zone 'Europe/Istanbul')::date = v_today),
    'bugun_bot', (select count(*) from public.ig_messages m join public.ig_threads t using (ig_id, user_id)
                   where t.facility_id = v_fid and m.role = 'bot' and not m.sys and (m.at at time zone 'Europe/Istanbul')::date = v_today),
    'konusmalar', coalesce((select jsonb_agg(x order by (x->>'bekliyor')::boolean desc, x->>'son' desc) from (
        select jsonb_build_object(
          'id', t.user_id, 'kullanici', t.username, 'isim', t.name, 'son', t.last_at,
          'kanal', case when t.ig_id = 'web' then 'web' else coalesce((select a.kanal from public.ig_accounts a where a.ig_id = t.ig_id), 'instagram') end,
          'susuk', t.paused_until is not null and t.paused_until > now(), 'susuk_bitis', t.paused_until,
          'bekliyor', t.waiting, 'not', t.wait_note, 'bekleme', t.wait_at,
          'ciddi', t.lead_day is not null and t.lead_day >= v_today - 3,
          'son_mesaj', (select left(m.text, 160) from public.ig_messages m where m.ig_id = t.ig_id and m.user_id = t.user_id and not m.sys order by m.id desc limit 1),
          'son_kim', (select m.role from public.ig_messages m where m.ig_id = t.ig_id and m.user_id = t.user_id and not m.sys order by m.id desc limit 1)
        ) x
          from public.ig_threads t
         where t.facility_id = v_fid and (t.waiting or t.last_at > now() - interval '30 days')
           and exists (select 1 from public.ig_messages m where m.ig_id = t.ig_id and m.user_id = t.user_id and not m.sys)
         order by t.waiting desc, t.last_at desc limit 60) q), '[]'::jsonb));
end $$;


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
      'instagram', coalesce((select a.username from public.ig_accounts a where a.facility_id = f.id and a.kanal = 'instagram' order by a.created_at limit 1), ''),
      'messenger', coalesce((select a.username from public.ig_accounts a where a.facility_id = f.id and a.kanal = 'messenger' order by a.created_at limit 1), ''),
      'talep', (select pr.plan from public.plan_requests pr where pr.facility_id = f.id and pr.status = 'bekliyor' order by pr.at desc limit 1)) x
    from public.facilities f) q), '[]'::jsonb);
end $$;
revoke all on function public.list_facilities() from public, anon;
grant execute on function public.list_facilities() to authenticated;


select kanal, count(*) from public.ig_accounts group by kanal;
