-- =====================================================================
--  Abonelik: yapay zekâ asistanı (Instagram/WhatsApp botu, Bilge danışman) paketli satılır.
--  Plus / Pro / Max: aylık ücret ve o ücretin yarısı kadar yapay zekâ kullanım bütçesi (TL).
--  Bot ve Bilge her çağrıda _ai_allowed ile kontrol eder, maliyeti _ai_usage_add ile yazar.
-- =====================================================================

alter table public.facilities add column if not exists plan text not null default '';
alter table public.facilities add column if not exists plan_until date;              -- boş = süresiz
alter table public.facilities add column if not exists ai_unlimited boolean not null default false;

-- Paketler (fiyat ve bütçe TL). Uygulama da buradan okur.
create or replace function public.plans() returns jsonb
language sql immutable as $$
  select '[
    {"id": "plus", "ad": "Plus", "fiyat": 1000, "butce": 500,  "yorum": false},
    {"id": "pro",  "ad": "Pro",  "fiyat": 2000, "butce": 1000, "yorum": true},
    {"id": "max",  "ad": "Max",  "fiyat": 4000, "butce": 2000, "yorum": true}
  ]'::jsonb
$$;

-- Platform ayarları (dolar kuru gibi); merkez yöneticisi günceller
create table if not exists public.platform_ayar (
  k text primary key,
  v jsonb not null
);
alter table public.platform_ayar enable row level security;
insert into public.platform_ayar (k, v) values ('usd_try', '43') on conflict (k) do nothing;

