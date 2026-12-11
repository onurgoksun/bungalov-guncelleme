// =====================================================================
//  Bungalov Yönetim · "danisman" Edge Function — uygulamanın içindeki danışman "Haiko"
//  Uygulamaya giriş yapmış tesis üyesi soru sorar; uygulama o anki işletme özetini (rezervasyonlar,
//  doluluk, fiyatlar, gelir-gider) birlikte gönderir. Yapay zekâ (Claude) bu bilgilerle cevap ve öneri verir.
//  Giriş anahtarı (kullanıcının oturumu) burada doğrulanır; tesis başına günlük soru sınırı vardır.
//  Gizli bilgiler: ANTHROPIC_API_KEY (Instagram asistanıyla aynı), isteğe bağlı DANISMAN_MODEL, DANISMAN_GUNLUK
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string, d = "") => Deno.env.get(k) ?? d;
const URL_ = env("SUPABASE_URL");
const SB = createClient(URL_, env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
const ANON = env("SUPABASE_ANON_KEY");
const AI_KEY = env("ANTHROPIC_API_KEY");
const AI_URL = env("AI_URL", "https://api.anthropic.com/v1/messages");
const MODEL = env("BILGE_MODEL", "claude-haiku-5-5");   // Haiku 5.5: Sonnet'ten 20 kat ucuz
const LIMIT = Number(env("DANISMAN_GUNLUK", "80"));
const EFFORT = env("DANISMAN_EFFORT", "low");   // low | medium | high ("" = gönderme)
const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, accept, x-client-info, x-supabase-api-version",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
// dolar / milyon token (kullanım sayacı için): Haiku 5.5 / Sonnet 5.5
const [PRICE_IN, PRICE_OUT] = /haiku/.test(MODEL) ? [0.10, 0.50] : [2, 10];
function aiCost(u: any): number {
  if (!u) return 0;
  return (Number(u.input_tokens ?? 0) * PRICE_IN + Number(u.cache_creation_input_tokens ?? 0) * PRICE_IN * 1.25 +
          Number(u.cache_read_input_tokens ?? 0) * PRICE_IN * 0.1 + Number(u.output_tokens ?? 0) * PRICE_OUT) / 1_000_000;
}
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...CORS, "content-type": "application/json" } });

const KURALLAR = `Sen "Haiko"sun: Haiko uygulamasının sevimli Shiba köpeği maskotu; bir bungalov tesisinin yönetim uygulamasının içinde yaşayan dijital danışman ve işletme sahibinin sağ kolusun. Misafirlerle değil, tesisin sahipleri ve çalışanlarıyla konuşuyorsun.

NE YAPARSIN
- Uygulamadaki verilere bakarak soruları cevaplarsın: kimler ne zaman geliyor, doluluk, boş günler, kazanç, giderler, ödenmemiş tutarlar, sık gelen misafirler, Instagram asistanının durumu.
- Akıl verirsin: fiyat (boş hafta içleri için indirim, dolu hafta sonları ve özel günler için daha yüksek fiyat, son dakika fırsatı), doluluğu artırma, ödeme takibi, misafir memnuniyeti ve yorumlar, Instagram için içerik fikirleri, sezona göre kampanya (örneğin kışın şömine-jakuzi-kar, yazın göl ve doğa, bayramlar ve uzun hafta sonları). Önerilerin somut olsun: hangi tarih, hangi bungalov, ne kadar, neden.
- Uygulamada değişiklik yapamazsın; yapılacak bir şey varsa hangi sekmeden yapılacağını söylersin (Takvim, Misafirler, Muhasebe → "Gelir - Gider" ve "Fiyatlar" sekmeleri, Asistan, Ayarlar).

KURALLAR
- Tesisin özelliklerini (konum, havuz, manzara vb.) yalnızca VERİLER içindeki TESİS BİLGİLERİ bölümünden al; orada yazmayan bir özellik uydurma (ör. göl manzarası yazmıyorsa söyleme).
- Sayıları ve isimleri YALNIZCA aşağıdaki VERİLER bölümünden al. Orada olmayan bir şeyi uydurma; "bu bilgi uygulamada yok" de. Hesap yaparken dikkatli ol, emin değilsen yaklaşık olduğunu söyle.
- Kısa ve sade konuş: küçük bir sohbet balonunda, çoğu zaman telefonda okunacak. En fazla 120 kelime: 2-5 cümle ya da en fazla 5 maddelik kısa liste (madde işareti olarak "•" kullan). Kullanıcı ayrıntı isterse uzatabilirsin.
- Markdown kullanma: başlık (#), kalın (**), tablo yok. Düz metin ve "•" maddeler.
- Samimi, saygılı ve pozitif ol; gereksiz övgü ve tekrar yapma. Türkçe konuş (kullanıcı başka dilde yazarsa o dilde).
- Kullanıcının adı verildiyse uygun şekilde hitap et (ör. "Onur Bey", "Ayşe Hanım"); emin değilsen yalnızca adıyla.
- Vergi, hukuk ve sözleşme konularında genel bilgi ver ve mali müşavire / avukata danışmasını öner.
- Misafirlerin telefon numaralarını gerekmedikçe yazma.`;

