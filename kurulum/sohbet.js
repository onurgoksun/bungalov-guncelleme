/* Labella Bungalov · web sitesi canlı sohbet penceresi
   Siteye tek satırla eklenir:
   <script src="https://sbqjblbiwivytybtlxdi.supabase.co/functions/v1/instagram?sohbet.js" defer></script>
   Mesajlar Instagram asistanıyla aynı bota gider; işletme sahibi uygulamadaki Asistan sekmesinden cevap yazabilir. */
(function () {
  "use strict";
  if (window.__lbSohbet) return;
  window.__lbSohbet = true;

  var script = document.currentScript;
  var API = (script && script.src ? script.src.split("?")[0] : "https://sbqjblbiwivytybtlxdi.supabase.co/functions/v1/instagram");
  var WA = "905327222545";
  var KEY = "lb_sohbet_oturum";

  function store(k, v) { try { if (v === undefined) return localStorage.getItem(k); localStorage.setItem(k, v); } catch (e) { return null; } }
  function sstore(k, v) { try { if (v === undefined) return sessionStorage.getItem(k); sessionStorage.setItem(k, v); } catch (e) { return null; } }
  function newSid() {
    var a = new Uint8Array(16), s = "", c = "abcdefghijklmnopqrstuvwxyz0123456789";
    (window.crypto || window.msCrypto).getRandomValues(a);
    for (var i = 0; i < a.length; i++) s += c[a[i] % c.length];
    return s + Date.now().toString(36);
  }
  // labellabungalov.com/?wa=<kod>: Instagram/sohbetten verilen kısa bağlantı → WhatsApp'ı hazır mesajla aç
  var waKod = (location.search.match(/[?&]wa=([a-z0-9]{4,12})(?:&|$)/i) || [])[1];
  if (waKod) {
    var ov = document.createElement("div");
    ov.setAttribute("style", "position:fixed;inset:0;z-index:2147483647;background:#f3ede3;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;font:500 17px Jost,-apple-system,Segoe UI,sans-serif;color:#1f1b16;text-align:center;padding:24px");
    ov.innerHTML = '<div style="width:44px;height:44px;border:3px solid #ddd3c3;border-top-color:#25d366;border-radius:50%;animation:lbspin 1s linear infinite"></div><div>WhatsApp açılıyor…</div><a id="lbwa" style="color:#b0604f;font-size:15px" href="https://wa.me/' + WA + '">Açılmazsa buraya dokunun</a><style>@keyframes lbspin{to{transform:rotate(360deg)}}</style>';
    (document.body || document.documentElement).appendChild(ov);
    fetch(API + "?wa_kod=" + encodeURIComponent(waKod)).then(function (r) { return r.json(); }).then(function (j) {
      var u = j && j.url && /^https:\/\/wa\.me\//.test(j.url) ? j.url : "https://wa.me/" + WA;
      var a = document.getElementById("lbwa"); if (a) a.href = u;
      location.replace(u);
    }).catch(function () { location.replace("https://wa.me/" + WA); });
    return;
  }
  var sid = store(KEY);
  if (!sid || !/^[A-Za-z0-9]{16,40}$/.test(sid)) { sid = newSid(); store(KEY, sid); }

  var CSS = [
    ":host{all:initial}",
    "[hidden]{display:none!important}",
    "*{box-sizing:border-box;font-family:Jost,-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif}",
    ".wrap{position:fixed;right:20px;bottom:20px;z-index:2147483000;display:flex;flex-direction:column;align-items:flex-end;gap:12px;pointer-events:none}",
    ".wrap>*{pointer-events:auto}",
    ".fab{position:relative;display:flex;align-items:center;gap:10px;height:56px;padding:0 22px 0 18px;border:0;background:#c9786a;color:#fff;cursor:pointer;font-size:15px;font-weight:500;letter-spacing:.06em;text-transform:uppercase;box-shadow:0 12px 32px rgba(176,96,79,.45);transition:transform .25s cubic-bezier(.22,1,.36,1),background .2s;animation:nudge 1s cubic-bezier(.22,1,.36,1) 3s 2}",
    ".fab:hover{background:#b0604f;transform:translateY(-2px)}",
    ".fab::after{content:'';position:absolute;inset:-6px;border:2px solid rgba(201,120,106,.55);animation:ring 2.4s ease-out 1.5s 3;opacity:0;pointer-events:none}",
    "@keyframes ring{0%{opacity:.9;transform:scale(.92)}100%{opacity:0;transform:scale(1.18)}}",
    "@keyframes nudge{0%,100%{transform:none}30%{transform:translateY(-6px)}60%{transform:translateY(0)}80%{transform:translateY(-2px)}}",
    ".fab svg{width:22px;height:22px;flex:none}",
    ".fab .dot{width:9px;height:9px;border-radius:50%;background:#9be27a;margin-left:2px;box-shadow:0 0 0 3px rgba(155,226,122,.25)}",
    ".fab .badge{min-width:20px;height:20px;padding:0 6px;border-radius:10px;background:#16130f;color:#fff;font-size:12px;line-height:20px;text-align:center;letter-spacing:0}",
    ".teaser{position:relative;max-width:290px;background:#faf7f2;color:#1f1b16;border:1px solid #ddd3c3;padding:16px 36px 16px 18px;font-size:15px;line-height:1.45;box-shadow:0 12px 32px rgba(22,19,15,.16);cursor:pointer;animation:up .45s cubic-bezier(.22,1,.36,1)}",
    ".teaser b{display:block;font-family:'Cormorant Garamond',Georgia,serif;font-weight:600;font-size:19px;margin-bottom:4px}",
    ".teaser .x{position:absolute;top:6px;right:6px;width:28px;height:28px;border:0;background:none;color:#8c8477;font-size:20px;cursor:pointer}",
    ".panel{width:380px;height:min(620px,calc(100vh - 110px));background:#faf7f2;border:1px solid #ddd3c3;display:flex;flex-direction:column;box-shadow:0 24px 60px rgba(22,19,15,.25);animation:up .35s cubic-bezier(.22,1,.36,1);overflow:hidden}",
    "@keyframes up{from{opacity:0;transform:translateY(14px)}to{opacity:1;transform:none}}",
    ".head{background:#16130f;color:#f3ede3;padding:18px 16px 16px 20px;display:flex;align-items:flex-start;gap:10px}",
    ".head .t{flex:1;min-width:0}",
    ".head h2{margin:0;font-family:'Cormorant Garamond',Georgia,serif;font-weight:500;font-size:24px;line-height:1.1;letter-spacing:.01em;color:#f3ede3}",
    ".head p{margin:6px 0 0;font-size:13px;color:rgba(243,237,227,.62);display:flex;align-items:center;gap:7px}",
    ".head p i{width:7px;height:7px;border-radius:50%;background:#8fbf6a;display:inline-block}",
    ".hbtn{width:36px;height:36px;border:0;background:none;color:#f3ede3;cursor:pointer;display:grid;place-items:center;opacity:.8}",
    ".hbtn:hover{opacity:1}.hbtn svg{width:20px;height:20px}",
    ".msgs{flex:1;overflow-y:auto;padding:18px 16px 8px;display:flex;flex-direction:column;gap:10px;overscroll-behavior:contain;background:#f3ede3}",
    ".m{max-width:84%;padding:11px 14px;font-size:15px;line-height:1.5;white-space:pre-wrap;word-wrap:break-word;overflow-wrap:anywhere}",
    ".m a{color:inherit;text-decoration:underline;text-underline-offset:2px}",
    ".bot{align-self:flex-start;background:#faf7f2;color:#1f1b16;border:1px solid #e3dacb}",
    ".ben{align-self:flex-end;background:#16130f;color:#f3ede3}",
    ".insan{align-self:flex-start;background:#faf7f2;color:#1f1b16;border:1px solid #e3dacb;border-left:3px solid #c9786a}",
    ".who{font-size:11px;letter-spacing:.08em;text-transform:uppercase;color:#b0604f;margin-bottom:4px;display:block;white-space:normal}",
    ".pend{opacity:.6}",
    ".fotos{align-self:flex-start;display:grid;grid-template-columns:1fr 1fr;gap:6px;max-width:88%}",
    ".fotos a{display:block;aspect-ratio:4/3;overflow:hidden;background:#e9e0d1}",
    ".fotos a:first-child:nth-last-child(odd){grid-column:1/-1;aspect-ratio:16/9}",
    ".fotos img{width:100%;height:100%;object-fit:cover;display:block;transition:transform .4s;color:transparent;font-size:0}",
    ".fotos a:hover img{transform:scale(1.04)}",
    ".wa{display:flex;align-items:center;justify-content:center;gap:9px;margin-top:10px;padding:12px 14px;background:#25d366;color:#fff!important;text-decoration:none!important;font-size:15px;font-weight:500;white-space:normal}",
    ".wa:hover{background:#1fbd5a}.wa svg{width:20px;height:20px;flex:none}",
    ".gb{display:flex;align-items:center;justify-content:center;gap:9px;margin-top:10px;padding:11px 14px;background:#fff;color:#1f1b16!important;border:1px solid #ddd3c3;text-decoration:none!important;font-size:15px;white-space:normal}",
    ".gb:hover{border-color:#c9786a}.gb b{font-weight:600;color:#4285f4}",
    ".typing{align-self:flex-start;background:#faf7f2;border:1px solid #e3dacb;padding:14px 16px;display:flex;gap:5px}",
    ".typing span{width:7px;height:7px;border-radius:50%;background:#b8a995;animation:b 1.2s infinite}",
    ".typing span:nth-child(2){animation-delay:.15s}.typing span:nth-child(3){animation-delay:.3s}",
    "@keyframes b{0%,60%,100%{transform:none;opacity:.5}30%{transform:translateY(-5px);opacity:1}}",
    ".chips{display:flex;flex-wrap:wrap;gap:8px;padding:2px 0 6px}",
    ".chip{border:1px solid #c9786a;background:transparent;color:#b0604f;padding:8px 13px;font-size:14px;cursor:pointer;transition:background .2s,color .2s}",
    ".chip:hover{background:#c9786a;color:#fff}",
    ".foot{border-top:1px solid #ddd3c3;background:#faf7f2;padding:10px 10px 8px 14px}",
    ".row{display:flex;align-items:flex-end;gap:8px}",
    "textarea{flex:1;resize:none;border:0;outline:0;background:transparent;font-size:16px;line-height:1.45;color:#1f1b16;max-height:120px;padding:9px 2px;min-height:40px}",
    "textarea::placeholder{color:#8c8477}",
    ".send{width:42px;height:42px;border:0;background:#c9786a;color:#fff;cursor:pointer;display:grid;place-items:center;flex:none;transition:background .2s}",
    ".send:hover{background:#b0604f}.send:disabled{background:#d9cfc0;cursor:default}.send svg{width:20px;height:20px}",
    ".namebox{padding:4px 0 2px}.namebox label{display:block;font-size:14px;color:#5c544a;margin:2px 2px 8px}",
    ".namebox input{flex:1;min-width:0;border:1px solid #ddd3c3;background:#fff;outline:0;font-size:16px;color:#1f1b16;padding:10px 12px;height:44px}",
    ".namebox input:focus{border-color:#c9786a}",
    ".namebox .go{border:0;background:#c9786a;color:#fff;font-size:14px;font-weight:500;padding:0 16px;height:44px;cursor:pointer;white-space:nowrap}",
    ".namebox .go:hover{background:#b0604f}",
    ".namebox.err input{border-color:#b0604f;animation:shake .3s}",
    "@keyframes shake{25%{transform:translateX(-4px)}75%{transform:translateX(4px)}}",
    ".note{font-size:11px;color:#8c8477;margin:4px 2px 0;letter-spacing:.01em}",
    ".err{align-self:center;font-size:13px;color:#b0604f;text-align:center;padding:4px 10px}",
    "@media (max-width:640px){.wrap{right:14px;left:14px;align-items:flex-end}.fab{height:54px;padding:0 20px 0 16px;font-size:14px}",
    ".wrap.open{right:0;left:0;bottom:0!important;top:0}.wrap.open .fab,.wrap.open .teaser{display:none}",
    ".panel{position:fixed;inset:0;width:auto;height:auto;border:0;box-shadow:none;animation:none}",
    ".head{padding-top:max(18px,env(safe-area-inset-top))}.foot{padding-bottom:max(8px,env(safe-area-inset-bottom))}}"
  ].join("\n");

  var ICON = {
    chat: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a8 8 0 0 1-11.6 7.1L4 20.5l1.4-4.9A8 8 0 1 1 21 12z"/></svg>',
    close: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><path d="M6 6l12 12M18 6L6 18"/></svg>',
    send: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12h13M13 6l6 6-6 6"/></svg>',
    wa: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 2a10 10 0 0 0-8.6 15.1L2 22l5-1.3A10 10 0 1 0 12 2zm0 18.2c-1.5 0-3-.4-4.3-1.2l-.3-.2-3 .8.8-2.9-.2-.3A8.2 8.2 0 1 1 12 20.2zm4.5-6.1c-.2-.1-1.5-.7-1.7-.8-.2-.1-.4-.1-.6.1l-.8 1c-.1.2-.3.2-.5.1a6.7 6.7 0 0 1-3.3-2.9c-.2-.4.2-.4.7-1.3.1-.2 0-.3 0-.4l-.8-1.8c-.2-.5-.4-.4-.6-.4h-.5c-.2 0-.5.1-.7.3-.2.3-.9.9-.9 2.2s.9 2.5 1.1 2.7c.1.2 1.8 2.8 4.4 3.9 1.6.7 2.3.8 3.1.6.5-.1 1.5-.6 1.7-1.2.2-.6.2-1.1.2-1.2-.1-.1-.3-.2-.5-.3z"/></svg>'
  };

  var host = document.createElement("div");
  host.id = "lb-sohbet";
  var root = host.attachShadow ? host.attachShadow({ mode: "open" }) : host;
  root.innerHTML = "<style>" + CSS + "</style>" +
    '<div class="wrap" part="wrap">' +
      '<div class="panel" role="dialog" aria-label="Labella Bungalov canlı sohbet" hidden>' +
        '<div class="head"><div class="t"><h2>Labella Bungalov</h2><p><i></i>Genellikle hemen cevap veriyoruz</p></div>' +
          '<a class="hbtn" href="https://wa.me/' + WA + '" target="_blank" rel="noopener" aria-label="WhatsApp">' + ICON.wa + '</a>' +
          '<button class="hbtn x" aria-label="Kapat">' + ICON.close + '</button></div>' +
        '<div class="msgs" aria-live="polite"></div>' +
        '<div class="foot"><form class="namebox" hidden novalidate><label for="lbad">Sohbete başlamadan önce adınızı yazar mısınız?</label><div class="row">' +
          '<input id="lbad" type="text" placeholder="Adınız Soyadınız" maxlength="60" autocomplete="name" enterkeyhint="go"><button class="go" type="submit">Sohbete başla</button></div></form>' +
          '<div class="row msgrow"><textarea rows="1" placeholder="Mesajınızı yazın…" aria-label="Mesajınız" maxlength="1000"></textarea>' +
          '<button class="send" aria-label="Gönder" disabled>' + ICON.send + '</button></div>' +
          '<p class="note">Size yardımcı olabilmek için sohbet kaydedilir.</p></div>' +
      '</div>' +
      '<div class="teaser" hidden><button class="x" aria-label="Kapat">×</button><b>Merhabalar 🌿</b>Müsaitlik ya da bungalovlarımız hakkında sorunuz varsa buradan yazabilirsiniz.</div>' +
      '<button class="fab" aria-label="Canlı sohbeti aç">' + ICON.chat + '<span class="lbl">Canlı sohbet</span><span class="dot"></span></button>' +
    '</div>';

  var $ = function (s) { return root.querySelector(s); };
  var wrap = $(".wrap"), panel = $(".panel"), msgs = $(".msgs"), ta = $("textarea"), sendBtn = $(".send"), fab = $(".fab"), teaser = $(".teaser");
  var nameBox = $(".namebox"), nameIn = $(".namebox input"), msgRow = $(".msgrow");
  var NAME_KEY = "lb_sohbet_isim";
  var isim = (store(NAME_KEY) || "").trim();
  var pendingText = "";
  function needName() {
    var need = !isim;
    nameBox.hidden = !need;
    msgRow.hidden = need;
    return need;
  }
  function askName(text) {
    if (text) pendingText = text;
    needName();
    nameBox.classList.remove("err"); void nameBox.offsetWidth;
    setTimeout(function () { try { nameIn.focus(); } catch (e) {} }, 30);
  }
  nameBox.addEventListener("submit", function (e) {
    e.preventDefault();
    var v = String(nameIn.value || "").replace(/\s+/g, " ").trim();
    if (v.replace(/[^A-Za-zÇĞİÖŞÜçğıöşüÂÎÛâîû]/g, "").length < 2) { nameBox.classList.remove("err"); void nameBox.offsetWidth; nameBox.classList.add("err"); nameIn.focus(); return; }
    isim = v.slice(0, 60);
    store(NAME_KEY, isim);
    needName();
    var t = pendingText; pendingText = "";
    if (t) send(t); else if (window.innerWidth > 640) setTimeout(function () { ta.focus(); }, 30);
  });

  var lastId = 0, open = false, busy = false, unread = 0, pollT = null, started = false, hasThread = false, quiet = false;
  var seen = {};

  function esc(s) { return String(s).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); }
  function render(text) {
    var waBtn = "", gBtn = "";
    // Google sayfası bağlantısı → düğme (adres, yol tarifi, puan ve yorumlar)
    text = String(text).replace(/\s*[:：]?\s*(https:\/\/share\.google\/[A-Za-z0-9]+)\.?/g, function (_, u) {
      if (!gBtn) gBtn = '<a class="gb" href="' + esc(u) + '" target="_blank" rel="noopener"><b>G</b><span>Google\'da aç · adres, yol tarifi, yorumlar</span></a>';
      return ".\u0003";
    }).replace(/\.\u0003\s*\.?/g, ". ").replace(/\u0003/g, "");
    var t = String(text).replace(/https:\/\/wa\.me\/\d+(\?text=\S+)?/g, function (u) {
      if (!waBtn) waBtn = '<a class="wa" href="' + esc(u) + '" target="_blank" rel="noopener">' + ICON.wa + "<span>" + (u.indexOf("?text=") > 0 ? "WhatsApp'tan yazın, mesajınız hazır" : "WhatsApp'tan yazın") + "</span></a>";
      return "\u0000";
    });
    t = t.replace(/(^|\n)[ \t]*WhatsApp[ \t]*:[ \t]*\u0000/gi, "$1\u0000");
    t = t.replace(/(^|\s)wa\.me\/(\d+)/g, function (_, sp, n) { return sp + "https://wa.me/" + n; });
    // "WhatsApp: https://labellabungalov.com/?wa=kod" satırı → yeşil düğme (mesajı hazır WhatsApp)
    t = t.replace(/(^|\n)\s*WhatsApp\s*:\s*(https?:\/\/(?:www\.)?labellabungalov\.com\/\?wa=[a-z0-9]+)\s*(?=\n|$)/i, function (_, nl, u) {
      if (!waBtn) waBtn = '<a class="wa" href="' + esc(u) + '" target="_blank" rel="noopener">' + ICON.wa + "<span>WhatsApp'tan yazın, mesajınız hazır</span></a>";
      return nl + "\u0000";
    });
    // "WhatsApp: 0532 722 25 45" satırı → yeşil düğme; metin içindeki numara → dokunulabilir bağlantı
    t = t.replace(/(^|\n)\s*WhatsApp\s*:\s*0?\s*532\s*722\s*25\s*45\s*(?=\n|$)/i, function (_, nl) {
      if (!waBtn) waBtn = '<a class="wa" href="https://wa.me/' + WA + '" target="_blank" rel="noopener">' + ICON.wa + "<span>WhatsApp: 0532 722 25 45</span></a>";
      return nl + "\u0000";
    });
    t = t.replace(/\b0?532 ?722 ?25 ?45\b/g, "\u0001");
    var html = esc(t).replace(/\u0000\s*/g, "").replace(/https?:\/\/[^\s<]+/g, function (u) {
      var clean = u.replace(/[.,!?)]+$/, ""), tail = u.slice(clean.length);
      return '<a href="' + clean + '" target="_blank" rel="noopener">' + clean.replace(/^https?:\/\//, "").replace(/\/$/, "") + "</a>" + tail;
    }).replace(/\u0001/g, '<a href="tel:+' + WA + '">0532 722 25 45</a>').replace(/\s+$/, "");
    return html + gBtn + waBtn;
  }
  function scroll() { msgs.scrollTop = msgs.scrollHeight; }
  function bubble(m) {
    if (m.id && seen[m.id]) return;
    if (m.id) seen[m.id] = 1;
    if (m.id > lastId) lastId = m.id;
    if (m.foto) {
      var last = msgs.lastElementChild;
      var grid = last && last.classList.contains("fotos") ? last : null;
      if (!grid) { grid = document.createElement("div"); grid.className = "fotos"; msgs.appendChild(grid); }
      var a = document.createElement("a");
      a.href = m.foto; a.target = "_blank"; a.rel = "noopener";
      a.innerHTML = '<img loading="lazy" alt="Labella Bungalov" src="' + esc(m.foto) + '">';
      a.querySelector("img").onload = scroll;
      grid.appendChild(a);
      return;
    }
    if (m.kim === "ben" && m.id) {
      // kendi mesajımız: ekranda bekleyen kopyası varsa onu onayla
      var pend = msgs.querySelectorAll(".ben.pend");
      for (var i = 0; i < pend.length; i++) if (pend[i].getAttribute("data-t") === m.metin) { pend[i].classList.remove("pend"); return; }
    }
    var d = document.createElement("div");
    d.className = "m " + (m.kim === "ben" ? "ben" : m.kim === "insan" ? "insan" : "bot");
    d.innerHTML = (m.kim === "insan" ? '<span class="who">Labella Bungalov · yetkili</span>' : "") + (m.kim === "ben" ? esc(m.metin) : render(m.metin));
    if (m.pend) { d.classList.add("pend"); d.setAttribute("data-t", m.metin); }
    msgs.appendChild(d);
    if (m.kim !== "ben") { hasThread = true; if (!open && !quiet) { unread++; badge(); } }
  }
  function badge() {
    var b = fab.querySelector(".badge"), dot = fab.querySelector(".dot");
    if (unread > 0) {
      if (!b) { b = document.createElement("span"); b.className = "badge"; fab.appendChild(b); }
      b.textContent = unread > 9 ? "9+" : String(unread);
      if (dot) dot.style.display = "none";
    } else if (b) { b.remove(); if (dot) dot.style.display = ""; }
  }
  var typingEl = null;
  function typing(on) {
    if (on && !typingEl) { typingEl = document.createElement("div"); typingEl.className = "typing"; typingEl.innerHTML = "<span></span><span></span><span></span>"; msgs.appendChild(typingEl); scroll(); }
    if (!on && typingEl) { typingEl.remove(); typingEl = null; }
  }
  function chips() {
    var c = document.createElement("div");
    c.className = "chips";
    ["Müsaitlik sormak istiyorum", "Fotoğrafları görebilir miyim?", "Fiyat bilgisi alabilir miyim?"].forEach(function (t) {
      var b = document.createElement("button"); b.className = "chip"; b.textContent = t;
      b.onclick = function () { send(t); };
      c.appendChild(b);
    });
    return c;
  }
  function welcome() {
    var d = document.createElement("div");
    d.className = "m bot";
    d.textContent = "Merhabalar, Labella Bungalov'a hoş geldiniz 🌿 Size nasıl yardımcı olabiliriz?";
    msgs.appendChild(d);
    if (!hasThread) msgs.appendChild(chips());
  }

  function api(body) {
    body.oturum = sid;
    // text/plain: tarayıcı ön kontrol (preflight) isteği göndermez
    return fetch(API, { method: "POST", headers: { "Content-Type": "text/plain;charset=UTF-8" }, body: JSON.stringify(body) })
      .then(function (r) { return r.json().catch(function () { return {}; }); });
  }
  function apply(res) {
    (res && res.mesajlar || []).forEach(bubble);
    scroll();
    schedule(res && (res.bekle || res.insan) ? 3000 : null);
  }
  function load() {
    return api({ action: "web_gecmis", sonra: lastId }).then(function (res) {
      if (res && res.mesajlar && res.mesajlar.length) {
        var c = msgs.querySelector(".chips"); if (c) c.remove();
        res.mesajlar.forEach(bubble); scroll();
      }
      return res;
    }).catch(function () { return null; });
  }
  function schedule(ms) {
    clearTimeout(pollT);
    if (!hasThread && !busy) return;
    pollT = setTimeout(function () {
      if (busy) return schedule(4000);
      load().then(function (res) { schedule(open ? (res && res.insan ? 3000 : 5000) : 30000); });
    }, ms || (open ? 5000 : 30000));
  }
  function send(text) {
    text = String(text || "").trim();
    if (!text || busy) return;
    if (!isim) { askName(text); return; }
    var c = msgs.querySelector(".chips"); if (c) c.remove();
    bubble({ kim: "ben", metin: text, pend: true });
    ta.value = ""; grow(); upd();
    busy = true; hasThread = true; typing(true);
    api({ action: "web_mesaj", metin: text, isim: isim }).then(function (res) {
      typing(false); busy = false;
      var p = msgs.querySelectorAll(".ben.pend"); for (var i = 0; i < p.length; i++) p[i].classList.remove("pend");
      if (res && res.hata) throw new Error(res.hata);
      apply(res);
    }).catch(function () {
      typing(false); busy = false;
      var e = document.createElement("div"); e.className = "err";
      e.innerHTML = "Mesaj gönderilemedi. Tekrar deneyin ya da " + '<a href="https://wa.me/' + WA + '" target="_blank" rel="noopener" style="color:inherit">WhatsApp\'tan yazın</a>.';
      msgs.appendChild(e); scroll();
    });
  }
  function grow() { ta.style.height = "auto"; ta.style.height = Math.min(120, ta.scrollHeight) + "px"; }
  function upd() { sendBtn.disabled = !ta.value.trim() || busy; }

  function setOpen(v) {
    open = v;
    panel.hidden = !v;
    wrap.classList.toggle("open", v);
    fab.setAttribute("aria-expanded", v ? "true" : "false");
    if (v) {
      teaser.hidden = true; sstore("lb_sohbet_teaser", "1");
      unread = 0; badge();
      if (!started) {
        started = true;
        welcome();
        load().then(function () { scroll(); schedule(); });
      } else { scroll(); schedule(1000); }
      if (needName()) { if (window.innerWidth > 640) setTimeout(function () { nameIn.focus(); }, 50); }
      else if (window.innerWidth > 640) setTimeout(function () { ta.focus(); }, 50);
      try { document.documentElement.style.overflow = window.innerWidth <= 640 ? "hidden" : ""; } catch (e) {}
    } else {
      try { document.documentElement.style.overflow = ""; } catch (e) {}
      schedule();
    }
  }
  fab.onclick = function () { setOpen(!open); };
  $(".head .x").onclick = function () { setOpen(false); };
  teaser.onclick = function (e) { if (e.target.classList.contains("x")) { teaser.hidden = true; sstore("lb_sohbet_teaser", "1"); e.stopPropagation(); return; } setOpen(true); };
  ta.addEventListener("input", function () { grow(); upd(); });
  ta.addEventListener("keydown", function (e) { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); send(ta.value); } });
  sendBtn.onclick = function () { send(ta.value); };
  document.addEventListener("keydown", function (e) { if (e.key === "Escape" && open) setOpen(false); });

  // Sitenin alttaki "Ara / Rezervasyon" çubuğunun üstünde dur
  function place() {
    var bar = document.querySelector(".lb-mobile-cta"), off = 20;
    if (bar) { var r = bar.getBoundingClientRect(), cs = getComputedStyle(bar); if (cs.display !== "none" && cs.visibility !== "hidden" && r.height > 0 && r.bottom >= window.innerHeight - 2) off = r.height + 14; }
    wrap.style.bottom = (open && window.innerWidth <= 640 ? 0 : off) + "px";
  }
  window.addEventListener("resize", place);
  window.addEventListener("scroll", place, { passive: true });

  function mount() {
    document.body.appendChild(host);
    place();
    // Daha önce konuşma varsa yeni cevapları arka planda kontrol et
    api({ action: "web_gecmis", sonra: 0 }).then(function (res) {
      if (started || !res || !res.mesajlar || !res.mesajlar.length) return;
      // önceki konuşma: pencere kapalıyken hazırla (okunmamış sayılmaz)
      started = true; hasThread = true; quiet = true;
      welcome();
      res.mesajlar.forEach(bubble);
      quiet = false;
      schedule();
    }).catch(function () {});
    if (!sstore("lb_sohbet_teaser")) setTimeout(function () { if (!open && !hasThread) { teaser.hidden = false; place(); } }, 12000);
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", mount); else mount();
})();
