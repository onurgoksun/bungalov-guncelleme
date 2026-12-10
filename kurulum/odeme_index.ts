import { createClient } from "npm:@supabase/supabase-js@2";

// ---- fiyat.js (uygulamadaki fiyat hesabının aynısı)
// deno-lint-ignore-file
// Bungalov Yönetim fiyat hesabı — uygulamadaki (scripts/db.gd, scripts/util.gd) hesabın birebir aynısı.
// Hem rezervasyon sayfasında (gösterim) hem sunucuda (ödeme tutarının asıl hesabı) kullanılır.
// Uygulamada fiyat hesabı değişirse burası da güncellenmelidir.

const FIYATLI_KATEGORI = { resmi: true, dini: true, arefe: true, sezon: true, ozel: true, kandil: false, farkindalik: false, kendi: true };
const SABIT_GUNLER = [["01-01", "Yılbaşı", "resmi"], ["01-10", "Çalışan Gazeteciler Günü", "farkindalik"], ["02-04", "Dünya Kanser Günü", "farkindalik"], ["02-14", "Sevgililer Günü", "ozel"], ["03-08", "Dünya Kadınlar Günü", "ozel"], ["03-12", "İstiklal Marşı'nın Kabulü", "farkindalik"], ["03-14", "Tıp Bayramı", "farkindalik"], ["03-18", "Çanakkale Zaferi ve Şehitleri Anma Günü", "farkindalik"], ["03-20", "Dünya Mutluluk Günü", "farkindalik"], ["03-21", "Nevruz / Dünya Ormancılık Günü", "farkindalik"], ["03-22", "Dünya Su Günü", "farkindalik"], ["03-27", "Dünya Tiyatro Günü", "farkindalik"], ["04-07", "Dünya Sağlık Günü", "farkindalik"], ["04-15", "Turizm Haftası başlangıcı", "farkindalik"], ["04-22", "Dünya Günü", "farkindalik"], ["04-23", "Ulusal Egemenlik ve Çocuk Bayramı", "resmi"], ["05-01", "Emek ve Dayanışma Günü", "resmi"], ["05-19", "Atatürk'ü Anma, Gençlik ve Spor Bayramı", "resmi"], ["05-31", "Dünya Sigarasız Günü", "farkindalik"], ["06-05", "Dünya Çevre Günü", "farkindalik"], ["07-01", "Denizcilik ve Kabotaj Bayramı", "farkindalik"], ["07-15", "Demokrasi ve Milli Birlik Günü", "resmi"], ["07-24", "Gazeteciler ve Basın Bayramı", "farkindalik"], ["08-08", "Dünya Kedi Günü", "farkindalik"], ["08-26", "Dünya Köpek Günü", "farkindalik"], ["08-30", "Zafer Bayramı", "resmi"], ["09-01", "Dünya Barış Günü", "farkindalik"], ["09-19", "Gaziler Günü", "farkindalik"], ["09-27", "Dünya Turizm Günü", "farkindalik"], ["10-01", "Dünya Yaşlılar Günü", "farkindalik"], ["10-04", "Hayvanları Koruma Günü", "farkindalik"], ["10-16", "Dünya Gıda Günü", "farkindalik"], ["10-28", "Cumhuriyet Bayramı Arefesi", "arefe"], ["10-29", "Cumhuriyet Bayramı", "resmi"], ["10-31", "Cadılar Bayramı", "farkindalik"], ["11-10", "Atatürk'ü Anma Günü", "farkindalik"], ["11-24", "Öğretmenler Günü", "farkindalik"], ["12-03", "Dünya Engelliler Günü", "farkindalik"], ["12-10", "İnsan Hakları Günü", "farkindalik"], ["12-31", "Yılbaşı Gecesi", "ozel"]];
const DEGISKEN_GUNLER = {"2026": [["2026-01-15", "2026-01-15", "Miraç Kandili", "kandil"], ["2026-02-02", "2026-02-02", "Berat Kandili", "kandil"], ["2026-02-19", "2026-02-19", "Ramazan başlangıcı", "kandil"], ["2026-03-16", "2026-03-16", "Kadir Gecesi", "kandil"], ["2026-03-19", "2026-03-19", "Ramazan Bayramı Arefesi", "arefe"], ["2026-03-20", "2026-03-22", "Ramazan Bayramı", "dini"], ["2026-05-26", "2026-05-26", "Kurban Bayramı Arefesi", "arefe"], ["2026-05-27", "2026-05-30", "Kurban Bayramı", "dini"], ["2026-08-24", "2026-08-24", "Mevlid Kandili", "kandil"], ["2026-11-16", "2026-11-20", "Okullarda ara tatil", "sezon"], ["2026-12-10", "2026-12-10", "Regaip Kandili · Üç ayların başlangıcı", "kandil"]], "2027": [["2027-01-04", "2027-01-04", "Miraç Kandili", "kandil"], ["2027-01-22", "2027-01-22", "Berat Kandili", "kandil"], ["2027-01-25", "2027-02-05", "Yarıyıl (sömestr) tatili", "sezon"], ["2027-02-08", "2027-02-08", "Ramazan başlangıcı", "kandil"], ["2027-03-05", "2027-03-05", "Kadir Gecesi", "kandil"], ["2027-03-08", "2027-03-12", "Okullarda ara tatil", "sezon"], ["2027-03-08", "2027-03-08", "Ramazan Bayramı Arefesi", "arefe"], ["2027-03-09", "2027-03-11", "Ramazan Bayramı", "dini"], ["2027-05-15", "2027-05-15", "Kurban Bayramı Arefesi", "arefe"], ["2027-05-16", "2027-05-19", "Kurban Bayramı", "dini"], ["2027-06-26", "2027-06-26", "Okullar kapanıyor · yaz tatili başlıyor", "sezon"]]};

