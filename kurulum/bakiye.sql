-- API bakiyesi: Anthropic bakiyeyi API ile vermiyor. Merkez, Console'daki bakiyeyi girer;
-- panel o andan beri bizim kaydettiğimiz harcamayı düşerek kalan bakiyeyi tahmin eder.
create or replace function public.set_api_bakiye(p_usd numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Yetkisiz'; end if;
  if p_usd is null or p_usd < 0 or p_usd > 100000 then raise exception 'Geçersiz tutar'; end if;
  insert into public.platform_ayar (k, v) values ('api_bakiye', jsonb_build_object(
      'usd', p_usd, 'at', now(),
      'baz', coalesce((select sum(cost_usd) from public.ai_kullanim), 0)))
    on conflict (k) do update set v = excluded.v;
  return public.platform_ozet();
end $$;
revoke all on function public.set_api_bakiye(numeric) from public, anon;
grant execute on function public.set_api_bakiye(numeric) to authenticated;

create or replace function public.platform_ozet() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_b jsonb; v_toplam numeric; v_ay numeric; v_gun numeric;
begin
  if not public.is_platform_admin() then raise exception 'Yetkisiz'; end if;
  v_b := (select v from public.platform_ayar where k = 'api_bakiye');
  v_toplam := coalesce((select sum(cost_usd) from public.ai_kullanim), 0);
  v_ay := coalesce((select sum(cost_usd) from public.ai_kullanim where ay = public._this_month()), 0);
  v_gun := greatest(1, extract(day from (now() at time zone 'Europe/Istanbul')));
  return jsonb_build_object('ay', public._this_month(), 'usd_try', public._usd_try(),
    'maliyet_usd', round(v_ay, 4),
    'gunluk_usd', round(v_ay / v_gun, 4),
    'bakiye_girilen', case when v_b is null then null else (v_b->>'usd')::numeric end,
    'bakiye_tarih', case when v_b is null then null else v_b->>'at' end,
    'bakiye_kalan', case when v_b is null then null
                    else round((v_b->>'usd')::numeric - (v_toplam - coalesce((v_b->>'baz')::numeric, 0)), 2) end);
end $$;
revoke all on function public.platform_ozet() from public, anon;
grant execute on function public.platform_ozet() to authenticated;

select k from public.platform_ayar;
