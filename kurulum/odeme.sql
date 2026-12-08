-- =====================================================================
--  Bungalov Yönetim · online ödeme (İş Bankası sanal POS) ve sunucuda Airbnb/Booking takvimi
--  Supabase SQL Editor'de çalıştırılır; tekrar çalıştırmak zararsızdır.
--  Ödeme sayfasının tüm mantığı "odeme" Edge Function'ındadır; buradaki fonksiyonlara
--  yalnızca o (service_role) erişir. Misafirin tarayıcısı hiçbirine doğrudan erişemez.
--  Mevcut şemaya uyarlandı (facilities.public_slug / public_booking, _free_on, kayıtlarda 1.0 biçimli sayılar).
-- =====================================================================

-- Online ödeme ayarları tesis başına uygulamadan gelir (records: kind='settings', rec_id='online_odeme').
-- Örnek: {"on": true, "kapora_pct": 30, "min_nights": 1, "policy": "Girişe 7 günden fazla varsa ..."}

-- ---------------------------------------------------------------- talepler: ödeme alanları
alter table public.booking_requests add column if not exists email        text not null default '';
alter table public.booking_requests add column if not exists pay_status   text not null default '';   -- '' | bekliyor | odendi | basarisiz | suresi_doldu
alter table public.booking_requests add column if not exists pay_mode     text not null default '';   -- kapora | tam
alter table public.booking_requests add column if not exists pay_amount   numeric not null default 0;  -- kartla ödenecek tutar
alter table public.booking_requests add column if not exists pay_total    numeric not null default 0;  -- konaklamanın toplamı
alter table public.booking_requests add column if not exists pay_paid     numeric not null default 0;  -- bankanın bildirdiği tahsilat
alter table public.booking_requests add column if not exists pay_oid      text;                       -- banka sipariş no (oid)
alter table public.booking_requests add column if not exists pay_reason   text not null default '';
alter table public.booking_requests add column if not exists pay_expires  timestamptz;
alter table public.booking_requests add column if not exists pay_at       timestamptz;
alter table public.booking_requests add column if not exists bungalows    int[] not null default '{}';  -- ayrılan bungalovlar
create unique index if not exists booking_requests_pay_oid on public.booking_requests (pay_oid) where pay_oid is not null;
-- talep durumları: ödeme sürerken 'odeme', ödeme başarısızsa 'odeme_yok' (uygulama bunları talep olarak göstermez)
alter table public.booking_requests drop constraint if exists booking_requests_status_check;
alter table public.booking_requests add constraint booking_requests_status_check
  check (status = any (array['yeni', 'onaylandi', 'reddedildi', 'odeme', 'odeme_yok']));

-- ---------------------------------------------------------------- sunucunun çektiği dış takvimler
create table if not exists public.ext_blocks (
  facility_id uuid not null references public.facilities(id) on delete cascade,
  bungalow    int  not null,
  url         text not null,
  source      text not null default '',
  uid         text not null,
  check_in    date not null,
  check_out   date not null,
  seen_at     timestamptz not null default now(),
  primary key (facility_id, bungalow, url, uid)
);
create index if not exists ext_blocks_fac on public.ext_blocks (facility_id, check_out);
alter table public.ext_blocks enable row level security;
revoke all on public.ext_blocks from anon, authenticated;

-- Airbnb'nin okuyacağı takvim bağlantısı için tesis başına gizli belirteç
create table if not exists public.ical_tokens (
  facility_id uuid primary key references public.facilities(id) on delete cascade,
  token       text not null unique default encode(extensions.gen_random_bytes(18), 'hex')
);
alter table public.ical_tokens enable row level security;
revoke all on public.ical_tokens from anon, authenticated;

-- ---------------------------------------------------------------- yardımcılar
-- Tesisin kayıtlarından (uygulamanın bulut kopyası) bir türü okur
create or replace function public._rec(p_fid uuid, p_kind text)
returns setof jsonb language sql stable security definer set search_path = public as $$
  select r.data from public.records r
   where r.facility_id = p_fid and r.kind = p_kind and not coalesce(r.deleted, false) and r.data is not null
$$;