const pad = (n) => String(n).padStart(2, "0");
function ymd(y, m, d) { return `${y}-${pad(m)}-${pad(d)}`; }
function toUTC(s) { const [y, m, d] = s.split("-").map(Number); return Date.UTC(y, m - 1, d, 12); }
function addDays(s, n) { const t = new Date(toUTC(s) + n * 86400000); return ymd(t.getUTCFullYear(), t.getUTCMonth() + 1, t.getUTCDate()); }
function daysBetween(a, b) { return Math.round((toUTC(b) - toUTC(a)) / 86400000); }
function weekday(s) { return (new Date(toUTC(s)).getUTCDay() + 6) % 7; }   // 0 = Pazartesi
function isWeekendNight(s) { const w = weekday(s); return w === 4 || w === 5; }   // Cuma ve Cumartesi geceleri
function daysInMonth(y, m) { return new Date(Date.UTC(y, m, 0)).getUTCDate(); }
function nthWeekday(y, m, wd, n) {
  let c = 0;
  for (let d = 1; d <= daysInMonth(y, m); d++) if (weekday(ymd(y, m, d)) === wd && ++c === n) return ymd(y, m, d);
  return "";
}

function specialDaysYear(y, customDays) {
  const out = [];
  for (const [md, name, cat] of SABIT_GUNLER) out.push({ date: `${y}-${md}`, name, cat });
  out.push({ date: nthWeekday(y, 5, 6, 2), name: "Anneler Günü", cat: "ozel" });
  out.push({ date: nthWeekday(y, 6, 6, 3), name: "Babalar Günü", cat: "ozel" });
  for (const [a, b, name, cat] of DEGISKEN_GUNLER[y] || []) {
    const span = daysBetween(a, b) + 1;
    let d = a, n = 0;
    while (d <= b && n < 120) {
      out.push({ date: d, name: span > 1 && cat === "dini" ? `${name} ${n + 1}. Gün` : name, cat });
      d = addDays(d, 1); n++;
    }
  }
  for (const [a, b, name, cat] of DEGISKEN_GUNLER[y - 1] || []) {
    if (String(b).startsWith(String(y))) {
      let d = `${y}-01-01`;
      while (d <= b) { out.push({ date: d, name, cat }); d = addDays(d, 1); }
    }
  }
  for (const c of customDays || []) if (String(c.date).startsWith(String(y))) out.push({ date: c.date, name: c.name, cat: c.cat });
  return out;
}

