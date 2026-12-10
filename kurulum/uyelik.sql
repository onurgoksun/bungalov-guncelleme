-- Açık üyelik: e-postasını doğrulamış kullanıcı kendi işletmesini açar (davet kodu gerekmez).
alter table public.facilities add column if not exists kind text not null default 'bungalov';

create or replace function public.create_facility_open(p_name text, p_username text, p_display text, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_fid uuid; v_email text; v_ok timestamptz;
begin
  if v_uid is null then raise exception 'Giriş yapılmamış'; end if;
  select email, email_confirmed_at into v_email, v_ok from auth.users where id = v_uid;
  if v_ok is null then raise exception 'E-posta adresiniz henüz doğrulanmadı'; end if;
  if exists (select 1 from public.members where user_id = v_uid) then raise exception 'Bu hesap zaten bir işletmeye bağlı'; end if;
  if coalesce(p_kind, '') not in ('bungalov') then raise exception 'Bu işletme türü henüz açılmadı'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'İşletme adı gerekli'; end if;
  if lower(trim(p_username)) !~ '^[a-z0-9._-]{3,30}$' then raise exception 'Kullanıcı adı 3-30 karakter olmalı (harf, rakam, nokta, tire)'; end if;
  if not public.username_free(p_username) then raise exception 'Bu kullanıcı adı alınmış'; end if;
  insert into public.facilities (name, kind, paid_until) values (trim(p_name), p_kind, (now() + interval '14 days')::date) returning id into v_fid;
  insert into public.members (user_id, facility_id, username, email, display_name, role)
  values (v_uid, v_fid, lower(trim(p_username)), v_email, coalesce(trim(p_display), ''), 'admin');
  return public.my_membership();
end $$;

revoke all on function public.create_facility_open(text, text, text, text) from public, anon;
grant execute on function public.create_facility_open(text, text, text, text) to authenticated;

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
        'special_price', (select r.data from public.records r where r.facility_id = v_fid and r.kind = 'settings' and r.rec_id = 'special_price' and not coalesce(r.deleted, false)),
        'weekend_days', (select r.data from public.records r where r.facility_id = v_fid and r.kind = 'settings' and r.rec_id = 'weekend_days' and not coalesce(r.deleted, false))),
    'campaigns', coalesce((select jsonb_agg(x) from public._rec(v_fid, 'campaigns') x), '[]'::jsonb),
    'custom_days', coalesce((select jsonb_agg(x) from public._rec(v_fid, 'custom_days') x), '[]'::jsonb)
  );
end $$;
select count(*) as tesis from public.facilities;
