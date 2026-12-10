-- =====================================================================
--  Bungalov Yönetim · Instagram asistanı (DM'lere yapay zekâ ile anında cevap)
--  Supabase SQL Editor'de çalıştırılır; tekrar çalıştırmak zararsızdır.
--  Önce odeme.sql çalışmış olmalı (_rec, _free_list, _occupancy, _pay_data onu kullanır).
--  Tüm mantık "instagram" Edge Function'ındadır; buradaki tablo ve fonksiyonlara yalnızca o
--  (service_role) erişir. Uygulama, botun ayarını records → settings → 'instagram_bot' ile verir:
--    {"on": true, "bilgi": "…tesis bilgileri ve sık sorulanlar…", "whatsapp": "905327222545", "durdur_saat": 12}
-- =====================================================================

-- Bağlı Instagram hesapları (bir hesap = bir tesis). Erişim anahtarı burada yenilenerek saklanır.
create table if not exists public.ig_accounts (
  ig_id       text primary key,                 -- Instagram profesyonel hesap numarası (webhook'taki entry.id)
  facility_id uuid not null,
  slug        text not null default '',         -- rezervasyon sayfasının tesis kısa adı
  username    text not null default '',
  token       text not null default '',
  token_at    timestamptz,                      -- son yenileme
  env_sig     text not null default '',         -- Secrets'taki anahtar değişince yenisine geçmek için
  created_at  timestamptz not null default now()
);
alter table public.ig_accounts add column if not exists mode      text not null default 'ig';  -- ig | fb (Unified login)
alter table public.ig_accounts add column if not exists alert_day date;

-- Sisteme bağlanmasına izin verilen Instagram hesapları (Meta girişiyle bağlanırken kontrol edilir)
create table if not exists public.ig_allowed (
  ig_id       text primary key,
  facility_id uuid not null,
  slug        text not null default ''
);
alter table public.ig_allowed enable row level security;

-- Geçmiş konuşmalar (yalnızca bilgi kutusunu doldurmak için; 7 gün sonra silinir, kullanıcı adı yok)
create table if not exists public.ig_history (
  conv_id    text primary key,
  updated    timestamptz,
  msgs       jsonb not null default '[]',
  fetched_at timestamptz not null default now()
);
alter table public.ig_history enable row level security;

-- Her müşteriyle konuşma
create table if not exists public.ig_threads (
  ig_id        text not null,
  user_id      text not null,                   -- müşterinin Instagram kimliği (IGSID)
  facility_id  uuid not null,
  username     text not null default '',
  paused_until timestamptz,                     -- işletme sahibi elle yazınca / devredilince bot susar
  lock_until   timestamptz,                     -- aynı anda iki cevap yazılmasın
  replies_day  date,
  replies_n    int not null default 0,          -- günlük bot cevabı (kötüye kullanıma karşı sınır)
  lead_day     date,                            -- "ciddi müşteri" bildirimi günde bir kez
  handed       boolean not null default false,
  last_at      timestamptz not null default now(),
  primary key (ig_id, user_id)
);

create table if not exists public.ig_messages (
  id       bigint generated always as identity primary key,
  ig_id    text not null,
  user_id  text not null,
  mid      text,
  role     text not null check (role in ('musteri', 'bot', 'insan')),
  text     text not null default '',
  at       timestamptz not null default now()
);
alter table public.ig_messages add column if not exists sys boolean not null default false;  -- sistem mesajı (ör. /reset onayı): sohbete sayılmaz
create unique index if not exists ig_messages_mid on public.ig_messages (mid) where mid is not null;
create index if not exists ig_messages_thread on public.ig_messages (ig_id, user_id, id desc);

alter table public.ig_threads add column if not exists name text not null default '';  -- Instagram profil adı (hitap için)
-- "Sizi bekleyenler": bot bir soruyu işletmeye ilettiğinde işaretlenir, uygulamadan "Hallettim" denince kalkar
alter table public.ig_threads add column if not exists waiting   boolean not null default false;
alter table public.ig_threads add column if not exists wait_note text not null default '';
alter table public.ig_threads add column if not exists wait_at   timestamptz;
alter table public.ig_accounts enable row level security;
alter table public.ig_threads  enable row level security;
alter table public.ig_messages enable row level security;
-- (politika yok: misafirler ve uygulama bu tablolara doğrudan erişemez; yalnızca sunucu)

-- Botun ayarı (uygulamadan)
create or replace function public._ig_cfg(p_fid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select r.data from public.records r where r.facility_id = p_fid and r.kind = 'settings'
                    and r.rec_id = 'instagram_bot' and not coalesce(r.deleted, false)), '{}'::jsonb)
$$;

-- Gelen müşteri mesajını kaydeder. Meta aynı mesajı birden çok gönderebilir: ikincisi yok sayılır.
create or replace function public._ig_incoming(p_ig text, p_user text, p_fid uuid, p_mid text, p_text text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_new_thread boolean := false;
begin
  insert into public.ig_threads (ig_id, user_id, facility_id) values (p_ig, p_user, p_fid)
  on conflict (ig_id, user_id) do update set last_at = now()
  returning (xmax = 0) into v_new_thread;
  insert into public.ig_messages (ig_id, user_id, mid, role, text)
  values (p_ig, p_user, nullif(p_mid, ''), 'musteri', left(coalesce(p_text, ''), 4000))
  on conflict (mid) where mid is not null do nothing
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'dup', v_id is null, 'new_thread', v_new_thread);
end $$;

create or replace function public._ig_set_username(p_ig text, p_user text, p_name text)
returns void language sql security definer set search_path = public as $$
  update public.ig_threads set username = left(coalesce(p_name, ''), 60) where ig_id = p_ig and user_id = p_user
$$;

-- Cevap yazma sırasını alır. Müşteri art arda yazdıysa yalnızca son mesajı işleyen çağrı devam eder.
create or replace function public._ig_claim(p_ig text, p_user text, p_after bigint, p_max int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare t public.ig_threads; v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  select * into t from public.ig_threads where ig_id = p_ig and user_id = p_user for update;
  if t.ig_id is null then return jsonb_build_object('skip', 'yok'); end if;
  if exists (select 1 from public.ig_messages m where m.ig_id = p_ig and m.user_id = p_user and m.role = 'musteri' and m.id > p_after) then
    return jsonb_build_object('skip', 'yeni_mesaj');
  end if;
  if t.paused_until is not null and t.paused_until > now() then return jsonb_build_object('skip', 'susturuldu'); end if;
  if t.lock_until is not null and t.lock_until > now() then return jsonb_build_object('skip', 'mesgul'); end if;
  if t.replies_day is distinct from v_today then t.replies_n := 0; end if;
  if t.replies_n >= p_max then return jsonb_build_object('skip', 'sinir'); end if;
  update public.ig_threads set lock_until = now() + interval '90 seconds', replies_day = v_today, replies_n = t.replies_n
   where ig_id = p_ig and user_id = p_user;
  return jsonb_build_object(
    'ok', true, 'username', t.username, 'name', t.name, 'handed', t.handed,
    'first', not exists (select 1 from public.ig_messages m where m.ig_id = p_ig and m.user_id = p_user and m.role = 'bot' and not m.sys),
    'history', coalesce((select jsonb_agg(jsonb_build_object('role', h.role, 'text', h.text, 'at', h.at) order by h.id)
                           from (select * from public.ig_messages m where m.ig_id = p_ig and m.user_id = p_user and not m.sys
                                  order by m.id desc limit 30) h), '[]'::jsonb));
end $$;

create or replace function public._ig_set_profile(p_ig text, p_user text, p_username text, p_name text)
returns void language sql security definer set search_path = public as $$
  update public.ig_threads set username = case when coalesce(p_username, '') <> '' then left(p_username, 60) else username end,
         name = case when coalesce(p_name, '') <> '' then left(p_name, 80) else name end
   where ig_id = p_ig and user_id = p_user
$$;

create or replace function public._ig_thread(p_ig text, p_user text)
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(t) - 'facility_id' from public.ig_threads t where t.ig_id = p_ig and t.user_id = p_user
$$;

-- Test hesapları için: konuşmayı tamamen sıfırlar (bot "hiç konuşmamışız" gibi davranır)
create or replace function public._ig_reset(p_ig text, p_user text)
returns void language sql security definer set search_path = public as $$
  delete from public.ig_messages where ig_id = p_ig and user_id = p_user;
  update public.ig_threads set paused_until = null, handed = false, lock_until = null, replies_n = 0, lead_day = null, waiting = false, wait_note = ''
   where ig_id = p_ig and user_id = p_user;
$$;

create or replace function public._ig_sent_sys(p_ig text, p_user text, p_mid text, p_text text)
returns void language sql security definer set search_path = public as $$
  insert into public.ig_messages (ig_id, user_id, mid, role, text, sys) values (p_ig, p_user, nullif(p_mid, ''), 'bot', left(p_text, 4000), true)
  on conflict (mid) where mid is not null do nothing;
$$;

-- Gönderilen bot cevabını kaydeder (mid, işletmenin kendi elle yazdıklarından ayırt etmek için gerekir)
create or replace function public._ig_sent(p_ig text, p_user text, p_mid text, p_text text)
returns void language sql security definer set search_path = public as $$
  insert into public.ig_messages (ig_id, user_id, mid, role, text) values (p_ig, p_user, nullif(p_mid, ''), 'bot', left(p_text, 4000))
  on conflict (mid) where mid is not null do nothing;
  update public.ig_threads set replies_n = replies_n + 1, last_at = now() where ig_id = p_ig and user_id = p_user;
$$;

create or replace function public._ig_release(p_ig text, p_user text)
returns void language sql security definer set search_path = public as $$
  update public.ig_threads set lock_until = null where ig_id = p_ig and user_id = p_user
$$;

-- Hesaptan giden bir mesaj (echo) bize ait değilse işletme sahibi elle yazmıştır: bot o konuşmada susar.
create or replace function public._ig_mine(p_mid text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ig_messages where mid = p_mid and role = 'bot')
$$;
-- Meta'nın yeni sisteminde gönderim cevabındaki numara ile echo numarası farklı olabiliyor:
-- aynı konuşmada son 3 dakikada aynı metni bot gönderdiyse echo bizimdir.
create or replace function public._ig_mine2(p_ig text, p_user text, p_mid text, p_text text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ig_messages where mid = p_mid and role = 'bot')
      or exists (select 1 from public.ig_messages m where m.ig_id = p_ig and m.user_id = p_user and m.role = 'bot'
                  and m.at > now() - interval '3 minutes' and btrim(m.text) = btrim(coalesce(p_text, '')))
$$;

create or replace function public._ig_human(p_ig text, p_user text, p_fid uuid, p_mid text, p_text text, p_hours int)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.ig_threads (ig_id, user_id, facility_id) values (p_ig, p_user, p_fid)
  on conflict (ig_id, user_id) do nothing;
  insert into public.ig_messages (ig_id, user_id, mid, role, text) values (p_ig, p_user, nullif(p_mid, ''), 'insan', left(coalesce(p_text, ''), 4000))
  on conflict (mid) where mid is not null do nothing;
  update public.ig_threads set paused_until = now() + make_interval(hours => greatest(1, least(coalesce(p_hours, 12), 720))), last_at = now(),
         waiting = false
   where ig_id = p_ig and user_id = p_user;
end $$;

-- Bot konuşmayı işletme sahibine devreder (susar) ya da yalnızca bir soruyu iletir; telefona bildirim gider
create or replace function public._ig_handoff(p_ig text, p_user text, p_hours int, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare t public.ig_threads;
begin
  -- p_hours = 0: yalnızca bildirim (bot konuşmaya devam eder, ör. bilmediği bir soru işletmeye iletildi)
  update public.ig_threads
     set paused_until = case when coalesce(p_hours, 0) > 0 then now() + make_interval(hours => least(p_hours, 720)) else paused_until end,
         handed = handed or coalesce(p_hours, 0) > 0,
         waiting = true, wait_note = left(coalesce(p_body, ''), 300), wait_at = now()
   where ig_id = p_ig and user_id = p_user returning * into t;
  if t.ig_id is null then return; end if;
  insert into public.push_outbox (facility_id, title, body)
  values (t.facility_id, case when t.ig_id = 'web' then 'Web sitesi · sizi bekleyen müşteri' else 'Instagram · sizi bekleyen müşteri' end, left((case when t.username <> '' then '@' || t.username || ' · ' else '' end) || coalesce(p_body, ''), 300));
  perform public._push_kick();
end $$;

-- Müsait tarih ve fiyatını öğrenip rezervasyon bağlantısı alan müşteri: günde bir kez bildirim
create or replace function public._ig_lead(p_ig text, p_user text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare t public.ig_threads; v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  update public.ig_threads set lead_day = v_today
   where ig_id = p_ig and user_id = p_user and lead_day is distinct from v_today returning * into t;
  if t.ig_id is null then return; end if;
  insert into public.push_outbox (facility_id, title, body)
  values (t.facility_id, case when t.ig_id = 'web' then 'Web sitesi · rezervasyon ilgisi' else 'Instagram · rezervasyon ilgisi' end, left((case when t.username <> '' then '@' || t.username || ' · ' else '' end) || coalesce(p_body, ''), 300));
  perform public._push_kick();
end $$;

-- Hesap kaydı ve anahtar yenileme (sunucu kendisi yapar)
create or replace function public._ig_account(p_ig text)
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(a) from public.ig_accounts a where a.ig_id = p_ig
$$;

create or replace function public._ig_account_any()
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(a) from public.ig_accounts a order by a.created_at limit 1
$$;

drop function if exists public._ig_account_set(text, uuid, text, text, text, text, boolean);
create or replace function public._ig_account_set(p_ig text, p_fid uuid, p_slug text, p_username text, p_token text, p_env_sig text, p_refreshed boolean, p_mode text default 'ig')
returns void language sql security definer set search_path = public as $$
  insert into public.ig_accounts (ig_id, facility_id, slug, username, token, env_sig, token_at, mode)
  values (p_ig, p_fid, coalesce(p_slug, ''), coalesce(p_username, ''), p_token, coalesce(p_env_sig, ''), case when p_refreshed then now() end,
          case when p_mode = 'fb' then 'fb' else 'ig' end)
  on conflict (ig_id) do update set facility_id = excluded.facility_id, slug = excluded.slug,
    username = case when excluded.username <> '' then excluded.username else ig_accounts.username end,
    token = excluded.token, env_sig = excluded.env_sig, mode = excluded.mode,
    token_at = case when p_refreshed then now() else ig_accounts.token_at end
$$;

-- Bağlantı koptuysa işletme sahibine günde bir kez bildirim
create or replace function public._ig_alert(p_ig text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare a public.ig_accounts; v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  update public.ig_accounts set alert_day = v_today where ig_id = p_ig and alert_day is distinct from v_today returning * into a;
  if a.ig_id is null then return; end if;
  insert into public.push_outbox (facility_id, title, body) values (a.facility_id, 'Instagram asistanı', left(coalesce(p_body, ''), 300));
  perform public._push_kick();
end $$;

create or replace function public._ig_hist_put(p_conv text, p_updated timestamptz, p_msgs jsonb)
returns void language sql security definer set search_path = public as $$
  insert into public.ig_history (conv_id, updated, msgs) values (p_conv, p_updated, coalesce(p_msgs, '[]'))
  on conflict (conv_id) do update set updated = excluded.updated, msgs = excluded.msgs, fetched_at = now()
$$;

create or replace function public._ig_allowed(p_ig text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('facility_id', facility_id, 'slug', slug) from public.ig_allowed where ig_id = p_ig
$$;

-- 90 günden eski mesajlar silinir (kişisel veriyi gereğinden uzun tutmamak için)
create or replace function public._ig_cleanup()
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.ig_messages where at < now() - interval '90 days';
  get diagnostics n = row_count;
  delete from public.ig_threads t where t.last_at < now() - interval '90 days';
  delete from public.ig_history where fetched_at < now() - interval '7 days';
  return n;
end $$;

do $$
declare fn text;
begin
  foreach fn in array array['_ig_cfg(uuid)', '_ig_incoming(text,text,uuid,text,text)', '_ig_set_username(text,text,text)',
    '_ig_claim(text,text,bigint,int)', '_ig_sent(text,text,text,text)', '_ig_release(text,text)', '_ig_mine(text)', '_ig_mine2(text,text,text,text)', '_ig_set_profile(text,text,text,text)', '_ig_thread(text,text)', '_ig_reset(text,text)', '_ig_sent_sys(text,text,text,text)',
    '_ig_human(text,text,uuid,text,text,int)', '_ig_handoff(text,text,int,text)', '_ig_lead(text,text,text)',
    '_ig_account(text)', '_ig_account_any()', '_ig_account_set(text,uuid,text,text,text,text,boolean,text)', '_ig_alert(text,text)', '_ig_allowed(text)', '_ig_hist_put(text,timestamptz,jsonb)', '_ig_cleanup()']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', fn);
    execute format('grant execute on function public.%s to service_role', fn);
  end loop;
end $$;

-- Günlük bakım: Instagram anahtarını yeniler (60 günlük anahtarın süresi dolmasın), eski mesajları siler
select cron.unschedule('instagram-bakim') where exists (select 1 from cron.job where jobname = 'instagram-bakim');
select cron.schedule('instagram-bakim', '17 4 * * *', $c$
  select net.http_post(
    url := 'https://sbqjblbiwivytybtlxdi.supabase.co/functions/v1/instagram',
    headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', 'sb_publishable_YeZQ1VWS7RrQMxW5Ubrykg_7q_k0N9A'),
    body := jsonb_build_object('action', 'bakim',
      'secret', (select decrypted_secret from vault.decrypted_secrets where name = 'odeme_cron_secret')),
    timeout_milliseconds := 60000)
$c$);


-- =====================================================================
--  Gönderilere gelen yorumlar: bot kısa bir cevap yazar, soru soranlara DM atar
-- =====================================================================
create table if not exists public.ig_comments (
  comment_id text primary key,
  ig_id      text not null,
  user_id    text not null default '',
  username   text not null default '',
  media_id   text not null default '',
  text       text not null default '',
  tur        text not null default '',
  cevap      text not null default '',
  dm         text not null default '',
  at         timestamptz not null default now()
);
alter table public.ig_comments enable row level security;
create index if not exists ig_comments_at on public.ig_comments (ig_id, at desc);

-- Yeni bir yorumsa true döner (aynı yorum ikinci kez işlenmez); günlük sınır aşıldıysa false
create or replace function public._ig_comment_new(p_id text, p_ig text, p_user text, p_username text, p_media text, p_text text, p_max int)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.ig_comments where at < now() - interval '30 days';
  if (select count(*) from public.ig_comments where ig_id = p_ig and at > now() - interval '1 day' and tur <> '') >= coalesce(p_max, 150) then
    return false;
  end if;
  insert into public.ig_comments (comment_id, ig_id, user_id, username, media_id, text)
  values (p_id, p_ig, coalesce(p_user, ''), coalesce(p_username, ''), coalesce(p_media, ''), left(coalesce(p_text, ''), 2000))
  on conflict (comment_id) do nothing;
  get diagnostics n = row_count;
  return n > 0;
end $$;

create or replace function public._ig_comment_done(p_id text, p_tur text, p_cevap text, p_dm text)
returns void language sql security definer set search_path = public as $$
  update public.ig_comments set tur = coalesce(p_tur, ''), cevap = left(coalesce(p_cevap, ''), 2000), dm = left(coalesce(p_dm, ''), 4000) where comment_id = p_id;
$$;

-- Yorumu yazana DM gönderildi: konuşma açılır, yorum ve DM kayda geçer (müşteri DM'den yazınca bot bağlamı bilir)
create or replace function public._ig_comment_dm(p_ig text, p_user text, p_fid uuid, p_username text, p_comment text, p_mid text, p_text text)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.ig_threads (ig_id, user_id, facility_id, username) values (p_ig, p_user, p_fid, coalesce(p_username, ''))
  on conflict (ig_id, user_id) do update set username = coalesce(nullif(excluded.username, ''), public.ig_threads.username);
  insert into public.ig_messages (ig_id, user_id, role, text) values (p_ig, p_user, 'musteri', '[gönderimize yorum yazdı] ' || left(coalesce(p_comment, ''), 2000));
  insert into public.ig_messages (ig_id, user_id, mid, role, text) values (p_ig, p_user, nullif(p_mid, ''), 'bot', left(coalesce(p_text, ''), 4000))
  on conflict (mid) where mid is not null do nothing;
  update public.ig_threads set last_at = now(), replies_n = replies_n + 1 where ig_id = p_ig and user_id = p_user;
end $$;

-- Olumsuz / şikâyet yorumu: cevap yazılmaz, işletme sahibine bildirim gider
create or replace function public._ig_comment_alert(p_ig text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare v_fid uuid;
begin
  select facility_id into v_fid from public.ig_accounts where ig_id = p_ig;
  if v_fid is null then return; end if;
  insert into public.push_outbox (facility_id, title, body) values (v_fid, 'Instagram · yoruma bakın', left(coalesce(p_body, ''), 300));
  perform public._push_kick();
end $$;

do $$
declare fn text;
begin
  foreach fn in array array['_ig_comment_new(text,text,text,text,text,text,int)', '_ig_comment_done(text,text,text,text)',
    '_ig_comment_dm(text,text,uuid,text,text,text,text)', '_ig_comment_alert(text,text)']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', fn);
    execute format('grant execute on function public.%s to service_role', fn);
  end loop;
end $$;

-- =====================================================================
--  Uygulamadaki "Asistan" sekmesi (giriş yapmış tesis üyeleri; yalnızca kendi tesisinin konuşmaları)
-- =====================================================================
create or replace function public.ig_panel()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid := public.my_facility(); v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  return jsonb_build_object(
    'bagli', exists (select 1 from public.ig_accounts where facility_id = v_fid),
    'hesap', coalesce((select username from public.ig_accounts where facility_id = v_fid order by created_at limit 1), ''),
    'bugun_musteri', (select count(*) from public.ig_messages m join public.ig_threads t using (ig_id, user_id)
                       where t.facility_id = v_fid and m.role = 'musteri' and (m.at at time zone 'Europe/Istanbul')::date = v_today),
    'bugun_bot', (select count(*) from public.ig_messages m join public.ig_threads t using (ig_id, user_id)
                   where t.facility_id = v_fid and m.role = 'bot' and not m.sys and (m.at at time zone 'Europe/Istanbul')::date = v_today),
    'konusmalar', coalesce((select jsonb_agg(x order by (x->>'bekliyor')::boolean desc, x->>'son' desc) from (
        select jsonb_build_object(
          'id', t.user_id, 'kullanici', t.username, 'isim', t.name, 'son', t.last_at,
          'kanal', case when t.ig_id = 'web' then 'web' else 'instagram' end,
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

create or replace function public.ig_thread_msgs(p_user text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('kim', role, 'metin', text, 'zaman', at) order by id) from (
      select m.id, m.role, m.text, m.at from public.ig_messages m join public.ig_threads t using (ig_id, user_id)
       where t.facility_id = v_fid and t.user_id = p_user and not m.sys
       order by m.id desc limit 80) q), '[]'::jsonb);
end $$;

-- p_action: 'tamam' (bekleyenlerden çıkar) · 'sustur' (bu kişiye 24 saat cevap verme) · 'ac' (bu kişiye yeniden cevap ver)
create or replace function public.ig_thread_set(p_user text, p_action text)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility(); n int;
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  update public.ig_threads set
      waiting      = case when p_action in ('tamam', 'sustur') then false else waiting end,
      paused_until = case p_action when 'sustur' then now() + interval '24 hours' when 'ac' then null else paused_until end,
      handed       = case when p_action = 'ac' then false else handed end
   where facility_id = v_fid and user_id = p_user;
  get diagnostics n = row_count;
  return n > 0;
end $$;

revoke all on function public.ig_panel() from public, anon;
revoke all on function public.ig_thread_msgs(text) from public, anon;
revoke all on function public.ig_thread_set(text, text) from public, anon;
grant execute on function public.ig_panel() to authenticated;
grant execute on function public.ig_thread_msgs(text) to authenticated;
grant execute on function public.ig_thread_set(text, text) to authenticated;

-- ====================================================================
-- Web sitesi canlı sohbet (labellabungalov.com): aynı bot, ig_id = 'web', user_id = 'web_<oturum>'
-- ====================================================================
create table if not exists public.web_hits (
  ip      text not null,
  user_id text not null,
  at      timestamptz not null default now()
);
create index if not exists web_hits_at on public.web_hits (at);
alter table public.web_hits enable row level security;

-- Kötüye kullanıma karşı sınır: IP başına saatte 40, oturum başına dakikada 8, tüm site günde 800 mesaj
create or replace function public._web_hit(p_ip text, p_user text)
returns text language plpgsql security definer set search_path = public as $$
begin
  delete from public.web_hits where at < now() - interval '1 day';
  if (select count(*) from public.web_hits where user_id = p_user and at > now() - interval '1 minute') >= 8 then return 'hizli'; end if;
  if (select count(*) from public.web_hits where ip = p_ip and at > now() - interval '1 hour') >= 40 then return 'ip'; end if;
  if (select count(*) from public.web_hits) >= 800 then return 'gunluk'; end if;
  insert into public.web_hits (ip, user_id) values (left(coalesce(p_ip, ''), 64), p_user);
  return 'ok';
end $$;

create or replace function public._web_msgs(p_user text, p_after bigint)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'kim', q.role, 'metin', q.text, 'zaman', q.at) order by q.id), '[]'::jsonb)
    from (select m.id, m.role, m.text, m.at from public.ig_messages m
           where m.ig_id = 'web' and m.user_id = p_user and not m.sys and m.id > coalesce(p_after, 0)
           order by m.id desc limit 60) q
$$;

-- Bot susturulmuşken (işletme sahibi devraldı) ya da kapalıyken gelen web mesajı: en fazla 10 dakikada bir bildirim
create or replace function public._web_notify(p_user text, p_text text)
returns void language plpgsql security definer set search_path = public as $$
declare v_fid uuid;
begin
  update public.ig_threads
     set waiting = true, wait_note = left('Web sitesinden yeni mesaj: ' || coalesce(p_text, ''), 300), wait_at = now()
   where ig_id = 'web' and user_id = p_user and (not waiting or wait_at is null or wait_at < now() - interval '10 minutes')
  returning facility_id into v_fid;
  if v_fid is null then return; end if;
  insert into public.push_outbox (facility_id, title, body) values (v_fid, 'Web sitesi · yeni mesaj', left(coalesce(p_text, ''), 200));
  perform public._push_kick();
end $$;

-- Uygulamadan web ziyaretçisine cevap: mesaj sohbet penceresinde görünür, bot 12 saat susar
create or replace function public.ig_web_reply(p_user text, p_text text)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_fid uuid := public.my_facility();
begin
  if v_fid is null then raise exception 'Hesap bir tesise bağlı değil'; end if;
  if coalesce(trim(p_text), '') = '' then return false; end if;
  if not exists (select 1 from public.ig_threads where ig_id = 'web' and user_id = p_user and facility_id = v_fid) then return false; end if;
  insert into public.ig_messages (ig_id, user_id, role, text) values ('web', p_user, 'insan', left(trim(p_text), 2000));
  update public.ig_threads set paused_until = now() + interval '12 hours', handed = true, waiting = false, last_at = now()
   where ig_id = 'web' and user_id = p_user;
  return true;
end $$;

do $$
declare fn text;
begin
  foreach fn in array array['_web_hit(text,text)', '_web_msgs(text,bigint)', '_web_notify(text,text)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', fn);
    execute format('grant execute on function public.%s to service_role', fn);
  end loop;
end $$;
revoke all on function public.ig_web_reply(text, text) from public, anon;
grant execute on function public.ig_web_reply(text, text) to authenticated;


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

-- ====================================================================
-- Tek kullanımlık dosya yükleme anahtarı (tesis fotoğrafı / belge fotoğrafını ig-foto deposuna koymak için)
-- ====================================================================
create table if not exists public.upload_tokens (
  token text primary key,
  at    timestamptz not null default now()
);
alter table public.upload_tokens enable row level security;
create or replace function public._upload_token_use(p_token text)
returns boolean language plpgsql security definer set search_path = public as $$
declare ok boolean;
begin
  delete from public.upload_tokens where at < now() - interval '1 hour';
  delete from public.upload_tokens where token = p_token returning true into ok;
  return coalesce(ok, false);
end $$;
revoke execute on function public._upload_token_use(text) from public, anon, authenticated;
grant execute on function public._upload_token_use(text) to service_role;
