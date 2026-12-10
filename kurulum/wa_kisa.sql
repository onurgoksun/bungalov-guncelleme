-- ====================================================================
-- Kısa WhatsApp bağlantısı: labellabungalov.com/?wa=<kod> → sitedeki sohbet betiği kodu çözer ve
-- WhatsApp'ı hazır mesajla açar (uzun wa.me?text=… bağlantısı yerine)
-- ====================================================================
create table if not exists public.wa_links (
  code  text primary key,
  text  text not null,
  at    timestamptz not null default now()
);
alter table public.wa_links enable row level security;

create or replace function public._wa_put(p_text text)
returns text language plpgsql security definer set search_path = public as $$
declare v_code text; i int := 0;
begin
  select code into v_code from public.wa_links where text = left(p_text, 1000) and at > now() - interval '30 days' limit 1;
  if v_code is not null then return v_code; end if;
  delete from public.wa_links where at < now() - interval '180 days';
  loop
    v_code := substr(md5(random()::text || clock_timestamp()::text), 1, 6);
    begin
      insert into public.wa_links (code, text) values (v_code, left(p_text, 1000));
      return v_code;
    exception when unique_violation then
      i := i + 1; if i > 5 then raise; end if;
    end;
  end loop;
end $$;

create or replace function public._wa_get(p_code text)
returns text language sql stable security definer set search_path = public as $$
  select text from public.wa_links where code = lower(p_code)
$$;

revoke execute on function public._wa_put(text) from public, anon, authenticated;
revoke execute on function public._wa_get(text) from public, anon, authenticated;
grant execute on function public._wa_put(text) to service_role;
grant execute on function public._wa_get(text) to service_role;