class Pricing {
  // data: { bungalows: [], prices: {tarih: {bid: fiyat}}, settings: {}, campaigns: [], custom_days: [] }
  constructor(data) {
    this.d = data;
    this._sp = new Map();
  }
  bungalow(id) { return (this.d.bungalows || []).find((b) => Number(b.id) === Number(id)) || null; }
  specialOn(date) {
    const y = Number(date.slice(0, 4));
    if (!this._sp.has(y)) this._sp.set(y, specialDaysYear(y, this.d.custom_days));
    return this._sp.get(y).filter((s) => s.date === date);
  }
  affectsPrice(s) {
    const ov = (this.d.settings || {}).special_price || {};
    const k = `${s.date}|${s.name}`;
    if (Object.prototype.hasOwnProperty.call(ov, k)) return Boolean(ov[k]);
    return FIYATLI_KATEGORI[s.cat] ?? true;
  }
  isPriceDay(date) { return this.specialOn(date).some((s) => this.affectsPrice(s)); }
  defaultPrice(bid, date) {
    const b = this.bungalow(bid);
    if (!b) return 0;
    if (this.isPriceDay(date)) return Number(b.special ?? b.price);
    if (this.isWeekendNight(date)) return Number(b.weekend ?? b.price);
    return Number(b.price);
  }
  // Tesisin Fiyatlar'da seçtiği hafta sonu geceleri (0 = Pazartesi); seçilmemişse Cuma ve Cumartesi
  isWeekendNight(date) {
    const wd = (this.d.settings || {}).weekend_days;
    if (Array.isArray(wd)) return wd.map(Number).includes(weekday(date));
    return isWeekendNight(date);
  }
  price(bid, date) {
    const p = (this.d.prices || {})[date];
    if (p && Object.prototype.hasOwnProperty.call(p, String(bid))) return Number(p[String(bid)]);
    return this.defaultPrice(bid, date);
  }
  campaignOn(date) {
    let best = null;
    for (const c of this.d.campaigns || []) {
      if ((c.active ?? true) && String(c.start) <= date && date <= String(c.end) && (!best || Number(c.pct) > Number(best.pct))) best = c;
    }
    return best;
  }
  streak() {
    const s = (this.d.settings || {}).streak || {};
    return { amount: Number(s.amount || 0), limit: Number(s.limit ?? 3), weekend: Boolean(s.weekend), special: Boolean(s.special) };
  }
  streakEligible(date) {
    const st = this.streak();
    if (this.isPriceDay(date)) return st.special;
    if (this.isWeekendNight(date)) return st.weekend;
    return true;
  }
  streakOff(date, n) {
    const st = this.streak();
    if (st.amount <= 0 || n <= 1 || !this.streakEligible(date)) return 0;
    return st.amount * (Math.min(n, Math.max(1, st.limit)) - 1);
  }
  nightQuote(bid, date, n) {
    const lst = this.price(bid, date);
    const off = Math.min(this.streakOff(date, n), lst);
    const camp = this.campaignOn(date);
    const cp = camp ? Number(camp.pct) : 0;
    const f = (lst - off) * (1 - cp / 100);
    return { date, list: lst, streak: off, camp: camp ? String(camp.name) : "", camp_pct: cp, final: Math.round(f) };
  }
  quote(bid, ci, co) {
    const n = daysBetween(ci, co), out = [];
    let d = ci, g = 0;
    while (d < co && g < 400) { out.push(this.nightQuote(bid, d, n)); d = addDays(d, 1); g++; }
    return out;
  }
  total(bid, ci, co) { return this.quote(bid, ci, co).reduce((t, q) => t + q.final, 0); }
}

// ---- main.ts
// =====================================================================
//  Bungalov Yönetim · "odeme" Edge Function
//  - quote:   seçilen tarihler için fiyat dökümü, kapora ve iptal koşulu
//  - start:   tarihleri tutar, İş Bankası güvenli ödeme sayfasına (NestPay 3D Pay Hosting) gidecek formu hazırlar
//  - banka dönüşü (okUrl / failUrl): imzayı doğrular, rezervasyonu "ödendi" yapar, bildirim gönderir,
//             misafiri rezervasyon sayfasına geri gönderir
//  - ical:    Airbnb / Booking takvimlerini sunucuda çeker (zamanlayıcı her 10 dakikada bir çağırır)
//  - takvim:  siteden alınan rezervasyonları Airbnb'nin okuyacağı .ics olarak verir
//  Fiyat hesabı fiyat.js'tedir (uygulamadakinin aynısı); yayin.py ikisini tek dosyada birleştirir.
//  Gizli bilgiler (mağaza numarası, 3D mağaza anahtarı) Supabase → Edge Functions → Secrets'ta durur:
//    ISBANK_CLIENT_ID, ISBANK_STORE_KEY, ISBANK_TEST (1 = bankanın test ortamı)
// =====================================================================