-- Aylık yapay zekâ kullanımı (dolar cinsinden maliyet; TL'ye kurla çevrilir)
create table if not exists public.ai_kullanim (
  facility_id uuid not null references public.facilities(id) on delete cascade,
  ay          text not null,                     -- YYYY-MM (Türkiye saati)
  kaynak      text not null,                     -- instagram | yorum | web | bilge
  calls       int not null default 0,
  cost_usd    numeric not null default 0,
  primary key (facility_id, ay, kaynak)
);
alter table public.ai_kullanim enable row level security;

-- Abonelik talepleri (online ödeme bağlanana kadar merkez elle açar)
create table if not exists public.plan_requests (
  id          bigserial primary key,
  facility_id uuid not null references public.facilities(id) on delete cascade,
  plan        text not null,
  at          timestamptz not null default now(),
  status      text not null default 'bekliyor',  -- bekliyor | tamam | iptal
  done_at     timestamptz
);
alter table public.plan_requests enable row level security;

-- Instagram bağlama: uygulamadaki düğme tek kullanımlık bir anahtar alır, Meta dönüşünde tesis buradan bulunur
create table if not exists public.ig_connect_states (
  nonce       text primary key,
  facility_id uuid not null references public.facilities(id) on delete cascade,
  at          timestamptz not null default now()
);
alter table public.ig_connect_states enable row level security;

create or replace function public._this_month() returns text
language sql stable as $$ select to_char(now() at time zone 'Europe/Istanbul', 'YYYY-MM') $$;

create or replace function public._usd_try() returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select (v #>> '{}')::numeric from public.platform_ayar where k = 'usd_try'), 43)
$$;

-- Tesisin abonelik durumu (bot, Bilge ve uygulama ortak kullanır)
create or replace function public._plan_state(p_fid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_f record; v_p jsonb; v_used numeric; v_budget numeric; v_active boolean; v_reason text := '';
begin
  select plan, plan_until, ai_unlimited into v_f from public.facilities where id = p_fid;
  if not found then return jsonb_build_object('ok', false, 'neden', 'tesis_yok'); end if;
  select x into v_p from jsonb_array_elements(public.plans()) x where x->>'id' = v_f.plan;
  v_used := round(coalesce((select sum(cost_usd) from public.ai_kullanim where facility_id = p_fid and ay = public._this_month()), 0) * public._usd_try(), 2);
  v_budget := coalesce((v_p->>'butce')::numeric, 0);
  v_active := v_f.ai_unlimited or (v_p is not null and (v_f.plan_until is null or v_f.plan_until >= (now() at time zone 'Europe/Istanbul')::date));
  if not v_active then
    v_reason := case when v_p is null then 'plan_yok' else 'sure_doldu' end;
  elsif not v_f.ai_unlimited and v_used >= v_budget then
    v_reason := 'butce_doldu';
  end if;
  return jsonb_build_object(
    'ok', v_reason = '', 'neden', v_reason, 'aktif', v_active,
    'plan', v_f.plan, 'plan_ad', coalesce(v_p->>'ad', ''), 'bitis', v_f.plan_until, 'sinirsiz', v_f.ai_unlimited,
    'butce', v_budget, 'kullanilan', v_used,
    'yorum', v_f.ai_unlimited or coalesce((v_p->>'yorum')::boolean, false));
end $$;

-- Bot ve Bilge: bu tesis yapay zekâ kullanabilir mi?
create or replace function public._ai_allowed(p_fid uuid) returns jsonb
language sql stable security definer set search_path = public as $$ select public._plan_state(p_fid) $$;

-- Bot ve Bilge: bir çağrının maliyetini yazar
create or replace function public._ai_usage_add(p_fid uuid, p_kaynak text, p_cost_usd numeric) returns void
language sql security definer set search_path = public as $$
  insert into public.ai_kullanim (facility_id, ay, kaynak, calls, cost_usd)
  values (p_fid, public._this_month(), left(coalesce(p_kaynak, ''), 20), 1, greatest(coalesce(p_cost_usd, 0), 0))
  on conflict (facility_id, ay, kaynak) do update
    set calls = ai_kullanim.calls + 1, cost_usd = ai_kullanim.cost_usd + excluded.cost_usd
$$;

-- Uygulama: kendi tesisimin abonelik durumu, paketler, bekleyen talep, bağlı Instagram
create or replace function public.my_plan() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  return public._plan_state(v_fid) || jsonb_build_object(
    'paketler', public.plans(),
    'talep', (select jsonb_build_object('plan', plan, 'at', at) from public.plan_requests
               where facility_id = v_fid and status = 'bekliyor' order by at desc limit 1),
    'instagram', coalesce((select username from public.ig_accounts where facility_id = v_fid order by created_at limit 1), ''));
end $$;

-- Uygulama: abonelik talebi (online ödeme gelene kadar merkez onaylar)
create or replace function public.request_plan(p_plan text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  if not exists (select 1 from jsonb_array_elements(public.plans()) x where x->>'id' = p_plan) then raise exception 'Geçersiz paket'; end if;
  update public.plan_requests set status = 'iptal', done_at = now() where facility_id = v_fid and status = 'bekliyor';
  insert into public.plan_requests (facility_id, plan) values (v_fid, p_plan);
  return public.my_plan();
end $$;

-- Uygulama: Instagram bağlama düğmesi için tek kullanımlık anahtar (30 dk geçerli)
create or replace function public.ig_connect_start() returns text
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility(); v_n text;
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  if not coalesce((public._plan_state(v_fid)->>'aktif')::boolean, false) then raise exception 'Önce bir asistan paketi seçin'; end if;
  delete from public.ig_connect_states where at < now() - interval '1 day';
  v_n := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.ig_connect_states (nonce, facility_id) values (v_n, v_fid);
  return v_n;
end $$;

-- Sunucu (Meta dönüşü): anahtarı kullanır ve siler; tesisi döndürür
create or replace function public._ig_connect_take(p_nonce text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_fid uuid;
begin
  delete from public.ig_connect_states where nonce = p_nonce and at > now() - interval '30 minutes' returning facility_id into v_fid;
  if v_fid is null then return null; end if;
  return jsonb_build_object('facility_id', v_fid, 'slug', coalesce((select public_slug from public.facilities where id = v_fid), ''));
end $$;

-- Uygulama: bağlı Instagram hesabını kaldır
create or replace function public.ig_disconnect() returns void
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  delete from public.ig_accounts where facility_id = v_fid;
end $$;

-- Merkez: talepler ve paket atama
create or replace function public.list_plan_requests() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Yetkisiz'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'tesis_id', r.facility_id, 'tesis', f.name, 'plan', r.plan, 'at', r.at) order by r.at desc)
    from public.plan_requests r join public.facilities f on f.id = r.facility_id where r.status = 'bekliyor'), '[]'::jsonb);
end $$;

create or replace function public.set_facility_plan(p_fid uuid, p_plan text, p_until date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Yetkisiz'; end if;
  if coalesce(p_plan, '') <> '' and not exists (select 1 from jsonb_array_elements(public.plans()) x where x->>'id' = p_plan) then
    raise exception 'Geçersiz paket';
  end if;
  update public.facilities set plan = coalesce(p_plan, ''), plan_until = p_until where id = p_fid;
  update public.plan_requests set status = 'tamam', done_at = now() where facility_id = p_fid and status = 'bekliyor';
end $$;

-- Tesis verisi tesis kimliğiyle (bot için; rezervasyon sayfası kısa adı olmayan tesisler de)
create or replace function public._fac_data(p_fid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_name text; v_slug text;
begin
  select name, public_slug into v_name, v_slug from public.facilities where id = p_fid;
  if v_name is null then return null; end if;
  if coalesce(v_slug, '') <> '' then return public._pay_data(v_slug); end if;
  return jsonb_build_object(
    'fid', p_fid, 'name', coalesce(v_name, ''), 'on', false,
    'pay', jsonb_build_object('on', false, 'kapora_pct', 30, 'min_nights', 1, 'policy', ''),
    'bungalows', coalesce((select jsonb_agg(x) from public._rec(p_fid, 'bungalows') x), '[]'::jsonb),
    'prices', coalesce((select jsonb_object_agg(r.rec_id, r.data) from public.records r
                         where r.facility_id = p_fid and r.kind = 'prices' and not coalesce(r.deleted, false)
                           and r.rec_id >= to_char(now() - interval '1 day', 'YYYY-MM-DD')), '{}'::jsonb),
    'settings', jsonb_build_object(
        'streak', (select r.data from public.records r where r.facility_id = p_fid and r.kind = 'settings' and r.rec_id = 'streak' and not coalesce(r.deleted, false)),
        'special_price', (select r.data from public.records r where r.facility_id = p_fid and r.kind = 'settings' and r.rec_id = 'special_price' and not coalesce(r.deleted, false)),
        'weekend_days', (select r.data from public.records r where r.facility_id = p_fid and r.kind = 'settings' and r.rec_id = 'weekend_days' and not coalesce(r.deleted, false))),
    'campaigns', coalesce((select jsonb_agg(x) from public._rec(p_fid, 'campaigns') x), '[]'::jsonb),
    'custom_days', coalesce((select jsonb_agg(x) from public._rec(p_fid, 'custom_days') x), '[]'::jsonb));
end $$;

-- Labella: kurucu tesis, sınırsız
update public.facilities set ai_unlimited = true, plan = 'max', plan_until = null where public_slug = 'labella';

do $$
declare fn text;
begin
  foreach fn in array array['_plan_state(uuid)', '_ai_allowed(uuid)', '_ai_usage_add(uuid,text,numeric)', '_ig_connect_take(text)', '_fac_data(uuid)', '_usd_try()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', fn);
    execute format('grant execute on function public.%s to service_role', fn);
  end loop;
  foreach fn in array array['my_plan()', 'request_plan(text)', 'ig_connect_start()', 'ig_disconnect()', 'list_plan_requests()', 'set_facility_plan(uuid,text,date)'] loop
    execute format('revoke all on function public.%s from public, anon', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
end $$;
grant execute on function public.plans() to anon, authenticated;

select name, plan, ai_unlimited from public.facilities order by created_at;
