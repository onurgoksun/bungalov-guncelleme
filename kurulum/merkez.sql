-- Merkez yönetici (platform) için destek modu: merkez hesabı bir tesisin içine geçici olarak girebilir.
create table if not exists public.platform_support (
  user_id uuid primary key,
  facility_id uuid not null references public.facilities(id) on delete cascade,
  since timestamptz not null default now()
);
alter table public.platform_support enable row level security;
revoke all on public.platform_support from anon, authenticated;

-- Kullanıcının tesisi: üyeliği varsa o; yoksa (yalnızca merkez yöneticisi) destek için girdiği tesis
create or replace function public.my_facility() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select facility_id from public.members where user_id = auth.uid() and active),
    (select s.facility_id from public.platform_support s join public.platform_admins p on p.user_id = s.user_id
      where s.user_id = auth.uid()))
$$;

create or replace function public.is_facility_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.members where user_id = auth.uid() and active and role = 'admin')
      or exists (select 1 from public.platform_support s join public.platform_admins p on p.user_id = s.user_id
                  where s.user_id = auth.uid())
$$;

create or replace function public.my_membership() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('facility_id', m.facility_id, 'facility_name', f.name, 'username', m.username,
        'display_name', m.display_name, 'role', m.role, 'active', m.active, 'support', false)
       from public.members m join public.facilities f on f.id = m.facility_id where m.user_id = auth.uid()),
    (select jsonb_build_object('facility_id', f.id, 'facility_name', f.name, 'username', 'merkez',
        'display_name', 'Merkez (destek)', 'role', 'admin', 'active', true, 'support', true)
       from public.platform_support s join public.platform_admins p on p.user_id = s.user_id
       join public.facilities f on f.id = s.facility_id where s.user_id = auth.uid()))
$$;

create or replace function public.support_enter(p_fid uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Bu işlem için merkez yöneticisi olmalısınız'; end if;
  if exists (select 1 from public.members where user_id = auth.uid() and active) then
    raise exception 'Bu hesap bir tesise bağlı; destek modu yalnızca merkez hesabında kullanılabilir';
  end if;
  if not exists (select 1 from public.facilities where id = p_fid) then raise exception 'Tesis bulunamadı'; end if;
  insert into public.platform_support (user_id, facility_id) values (auth.uid(), p_fid)
  on conflict (user_id) do update set facility_id = excluded.facility_id, since = now();
  return public.my_membership();
end $$;

create or replace function public.support_exit() returns boolean
language plpgsql security definer set search_path = public as $$
begin
  delete from public.platform_support where user_id = auth.uid();
  return true;
end $$;

revoke all on function public.support_enter(uuid) from public, anon;
revoke all on function public.support_exit() from public, anon;
grant execute on function public.support_enter(uuid) to authenticated;
grant execute on function public.support_exit() to authenticated;

select 'tamam' as durum;