const SB = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});
const CLIENT_ID = Deno.env.get("ISBANK_CLIENT_ID") ?? "";
const STORE_KEY = Deno.env.get("ISBANK_STORE_KEY") ?? "";
const BANK_TEST = (Deno.env.get("ISBANK_TEST") ?? "1") === "1";
const GATEWAY = BANK_TEST ? "https://entegrasyon.asseco-see.com.tr/fim/est3Dgate" : "https://sanalpos.isbank.com.tr/fim/est3Dgate";
const SELF = (Deno.env.get("SUPABASE_URL") ?? "") + "/functions/v1/odeme";
const PAGE = "https://onurgoksun.github.io/bungalov-guncelleme/rezervasyon/";
const HOLD_MIN = 20;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const fail = (msg: string, status = 400) => json({ error: msg }, status);

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
function todayTR(): string {
  return new Date(Date.now() + 3 * 3600_000).toISOString().slice(0, 10);
}

async function rpc<T = any>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await SB.rpc(fn, args);
  if (error) throw new Error(error.message);
  return data as T;
}

// ---------------------------------------------------------------- tesis verisi ve fiyat
type Fac = {
  fid: string; name: string; on: boolean; pay: { on: boolean; kapora_pct: number; policy: string; min_nights: number };
  bungalows: any[]; prices: Record<string, Record<string, number>>; settings: any; campaigns: any[]; custom_days: any[];
};

async function facility(slug: string): Promise<Fac> {
  const d = await rpc<Fac | null>("_pay_data", { p_slug: slug });
  if (!d || !d.on) throw new Error("Bu tesis şu an online rezervasyon almıyor.");
  return d;
}

function checkDates(ci: string, co: string, f: Fac) {
  if (!DATE_RE.test(ci) || !DATE_RE.test(co) || co <= ci) throw new Error("Tarihleri kontrol edin.");
  if (ci < todayTR()) throw new Error("Geçmiş bir tarih seçilemez.");
  const n = daysBetween(ci, co);
  if (n > 60) throw new Error("En fazla 60 gece seçilebilir.");
  if (n < Math.max(1, f.pay.min_nights || 1)) throw new Error(`En az ${f.pay.min_nights} gece seçmelisiniz.`);
}

function quoteFor(f: Fac, ci: string, co: string, units: number, bids?: number[], free?: number[]) {
  const p = new Pricing(f);
  const active = f.bungalows.filter((b) => !b.archived && (!free || free.includes(Number(b.id))));
  // Fiyat gösterilirken henüz bungalov seçilmedi: en düşük fiyatlı bungalovlar üzerinden hesaplanır.
  const list = bids && bids.length
    ? bids
    : active.map((b) => Number(b.id)).sort((a, b) => p.total(a, ci, co) - p.total(b, ci, co)).slice(0, units);
  const per = list.map((bid) => ({ bid, nights: p.quote(bid, ci, co), total: p.total(bid, ci, co) }));
  const total = per.reduce((t, x) => t + x.total, 0);
  const pct = Math.min(100, Math.max(1, Number(f.pay.kapora_pct) || 30));
  const kapora = Math.round(total * pct / 100);
  // gece gece döküm (birden çok bungalov seçildiyse toplanmış)
  const nights = per[0]?.nights.map((q, i) => ({
    date: q.date, list: per.reduce((t, x) => t + x.nights[i].list, 0), final: per.reduce((t, x) => t + x.nights[i].final, 0),
    camp: q.camp, streak: per.reduce((t, x) => t + x.nights[i].streak, 0),
  })) ?? [];
  return { nights, total, kapora, kapora_pct: pct, bungalows: list, policy: f.pay.policy };
}

