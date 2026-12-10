-- Çok tesisli kullanım: davet kodu ile tesis açma, platform yöneticisi için tesis listesi ve abonelik süresi
create table if not exists public.invite_codes (
  code text primary key,
  note text not null default '',
  created_at timestamptz not null default now(),
  created_by uuid,
  max_uses int not null default 1,
  uses int not null default 0,
  last_used_at timestamptz
);
alter table public.invite_codes enable row level security;
revoke all on public.invite_codes from anon, authenticated;

create table if not exists public.platform_admins (user_id uuid primary key);
alter table public.platform_admins enable row level security;
revoke all on public.platform_admins from anon, authenticated;
-- İlk platform yöneticileri: Labella tesisinin yöneticileri
insert into public.platform_admins (user_id)
select m.user_id from public.members m join public.facilities f on f.id = m.facility_id
 where f.public_slug = 'labella' and m.role = 'admin' and m.active
on conflict do nothing;

alter table public.facilities add column if not exists created_at timestamptz not null default now();
alter table public.facilities add column if not exists paid_until date;
alter table public.facilities add column if not exists invite_code text;
alter table public.facilities add column if not exists platform_note text not null default '';

create or replace function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;

create or replace function public.create_invite(p_note text, p_uses int default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_code text;
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için platform yöneticisi olmalısınız'; end if;
  loop
    v_code := upper(substr(translate(encode(extensions.gen_random_bytes(8), 'base64'), '+/=0O1IL', ''), 1, 6));
    exit when length(v_code) = 6 and not exists (select 1 from public.invite_codes where code = v_code);
  end loop;
  insert into public.invite_codes (code, note, created_by, max_uses)
  values (v_code, left(coalesce(trim(p_note), ''), 120), auth.uid(), greatest(1, least(coalesce(p_uses, 1), 50)));
  return public.list_invites();
end $$;

create or replace function public.list_invites() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için platform yöneticisi olmalısınız'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', code, 'note', note, 'created_at', created_at,
      'max_uses', max_uses, 'uses', uses, 'last_used_at', last_used_at) order by created_at desc)
    from public.invite_codes where created_at > now() - interval '180 days'), '[]'::jsonb);
end $$;

create or replace function public.list_facilities() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için platform yöneticisi olmalısınız'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'created_at') desc) from (
    select jsonb_build_object(
      'id', f.id, 'name', f.name, 'slug', coalesce(f.public_slug, ''), 'created_at', f.created_at,
      'paid_until', f.paid_until, 'invite_code', coalesce(f.invite_code, ''), 'note', f.platform_note,
      'users', (select count(*) from public.members m where m.facility_id = f.id and m.active),
      'admin', (select m.username from public.members m where m.facility_id = f.id and m.role = 'admin' order by m.created_at limit 1),
      'reservations', (select count(*) from public.records r where r.facility_id = f.id and r.kind = 'reservations' and not r.deleted),
      'last_used', (select max(r.updated_at) from public.records r where r.facility_id = f.id)) x
    from public.facilities f) q), '[]'::jsonb);
end $$;

create or replace function public.set_facility_paid(p_fid uuid, p_until date, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için platform yöneticisi olmalısınız'; end if;
  update public.facilities set paid_until = p_until, platform_note = coalesce(left(trim(p_note), 300), platform_note) where id = p_fid;
  return public.list_facilities();
end $$;

-- Tesis açma artık davet kodu ister (eski 3 parametreli sürüm kaldırılır)
drop function if exists public.create_facility(text, text, text);
create or replace function public.create_facility(p_name text, p_username text, p_display text, p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_fid uuid; v_email text; v_code text := upper(trim(coalesce(p_code, ''))); v_inv record;
begin
  if v_uid is null then raise exception 'Giriş yapılmamış'; end if;
  if exists (select 1 from public.members where user_id = v_uid) then raise exception 'Bu hesap zaten bir tesise bağlı'; end if;
  select * into v_inv from public.invite_codes where code = v_code for update;
  if v_inv is null or v_inv.uses >= v_inv.max_uses then raise exception 'Davet kodu geçersiz ya da daha önce kullanılmış'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'Tesis adı gerekli'; end if;
  if lower(trim(p_username)) !~ '^[a-z0-9._-]{3,30}$' then raise exception 'Kullanıcı adı 3-30 karakter olmalı (harf, rakam, nokta, tire)'; end if;
  if not public.username_free(p_username) then raise exception 'Bu kullanıcı adı alınmış'; end if;
  update public.invite_codes set uses = uses + 1, last_used_at = now() where code = v_code;
  select email into v_email from auth.users where id = v_uid;
  insert into public.facilities (name, invite_code, paid_until) values (trim(p_name), v_code, (now() + interval '14 days')::date) returning id into v_fid;
  insert into public.members (user_id, facility_id, username, email, display_name, role)
  values (v_uid, v_fid, lower(trim(p_username)), v_email, coalesce(trim(p_display), ''), 'admin');
  return public.my_membership();
end $$;

-- Davet kodu ön kontrolü (hesap açmadan önce): yalnızca geçerli mi diye söyler
create or replace function public.invite_ok(p_code text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.invite_codes where code = upper(trim(coalesce(p_code, ''))) and uses < max_uses)
$$;

revoke all on function public.is_platform_admin() from public, anon;
revoke all on function public.create_invite(text, int) from public, anon;
revoke all on function public.list_invites() from public, anon;
revoke all on function public.list_facilities() from public, anon;
revoke all on function public.set_facility_paid(uuid, date, text) from public, anon;
revoke all on function public.create_facility(text, text, text, text) from public, anon;
grant execute on function public.is_platform_admin() to authenticated;
grant execute on function public.create_invite(text, int) to authenticated;
grant execute on function public.list_invites() to authenticated;
grant execute on function public.list_facilities() to authenticated;
grant execute on function public.set_facility_paid(uuid, date, text) to authenticated;
grant execute on function public.create_facility(text, text, text, text) to authenticated;
grant execute on function public.invite_ok(text) to anon, authenticated;

select count(*) as platform_yoneticisi from public.platform_admins;
