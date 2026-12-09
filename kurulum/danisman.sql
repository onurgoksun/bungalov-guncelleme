-- =====================================================================
--  Bungalov Yönetim · Uygulama içi danışman ("Bilge") — günlük kullanım sınırı
--  Supabase SQL Editor'de çalıştırılır; tekrar çalıştırmak zararsızdır.
-- =====================================================================
create table if not exists public.danisman_usage (
  facility_id uuid not null,
  day         date not null,
  n           int  not null default 0,
  primary key (facility_id, day)
);
alter table public.danisman_usage enable row level security;   -- politika yok: yalnızca sunucu

-- Bir soru hakkı kullanır; sınır dolduysa -1, değilse kalan hak sayısı
create or replace function public._danisman_take(p_fid uuid, p_limit int)
returns int language plpgsql security definer set search_path = public as $$
declare v_day date := (now() at time zone 'Europe/Istanbul')::date; v_n int;
begin
  insert into public.danisman_usage (facility_id, day, n) values (p_fid, v_day, 0) on conflict do nothing;
  update public.danisman_usage set n = n + 1 where facility_id = p_fid and day = v_day and n < p_limit returning n into v_n;
  delete from public.danisman_usage where day < v_day - 60;
  return case when v_n is null then -1 else p_limit - v_n end;
end $$;
revoke execute on function public._danisman_take(uuid, int) from public, anon, authenticated;
grant execute on function public._danisman_take(uuid, int) to service_role;