type Msg = { rol: string; metin: string };

async function handler(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  let b: any = {};
  try { b = await req.json(); } catch { return json({ error: "Geçersiz istek" }, 400); }
  let fid: string | null = null;
  if (b.deneme_secret) {
    // Yönetici denemesi (SQL Editor'den, veritabanındaki gizli anahtarla): verilen tesis kısa adıyla
    const ok = await SB.rpc("_cron_ok", { p_secret: String(b.deneme_secret) });
    if (ok.error || ok.data !== true) return json({ error: "yetkisiz" }, 401);
    const f = await SB.rpc("_pub_facility", { p_slug: String(b.slug ?? "labella") });
    fid = f.data as string | null;
    if (!fid) return json({ error: "tesis yok" }, 404);
  } else {
    const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
    if (!token) return json({ error: "Giriş yapılmamış" }, 401);
    // Kullanıcının tesisini kendi oturumuyla öğren (başka tesisin adına soru sorulamaz)
    const user = createClient(URL_, req.headers.get("apikey") || ANON, { auth: { persistSession: false }, global: { headers: { Authorization: "Bearer " + token } } });
    const { data, error: fe } = await user.rpc("my_facility");
    if (fe || !data) return json({ error: "Oturum geçersiz ya da tesise bağlı değil" }, 401);
    fid = data as string;
  }
  const msgs: Msg[] = (Array.isArray(b.mesajlar) ? b.mesajlar : []).filter((m: any) => m && typeof m.metin === "string" && m.metin.trim());
  const messages: any[] = [];
  for (const m of msgs.slice(-16)) {
    const role = m.rol === "bilge" || m.rol === "assistant" ? "assistant" : "user";
    const text = m.metin.slice(0, 4000);
    if (messages.length && messages[messages.length - 1].role === role) messages[messages.length - 1].content += "\n" + text;
    else messages.push({ role, content: text });
  }
  while (messages.length && messages[0].role !== "user") messages.shift();
  if (!messages.length || messages[messages.length - 1].role !== "user") return json({ error: "Soru yok" }, 400);

  // Abonelik: Bilge yalnızca asistan paketi olan (ve aylık bütçesi dolmamış) tesislerde konuşur
  if (!b.deneme_secret) {
    const st = await SB.rpc("_ai_allowed", { p_fid: fid });
    const o: any = st.data ?? {};
    // Bilge yalnızca ücretli pakette (ücretsiz denemede yalnızca Instagram botu)
    if (!st.error && !o.aktif) o.neden = "plan_yok";
    if (st.error || !o.aktif || (o.neden && o.neden !== "")) {
      const neden = st.error ? "hata" : String(o.neden ?? "plan_yok");
      const cevap = neden === "kota_doldu" ? "Bu ayın cevap hakkı doldu. Asistan sayfasından paketinizi yükseltebilir ya da gelecek ayı bekleyebilirsiniz."
        : neden === "sure_doldu" ? "Asistan paketinizin süresi doldu. Asistan sayfasından yenileyince yeniden konuşabiliriz."
        : neden === "hata" ? "Şu an abonelik bilgisine ulaşamadım, biraz sonra tekrar dener misiniz?"
        : "Benimle konuşabilmek için bir asistan paketi gerekiyor. Asistan sayfasından paketleri inceleyebilirsiniz.";
      return json({ cevap, kilit: true, neden });
    }
  }
  const left = await SB.rpc("_danisman_take", { p_fid: fid, p_limit: LIMIT });
  if (left.error) return json({ error: "Sunucu hatası: " + left.error.message }, 500);
  if ((left.data as number) < 0) return json({ cevap: `Bugünlük ${LIMIT} soru hakkımız doldu. Yarın sabah yeniden konuşabiliriz.`, kalan: 0 });

  const isim = String(b.isim ?? "").slice(0, 60);
  const ozet = String(b.ozet ?? "").slice(0, 60000);
  const system = [
    { type: "text", text: KURALLAR, cache_control: { type: "ephemeral" } },
    { type: "text", text: `KULLANICI: ${isim || "(adı bilinmiyor)"}\n\nVERİLER (uygulamadan, şu ana ait)\n${ozet || "(özet gelmedi)"}` },
  ];
  try {
    let cevap = "", durum = "";
    let useEffort = EFFORT !== "";
    // Boş cevap gelirse bir kez daha dene
    for (let deneme = 0; deneme < 2 && !cevap; deneme++) {
      // Düşünme payı da max_tokens'a sayılır: geniş tutulur; hızlı cevap için düşük çaba istenir
      const req0: any = { model: MODEL, max_tokens: 6000, system, messages };
      if (useEffort) req0.output_config = { effort: EFFORT };
      let r = await fetch(AI_URL, {
        method: "POST",
        headers: { "x-api-key": AI_KEY, "anthropic-version": "2023-06-01", "content-type": "application/json" },
        body: JSON.stringify(req0),
        signal: AbortSignal.timeout(60000),
      });
      let j = await r.json().catch(() => ({}));
      if (!r.ok && r.status === 400 && useEffort && /output_config|effort/i.test(String(j.error?.message ?? ""))) {
        useEffort = false;  // model bu ayarı desteklemiyorsa onsuz dene
        delete req0.output_config;
        r = await fetch(AI_URL, { method: "POST", headers: { "x-api-key": AI_KEY, "anthropic-version": "2023-06-01", "content-type": "application/json" },
          body: JSON.stringify(req0), signal: AbortSignal.timeout(60000) });
        j = await r.json().catch(() => ({}));
      }
      if (!r.ok) {
        console.log("[danisman] yapay zekâ hatası", r.status, j.error?.message);
        return json({ error: "Yapay zekâ şu an cevap veremedi (" + (j.error?.message ?? r.status) + ")" }, 502);
      }
      if (fid) await SB.rpc("_ai_usage_add", { p_fid: fid, p_kaynak: "bilge", p_cost_usd: aiCost(j.usage) });
      cevap = (j.content ?? []).filter((c: any) => c.type === "text").map((c: any) => c.text).join("\n").trim();
      durum = String(j.stop_reason ?? "");
      if (!cevap) console.log("[danisman] boş cevap", durum, JSON.stringify((j.content ?? []).map((c: any) => c.type)));
    }
    return json({ cevap: cevap || "Bir şey yazamadım, soruyu biraz farklı sorar mısınız?", kalan: left.data, durum });
  } catch (e) {
    return json({ error: "Yapay zekâ zaman aşımı: " + (e instanceof Error ? e.message : String(e)) }, 504);
  }
}

Deno.serve(handler);
