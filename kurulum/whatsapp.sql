-- WhatsApp: işletmenin WhatsApp numarası aynı botla cevaplanır (ig_accounts.kanal = 'whatsapp', ig_id = phone_number_id)
create or replace function public._ig_account_set(p_ig text, p_fid uuid, p_slug text, p_username text, p_token text, p_env_sig text, p_refreshed boolean, p_mode text default 'ig', p_kanal text default 'instagram')
returns void language sql security definer set search_path = public as $$
  insert into public.ig_accounts (ig_id, facility_id, slug, username, token, env_sig, token_at, mode, kanal)
  values (p_ig, p_fid, coalesce(p_slug, ''), coalesce(p_username, ''), p_token, coalesce(p_env_sig, ''), case when p_refreshed then now() end,
          case when p_mode = 'fb' then 'fb' else 'ig' end,
          case when p_kanal in ('messenger', 'whatsapp') then p_kanal else 'instagram' end)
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
    'messenger', coalesce((select username from public.ig_accounts where facility_id = v_fid and kanal = 'messenger' order by created_at limit 1), ''),
    'whatsapp', coalesce((select username from public.ig_accounts where facility_id = v_fid and kanal = 'whatsapp' order by created_at limit 1), ''));
end $$;

create or replace function public.wa_disconnect() returns void
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  delete from public.ig_accounts where facility_id = v_fid and kanal = 'whatsapp';
end $$;
revoke all on function public.wa_disconnect() from public, anon;
grant execute on function public.wa_disconnect() to authenticated;

select true as tamam;