// ---------------------------------------------------------------- İş Bankası sanal POS (NestPay, 3D Pay Hosting)
const enc = new TextEncoder();
// NestPay "ver3" imzası: parametreler adına göre (büyük/küçük harf duyarsız) sıralanır; hash/encoding hariç
// değerlerdeki \ ve | kaçışlanır, | ile birleştirilir, sona mağaza anahtarı eklenir; SHA-512, base64.
// PHP strnatcasecmp ile aynı sıralama (sayılar sayı olarak, harfler büyük/küçük duyarsız)
function natCaseCmp(a: string, b: string): number {
  const ca = a.toLowerCase().match(/\d+|\D+/g) ?? [], cb = b.toLowerCase().match(/\d+|\D+/g) ?? [];
  for (let i = 0; i < Math.min(ca.length, cb.length); i++) {
    const x = ca[i], y = cb[i];
    if (x === y) continue;
    const nx = /^\d/.test(x), ny = /^\d/.test(y);
    if (nx && ny) { const d = Number(x) - Number(y); if (d) return d < 0 ? -1 : 1; continue; }
    return x < y ? -1 : 1;
  }
  return ca.length - cb.length;
}

async function nestpayHash(params: Record<string, string>, storeKey: string): Promise<string> {
  const keys = Object.keys(params)
    .filter((k) => !["hash", "encoding", "nationalidno"].includes(k.toLowerCase()))
    .sort(natCaseCmp);
  const esc = (v: string) => String(v ?? "").replace(/\\/g, "\\\\").replace(/\|/g, "\\|");
  const plain = [...keys.map((k) => esc(params[k])), esc(storeKey)].join("|");
  const dig = new Uint8Array(await crypto.subtle.digest("SHA-512", enc.encode(plain)));
  let bin = "";
  for (const b of dig) bin += String.fromCharCode(b);
  return btoa(bin);
}

async function start(req: Request, b: any) {
  if (!CLIENT_ID || !STORE_KEY) throw new Error("Online ödeme henüz açılmadı.");
  const f = await facility(String(b.slug || ""));
  if (!f.pay.on) throw new Error("Online ödeme bu tesiste kapalı.");
  const ci = String(b.ci), co = String(b.co);
  checkDates(ci, co, f);
  const units = Math.min(10, Math.max(1, Number(b.units) || 1));
  const guests = Math.min(40, Math.max(1, Number(b.guests) || 2));
  const name = String(b.name || "").trim().slice(0, 60);
  const phone = String(b.phone || "").replace(/[^\d+ ]/g, "").trim().slice(0, 20);
  const email = String(b.email || "").trim().slice(0, 100);
  const mode = b.mode === "tam" ? "tam" : "kapora";
  if (name.length < 3) throw new Error("Adınızı ve soyadınızı yazın.");
  if (phone.replace(/\D/g, "").length < 10) throw new Error("Telefon numaranızı kontrol edin.");
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) throw new Error("E-posta adresinizi kontrol edin.");
  if (!b.consent) throw new Error("Sözleşmeleri onaylamanız gerekiyor.");

  const free = await rpc<number[]>("_free_list", { p_fid: f.fid, p_ci: ci, p_co: co });
  if ((free ?? []).length < units) throw new Error("Seçtiğiniz tarihler bu arada doldu. Lütfen başka tarih seçin.");
  const preview = quoteFor(f, ci, co, units, undefined, free);
  // Tarihleri tut: aynı anda başka biri aynı bungalovu alamaz (kontrol ve tutma veritabanında tek adımda)
  const oid = "BD" + crypto.randomUUID().replace(/-/g, "").slice(0, 18).toUpperCase();
  const hold = await rpc<{ id: number; bungalows: number[] } | null>("_pay_hold", {
    p_fid: f.fid, p_ci: ci, p_co: co, p_units: units, p_guests: guests, p_name: name, p_phone: phone,
    p_email: email, p_note: String(b.note || "").slice(0, 500), p_oid: oid, p_mode: mode, p_minutes: HOLD_MIN,
    p_prefer: preview.bungalows,
  });
  if (!hold) throw new Error("Seçtiğiniz tarihler bu arada doldu. Lütfen başka tarih seçin.");
  // Tutar, gerçekten ayrılan bungalovlar üzerinden yeniden hesaplanır
  const q = quoteFor(f, ci, co, units, hold.bungalows);
  const amount = mode === "tam" ? q.total : q.kapora;
  if (!(amount > 0)) {
    await rpc("_pay_done", { p_oid: oid, p_ok: false, p_paid: 0, p_reason: "fiyat yok" });
    throw new Error("Bu tarihler için fiyat girilmemiş. Lütfen tesisle iletişime geçin.");
  }
  await rpc("_pay_amount", { p_oid: oid, p_amount: amount, p_total: q.total });

  const back = `${SELF}?banka=1&t=${encodeURIComponent(String(b.slug))}`;
  const inputs: Record<string, string> = {
    clientid: CLIENT_ID, storetype: "3D_PAY_HOSTING", hashAlgorithm: "ver3", TranType: "Auth",
    amount: amount.toFixed(2), currency: "949", oid, okUrl: back, failUrl: back,
    lang: "tr", rnd: crypto.randomUUID().replace(/-/g, ""), taksit: "",
  };
  inputs.hash = await nestpayHash(inputs, STORE_KEY);
  return { gateway: GATEWAY, inputs, oid, amount, total: q.total, expires_min: HOLD_MIN, test: BANK_TEST };
}

