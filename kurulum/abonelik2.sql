-- =====================================================================
--  Abonelik 2: kota TL bütçe yerine CEVAP SAYISI.
--  Ücretsiz: her Instagram hesabı için bir kereye mahsus 100 cevap (tesis sayısından bağımsız).
--  Başlangıç 399 ₺ / 1.000 cevap · Standart 799 ₺ / 3.000 cevap (+ yorum) · Pro 1.499 ₺ / 10.000 cevap (+ yorum)
--  Bilge (uygulama içi danışman) yalnızca ücretli pakette.
-- =====================================================================

create or replace function public.plans() returns jsonb
language sql immutable as $$
  select '[
    {"id": "baslangic", "ad": "Başlangıç", "fiyat": 399,  "cevap": 1000,  "yorum": false},
    {"id": "standart",  "ad": "Standart",  "fiyat": 799,  "cevap": 3000,  "yorum": true},
    {"id": "pro",       "ad": "Pro",       "fiyat": 1499, "cevap": 10000, "yorum": true}
  ]'::jsonb
$$;

-- Eski paket adları yenilerine
update public.facilities set plan = case plan when 'plus' then 'baslangic' when 'max' then 'pro' else plan end where plan in ('plus', 'max');
update public.plan_requests set plan = case plan when 'plus' then 'baslangic' when 'max' then 'pro' else plan end where plan in ('plus', 'max');

-- Aylık gönderilen bot cevabı (tesis başına)
create table if not exists public.ai_cevap (
  facility_id uuid not null references public.facilities(id) on delete cascade,
  ay          text not null,
  n           int not null default 0,
  primary key (facility_id, ay)
);
alter table public.ai_cevap enable row level security;

-- Ücretsiz deneme: Instagram hesabı başına harcanan cevap (hesap başka tesise bağlansa da sayaç kalır)
create table if not exists public.ig_free (
  ig_id text primary key,
  n     int not null default 0
);
alter table public.ig_free enable row level security;

create or replace function public._free_used(p_fid uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(max(f.n), 0)::int from public.ig_accounts a join public.ig_free f on f.ig_id = a.ig_id where a.facility_id = p_fid
$$;

create or replace function public._plan_state(p_fid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_f record; v_p jsonb; v_used int; v_quota int; v_paid boolean; v_free_used int; v_reason text := '';
  v_free_total constant int := 100;
begin
  select plan, plan_until, ai_unlimited into v_f from public.facilities where id = p_fid;
  if not found then return jsonb_build_object('ok', false, 'neden', 'tesis_yok'); end if;
  select x into v_p from jsonb_array_elements(public.plans()) x where x->>'id' = v_f.plan;
  v_paid := v_f.ai_unlimited or (v_p is not null and (v_f.plan_until is null or v_f.plan_until >= (now() at time zone 'Europe/Istanbul')::date));
  v_used := coalesce((select n from public.ai_cevap where facility_id = p_fid and ay = public._this_month()), 0);
  v_quota := coalesce((v_p->>'cevap')::int, 0);
  v_free_used := public._free_used(p_fid);
  if v_f.ai_unlimited then
    v_reason := '';
  elsif v_paid then
    if v_used >= v_quota then v_reason := 'kota_doldu'; end if;
  else
    -- ücretsiz deneme
    if v_free_used >= v_free_total then v_reason := case when v_p is not null then 'sure_doldu' else 'ucretsiz_bitti' end; end if;
  end if;
  return jsonb_build_object(
    'ok', v_reason = '', 'neden', v_reason,
    'aktif', v_paid,                          -- ücretli paket (ya da sınırsız) var mı: Bilge buna bakar
    'ucretsiz', not v_paid,                   -- ücretsiz deneme modunda mı
    'ucretsiz_toplam', v_free_total, 'ucretsiz_kullanilan', least(v_free_used, v_free_total),
    'plan', v_f.plan, 'plan_ad', coalesce(v_p->>'ad', ''), 'bitis', v_f.plan_until, 'sinirsiz', v_f.ai_unlimited,
    'kota', v_quota, 'kullanilan', v_used,
    'yorum', v_f.ai_unlimited or coalesce((v_p->>'yorum')::boolean, false));
end $$;

create or replace function public._ai_allowed(p_fid uuid) returns jsonb
language sql stable security definer set search_path = public as $$ select public._plan_state(p_fid) $$;

-- Bot bir cevap gönderdi: aylık sayaç; ücretli paket yoksa Instagram hesabının ücretsiz hakkından düşer
create or replace function public._ai_reply_add(p_fid uuid, p_ig text) returns void
language plpgsql security definer set search_path = public as $$
declare v_paid boolean;
begin
  insert into public.ai_cevap (facility_id, ay, n) values (p_fid, public._this_month(), 1)
  on conflict (facility_id, ay) do update set n = ai_cevap.n + 1;
  v_paid := coalesce((public._plan_state(p_fid)->>'aktif')::boolean, false);
  if not v_paid and coalesce(p_ig, '') not in ('', 'web') then
    insert into public.ig_free (ig_id, n) values (p_ig, 1) on conflict (ig_id) do update set n = ig_free.n + 1;
  end if;
end $$;

-- Uygulamadaki Instagram bağlama: ücretsiz denemede de bağlanabilsin
create or replace function public.ig_connect_start() returns text
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility(); v_n text;
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  delete from public.ig_connect_states where at < now() - interval '1 day';
  v_n := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.ig_connect_states (nonce, facility_id) values (v_n, v_fid);
  return v_n;
end $$;

do $$
declare fn text;
begin
  foreach fn in array array['_plan_state(uuid)', '_ai_allowed(uuid)', '_ai_reply_add(uuid,text)', '_free_used(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', fn);
    execute format('grant execute on function public.%s to service_role', fn);
  end loop;
end $$;

select name, plan, ai_unlimited, (public._plan_state(id))->>'neden' as durum from public.facilities order by created_at;