-- Bir bungalov bu aralıkta dolu mu? (uygulamadaki rezervasyonlar + Airbnb/Booking + ödemesi süren/alınmış web rezervasyonları)
create or replace function public._busy(p_fid uuid, p_bid int, p_ci date, p_co date, p_skip bigint default null)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public._rec(p_fid, 'reservations') x
     where (x->>'bungalow')::numeric::int = p_bid and coalesce(x->>'status', '') <> 'iptal'
       and (x->>'check_in')::date < p_co and (x->>'check_out')::date > p_ci)
  or exists (
    -- uygulamada bungalov "kapalı" işaretlendiyse (bakım vb.); bitiş günü dahil, boşsa süresiz
    select 1 from public._rec(p_fid, 'bungalows') b
      cross join lateral jsonb_array_elements(case when jsonb_typeof(b->'out') = 'array' then b->'out' else '[]'::jsonb end) o
     where (b->>'id')::numeric::int = p_bid and (o->>'start')::date < p_co
       and (coalesce(o->>'end', '') = '' or (o->>'end')::date >= p_ci))
  or exists (
    select 1 from public.ext_blocks e
     where e.facility_id = p_fid and e.bungalow = p_bid and e.check_in < p_co and e.check_out > p_ci)
  or exists (
    select 1 from public.booking_requests q
     where q.facility_id = p_fid and p_bid = any(q.bungalows) and q.id is distinct from p_skip
       and q.check_in < p_co and q.check_out > p_ci
       and ((q.pay_status = 'bekliyor' and q.pay_expires > now())
            or (q.pay_status in ('odendi', 'aktarildi') and q.status not in ('onaylandi', 'reddedildi'))))
$$;

-- Seçilen aralıkta tamamen boş bungalovlar (fiyat gösterirken yalnızca bunlar hesaba katılır)
create or replace function public._free_list(p_fid uuid, p_ci date, p_co date)
returns int[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg((x->>'id')::numeric::int order by (x->>'id')::numeric::int), '{}')
    from public._rec(p_fid, 'bungalows') x
   where not coalesce(x->>'archived', 'false') = 'true' and not public._busy(p_fid, (x->>'id')::numeric::int, p_ci, p_co)
$$;