// Banka, ödeme bitince misafirin tarayıcısıyla buraya form gönderir (okUrl / failUrl)
async function bankReturn(req: Request, url: URL) {
  const form = new URLSearchParams(await req.text());
  const p: Record<string, string> = {};
  for (const [k, v] of form) p[k] = v;
  const oid = p.oid ?? p.ReturnOid ?? "";
  const slug = url.searchParams.get("t") ?? "";
  const page = (sonuc: string) => new Response(null, {
    status: 303, headers: { Location: `${PAGE}?t=${encodeURIComponent(slug)}&odeme=${encodeURIComponent(oid)}&sonuc=${sonuc}` },
  });
  const got = p.HASH ?? p.hash ?? "";
  const okHash = got !== "" && STORE_KEY !== "" && (await nestpayHash(p, STORE_KEY)) === got;
  if (!okHash || p.clientid !== CLIENT_ID || !oid) return page("hata");
  const approved = p.Response === "Approved" && p.ProcReturnCode === "00";
  const paid = Number(String(p.amount ?? "0").replace(",", "."));
  // Aynı dönüş birden çok gelebilir; _pay_done yalnızca ilkini işler. Tutar beklenenle aynı olmalı.
  await rpc("_pay_done", {
    p_oid: oid, p_ok: approved, p_paid: approved ? paid : 0,
    p_reason: approved ? "" : `${p.ProcReturnCode ?? ""} ${p.ErrMsg ?? p.mdErrorMsg ?? ""}`.trim().slice(0, 280),
  });
  return page(approved ? "ok" : "hata");
}

// ---------------------------------------------------------------- Airbnb / Booking takvimleri (sunucuda)
function parseIcs(text: string) {
  const lines: string[] = [];
  for (const ln of text.replace(/\r\n/g, "\n").replace(/\r/g, "\n").split("\n")) {
    if ((ln.startsWith(" ") || ln.startsWith("\t")) && lines.length) lines[lines.length - 1] += ln.slice(1);
    else lines.push(ln);
  }
  const out: { uid: string; start: string; end: string; summary: string }[] = [];
  let cur: any = null;
  const d8 = (v: string) => { const d = v.trim().slice(0, 8); return /^\d{8}$/.test(d) ? `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6, 8)}` : ""; };
  for (const ln of lines) {
    if (ln === "BEGIN:VEVENT") cur = {};
    else if (ln === "END:VEVENT") { if (cur?.start && cur?.end) out.push({ uid: cur.uid ?? `${cur.start}_${cur.end}`, summary: cur.summary ?? "", start: cur.start, end: cur.end }); cur = null; }
    else if (cur) {
      const c = ln.indexOf(":"); if (c < 0) continue;
      const k = ln.slice(0, c).split(";")[0].toUpperCase(), v = ln.slice(c + 1);
      if (k === "UID") cur.uid = v; else if (k === "DTSTART") cur.start = d8(v); else if (k === "DTEND") cur.end = d8(v); else if (k === "SUMMARY") cur.summary = v;
    }
  }
  return out;
}
const sourceOf = (u: string) => u.toLowerCase().includes("airbnb") ? "airbnb" : u.toLowerCase().includes("booking.com") ? "booking" : "diger";