-- Herkese açık doluluk (public_availability ve submit_booking_request bunu kullanır): o gece boş bungalov sayısı.
-- Uygulamadaki rezervasyonlar, kapalı dönemler, sunucunun çektiği Airbnb/Booking takvimleri ve
-- ödemesi süren/alınmış online rezervasyonlar düşülür. (Eski _free_on'un yerine geçer; imzası aynı.)
create or replace function public._free_on(p_fid uuid, p_day date)
returns integer language sql stable security definer set search_path = public as $$
  select count(*)::int from public._rec(p_fid, 'bungalows') x
   where coalesce(x->>'archived', 'false') <> 'true'
     and not public._busy(p_fid, (x->>'id')::numeric::int, p_day, p_day + 1)
$$;

-- Instagram asistanının genel bakışı için: gün gün dolu bungalov sayısı
create or replace function public._occupancy(p_fid uuid, p_from date, p_days int)
returns table (d date, busy int) language sql stable security definer set search_path = public as $$
  select g::date,
         (select count(*)::int from public._rec(p_fid, 'bungalows') x where coalesce(x->>'archived', 'false') <> 'true') - public._free_on(p_fid, g::date)
    from generate_series(p_from, p_from + (least(greatest(p_days, 1), 400) - 1), interval '1 day') g
$$;

-- Edge Function'ın fiyat hesabı için tesis verisi
create or replace function public._pay_data(p_slug text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid; v_name text; v_on boolean; v_pay jsonb;
begin
  -- rezervasyon sayfasının tesisi (sayfa kapalıysa da bulunur; "on" alanı sayfanın açık olup olmadığını söyler)
  select f.id, f.name, coalesce(f.public_booking, false) into v_fid, v_name, v_on
    from public.facilities f where f.public_slug = lower(trim(p_slug));
  if v_fid is null then return null; end if;
  select coalesce((select r.data from public.records r where r.facility_id = v_fid and r.kind = 'settings'
                    and r.rec_id = 'online_odeme' and not coalesce(r.deleted, false)), '{}'::jsonb) into v_pay;
  return jsonb_build_object(
    'fid', v_fid, 'name', coalesce(v_name, ''), 'on', v_on,
    'pay', jsonb_build_object('on', coalesce((v_pay->>'on')::boolean, false),
                              'kapora_pct', coalesce((v_pay->>'kapora_pct')::numeric, 30),
                              'min_nights', coalesce((v_pay->>'min_nights')::int, 1),
                              'policy', coalesce(v_pay->>'policy', '')),
    'bungalows', coalesce((select jsonb_agg(x) from public._rec(v_fid, 'bungalows') x), '[]'::jsonb),
    'prices', coalesce((select jsonb_object_agg(r.rec_id, r.data) from public.records r
                         where r.facility_id = v_fid and r.kind = 'prices' and not coalesce(r.deleted, false)
                           and r.rec_id >= to_char(now() - interval '1 day', 'YYYY-MM-DD')), '{}'::jsonb),
    'settings', jsonb_build_object(
        'streak', (select r.data from public.records r where r.facility_id = v_fid and r.kind = 'settings' and r.rec_id = 'streak' and not coalesce(r.deleted, false)),
        'special_price', (select r.data from public.records r where r.facility_id = v_fid and r.kind = 'settings' and r.rec_id = 'special_price' and not coalesce(r.deleted, false))),
    'campaigns', coalesce((select jsonb_agg(x) from public._rec(v_fid, 'campaigns') x), '[]'::jsonb),
    'custom_days', coalesce((select jsonb_agg(x) from public._rec(v_fid, 'custom_days') x), '[]'::jsonb)
  );
end $$;

-- Tarihleri tutar: boş bungalovları seçip "ödeme bekliyor" talebi açar. Aynı anda gelen iki ödeme
-- aynı bungalovu alamasın diye tesis başına kilit alınır.
create or replace function public._pay_hold(p_fid uuid, p_ci date, p_co date, p_units int, p_guests int, p_name text,
  p_phone text, p_email text, p_note text, p_oid text, p_mode text, p_minutes int, p_prefer int[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_pick int[] := '{}'; v_bid int; v_id bigint;
begin
  perform pg_advisory_xact_lock(hashtext('pay_hold:' || p_fid::text));
  -- önce fiyatı gösterilen bungalovlar, sonra diğerleri
  for v_bid in
    select b from unnest(coalesce(p_prefer, '{}')) b
    union all
    select (x->>'id')::numeric::int from public._rec(p_fid, 'bungalows') x
     where not coalesce(x->>'archived', 'false') = 'true' and not ((x->>'id')::numeric::int = any(coalesce(p_prefer, '{}')))
  loop
    exit when coalesce(array_length(v_pick, 1), 0) >= p_units;
    if exists (select 1 from public._rec(p_fid, 'bungalows') x where (x->>'id')::numeric::int = v_bid and not coalesce(x->>'archived', 'false') = 'true')
       and not (v_bid = any(v_pick)) and not public._busy(p_fid, v_bid, p_ci, p_co) then
      v_pick := v_pick || v_bid;
    end if;
  end loop;
  if coalesce(array_length(v_pick, 1), 0) < p_units then return null; end if;
  insert into public.booking_requests (facility_id, check_in, check_out, guests, units, name, phone, note, email,
         pay_status, pay_mode, pay_oid, pay_expires, bungalows, status)
  values (p_fid, p_ci, p_co, p_guests, p_units, p_name, p_phone, p_note, p_email,
         'bekliyor', p_mode, p_oid, now() + make_interval(mins => p_minutes), v_pick, 'odeme')
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'bungalows', to_jsonb(v_pick));
end $$;

create or replace function public._pay_amount(p_oid text, p_amount numeric, p_total numeric)
returns void language sql security definer set search_path = public as $$
  update public.booking_requests set pay_amount = p_amount, pay_total = p_total where pay_oid = p_oid
$$;

-- Banka dönüşü: yalnızca ilk dönüş işlenir. Başarılıysa talep "yeni" olur (uygulama otomatik
-- rezervasyona çevirir) ve telefona bildirim gider.
create or replace function public._pay_done(p_oid text, p_ok boolean, p_paid numeric, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q public.booking_requests;
begin
  select * into q from public.booking_requests where pay_oid = p_oid for update;
  if q.id is null then return null; end if;
  if q.pay_status in ('odendi', 'aktarildi', 'basarisiz') then return jsonb_build_object('dup', true); end if;
  if p_ok then
    update public.booking_requests set pay_status = 'odendi', pay_paid = p_paid, pay_at = now(), status = 'yeni',
           pay_reason = case when abs(p_paid - q.pay_amount) > 0.01 then 'Tahsil edilen tutar beklenenden farklı' else '' end
     where id = q.id;
    insert into public.push_outbox (facility_id, title, body)
    values (q.facility_id, 'Online rezervasyon · ödeme alındı',
            q.name || ' · ' || to_char(q.check_in, 'DD.MM') || '–' || to_char(q.check_out, 'DD.MM') || ' · ' ||
            case when q.pay_mode = 'tam' then 'tamamı' else 'kapora' end || ' ' || replace(to_char(round(p_paid), 'FM999,999,990'), ',', '.') || ' TL');
    perform public._push_kick();
  else
    update public.booking_requests set pay_status = 'basarisiz', pay_reason = left(coalesce(p_reason, ''), 300), status = 'odeme_yok'
     where id = q.id;
  end if;
  return jsonb_build_object('ok', p_ok);
end $$;

create or replace function public._pay_status(p_oid text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('status', case when pay_status = 'bekliyor' and pay_expires < now() then 'suresi_doldu' when pay_status = 'aktarildi' then 'odendi' else pay_status end,
         'ci', check_in, 'co', check_out, 'paid', pay_paid, 'total', pay_total, 'mode', pay_mode)
    from public.booking_requests where pay_oid = p_oid and p_oid <> ''
$$;

-- ---------------------------------------------------------------- Airbnb / Booking takvimleri
create or replace function public._ical_targets()
returns table (fid uuid, bid int, url text) language sql stable security definer set search_path = public as $$
  select r.facility_id, (r.data->>'id')::numeric::int, trim(u)
    from public.records r
    cross join lateral regexp_split_to_table(replace(coalesce(r.data->>'ical', ''), ',', ' '), '\s+') u
   where r.kind = 'bungalows' and not coalesce(r.deleted, false) and not coalesce(r.data->>'archived', 'false') = 'true'
     and trim(u) like 'http%'
     and exists (select 1 from public.records s where s.facility_id = r.facility_id and s.kind = 'settings'
                  and s.rec_id in ('online_odeme', 'instagram_bot') and not coalesce(s.deleted, false)
                  and coalesce(s.data->>'on', 'false') = 'true')
$$;

create or replace function public._ext_set(p_fid uuid, p_bid int, p_url text, p_source text, p_blocks jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.ext_blocks where facility_id = p_fid and bungalow = p_bid and url = p_url;
  insert into public.ext_blocks (facility_id, bungalow, url, source, uid, check_in, check_out)
  select p_fid, p_bid, p_url, p_source, b->>'uid', (b->>'ci')::date, (b->>'co')::date
    from jsonb_array_elements(coalesce(p_blocks, '[]'::jsonb)) b
  on conflict do nothing;
end $$;

-- Airbnb'ye verilecek takvim: siteden (ödemeli) gelen ve uygulamada elle girilen rezervasyonlar.
-- Airbnb'nin kendi rezervasyonları geri gönderilmez.
create or replace function public._ical_export(p_token text, p_bid int)
returns jsonb language sql stable security definer set search_path = public as $$
  with f as (select facility_id from public.ical_tokens where token = p_token)
  select case when not exists (select 1 from f) then null else coalesce((
    select jsonb_agg(jsonb_build_object('uid', u, 'ci', ci, 'co', co)) from (
      select 'r' || (x->>'id') u, x->>'check_in' ci, x->>'check_out' co
        from f, public._rec(f.facility_id, 'reservations') x
       where (x->>'bungalow')::numeric::int = p_bid and coalesce(x->>'status', '') <> 'iptal'
         and coalesce(x->>'source', '') <> 'airbnb' and (x->>'check_out')::date >= current_date
      union all
      select 'w' || q.id, q.check_in::text, q.check_out::text
        from f join public.booking_requests q on q.facility_id = f.facility_id
       where p_bid = any(q.bungalows) and q.check_out >= current_date
         and ((q.pay_status = 'bekliyor' and q.pay_expires > now()) or (q.pay_status in ('odendi', 'aktarildi') and q.status not in ('reddedildi')))
    ) t), '[]'::jsonb) end
$$;

-- Uygulama ödenmiş online rezervasyonu aktarmadan önce "sahiplenir": birden çok cihaz açıksa yalnızca biri aktarır
create or replace function public.claim_paid_request(p_id bigint) returns boolean
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.booking_requests set pay_status = 'aktarildi'
   where id = p_id and facility_id = public.my_facility() and pay_status = 'odendi' and status = 'yeni';
  get diagnostics n = row_count;
  return n > 0;
end $$;
grant execute on function public.claim_paid_request(bigint) to authenticated;

-- Uygulama ayarlarında gösterilecek takvim bağlantısı
create or replace function public.my_ical_token() returns text
language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility(); v_tok text;
begin
  if v_fid is null then return null; end if;
  insert into public.ical_tokens (facility_id) values (v_fid) on conflict (facility_id) do nothing;
  select token into v_tok from public.ical_tokens where facility_id = v_fid;
  return v_tok;
end $$;
grant execute on function public.my_ical_token() to authenticated;

-- Uygulamanın talep listesi: ödeme alanları da gelir (uygulama ödenmiş talepleri otomatik rezervasyona çevirir)
create or replace function public.list_booking_requests(p_all boolean)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil ya da kapatılmış'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', id, 'check_in', check_in, 'check_out', check_out, 'guests', guests, 'units', units, 'name', name,
      'phone', phone, 'note', note, 'status', status, 'created_at', created_at, 'handled_at', handled_at,
      'reservation_ids', reservation_ids, 'email', email, 'pay_status', pay_status, 'pay_mode', pay_mode,
      'pay_amount', pay_amount, 'pay_total', pay_total, 'pay_paid', pay_paid, 'pay_oid', pay_oid,
      'pay_reason', pay_reason, 'pay_at', pay_at, 'bungalows', to_jsonb(bungalows)) order by created_at desc)
    from public.booking_requests
   where facility_id = v_fid and (status = 'yeni' or (p_all and created_at > now() - interval '60 days'))), '[]'::jsonb);
end $$;

-- Zamanlanmış görevlerin gizli anahtarı veritabanında (Vault) üretilir; Edge Function'lar buradan doğrular
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'odeme_cron_secret') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(24), 'hex'), 'odeme_cron_secret');
  end if;