async function icalSync() {
  const targets = await rpc<{ fid: string; bid: number; url: string }[]>("_ical_targets", {});
  const today = todayTR();
  let ok = 0, bad = 0;
  for (const t of targets ?? []) {
    try {
      const r = await fetch(t.url, { headers: { "User-Agent": "BungalovYonetim/1.0" }, signal: AbortSignal.timeout(20000) });
      const text = await r.text();
      if (!r.ok || !text.includes("BEGIN:VCALENDAR")) throw new Error("HTTP " + r.status);
      const src = sourceOf(t.url);
      // Uygulamayla aynı kural: Airbnb'nin "Not available / Blocked" kapatmaları rezervasyon sayılmaz.
      const blocks = parseIcs(text)
        .filter((e) => e.start && e.end && e.end > e.start && e.end > today)
        .filter((e) => src !== "airbnb" || !/not available|blocked/i.test(e.summary))
        .map((e) => ({ uid: e.uid, ci: e.start, co: e.end }));
      await rpc("_ext_set", { p_fid: t.fid, p_bid: t.bid, p_url: t.url, p_source: src, p_blocks: blocks });
      ok++;
    } catch (_) { bad++; }
  }
  return { ok, bad };
}

// ---------------------------------------------------------------- Airbnb'ye verilecek takvim (siteden gelen rezervasyonlar)
async function icsExport(token: string, bid: number) {
  const rows = await rpc<{ uid: string; ci: string; co: string }[] | null>("_ical_export", { p_token: token, p_bid: bid });
  if (rows === null) return new Response("Not found", { status: 404 });
  const stamp = new Date().toISOString().replace(/[-:]/g, "").slice(0, 15) + "Z";
  const ev = rows.map((r) => [
    "BEGIN:VEVENT", `UID:${r.uid}@bungalovyonetim`, `DTSTAMP:${stamp}`,
    `DTSTART;VALUE=DATE:${r.ci.replace(/-/g, "")}`, `DTEND;VALUE=DATE:${r.co.replace(/-/g, "")}`,
    "SUMMARY:Rezerve (web sitesi)", "END:VEVENT",
  ].join("\r\n"));
  const body = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Bungalov Yonetim//TR", "CALSCALE:GREGORIAN", ...ev, "END:VCALENDAR", ""].join("\r\n");
  return new Response(body, { headers: { "Content-Type": "text/calendar; charset=utf-8", "Cache-Control": "no-store" } });
}

// ---------------------------------------------------------------- yönlendirme
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const url = new URL(req.url);
  try {
    if (req.method === "GET" && url.searchParams.has("takvim")) {
      return await icsExport(url.searchParams.get("takvim") ?? "", Number(url.searchParams.get("b") ?? 0));
    }
    if (req.method === "POST" && url.searchParams.get("banka") === "1") return await bankReturn(req, url);
    const b = await req.json().catch(() => ({}));
    switch (b.action) {
      case "quote": {
        const f = await facility(String(b.slug || ""));
        checkDates(String(b.ci), String(b.co), f);
        const units = Math.min(10, Math.max(1, Number(b.units) || 1));
        const free = await rpc<number[]>("_free_list", { p_fid: f.fid, p_ci: String(b.ci), p_co: String(b.co) });
        if ((free ?? []).length < units) return json({ total: 0, full: true, pay_on: false });
        const q = quoteFor(f, String(b.ci), String(b.co), units, undefined, free);
        return json({ ...q, bungalows: undefined, pay_on: f.pay.on && !!CLIENT_ID && !!STORE_KEY, test: BANK_TEST });
      }
      case "start":
        return json(await start(req, b));
      case "status": {
        const s = await rpc("_pay_status", { p_oid: String(b.oid || "") });
        return json(s ?? { status: "yok" });
      }
      case "ical": {
        if (!(await rpc<boolean>("_cron_ok", { p_secret: String(b.secret ?? "") }))) return fail("yetkisiz", 401);
        return json(await icalSync());
      }
      default:
        return fail("Bilinmeyen istek");
    }
  } catch (e) {
    return fail(e instanceof Error ? e.message : String(e));
  }
});