end $$;
create or replace function public._cron_ok(p_secret text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(p_secret, '') <> '' and exists (select 1 from vault.decrypted_secrets where name = 'odeme_cron_secret' and decrypted_secret = p_secret)
$$;

-- yalnızca sunucu (Edge Function) çağırabilir
do $$
declare fn text;
begin
  foreach fn in array array['_rec(uuid,text)', '_busy(uuid,int,date,date,bigint)', '_pay_data(text)',
    '_pay_hold(uuid,date,date,int,int,text,text,text,text,text,text,int,int[])', '_pay_amount(text,numeric,numeric)',
    '_pay_done(text,boolean,numeric,text)', '_pay_status(text)', '_ical_targets()', '_ext_set(uuid,int,text,text,jsonb)',
    '_ical_export(text,int)', '_free_list(uuid,date,date)', '_occupancy(uuid,date,int)', '_cron_ok(text)']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', fn);
    execute format('grant execute on function public.%s to service_role', fn);
  end loop;
end $$;

-- Dış takvimler 10 dakikada bir (gizli anahtar Vault'ta: odeme_cron_secret)
select cron.unschedule('odeme-ical') where exists (select 1 from cron.job where jobname = 'odeme-ical');
select cron.schedule('odeme-ical', '*/10 * * * *', $c$
  select net.http_post(
    url := 'https://sbqjblbiwivytybtlxdi.supabase.co/functions/v1/odeme',
    headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', 'sb_publishable_YeZQ1VWS7RrQMxW5Ubrykg_7q_k0N9A'),
    body := jsonb_build_object('action', 'ical',
      'secret', (select decrypted_secret from vault.decrypted_secrets where name = 'odeme_cron_secret')),
    timeout_milliseconds := 60000)
$c$);
