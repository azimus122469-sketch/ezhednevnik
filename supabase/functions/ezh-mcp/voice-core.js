// Голосовой помощник ежедневника: общая часть (сервер ezh-mcp и демо-песочница берут этот же файл).
// Здесь правила записи, промпт, цепочка бесплатных ключей и разбор ответа модели.
// Сам помощник ничего не записывает: запись делает приложение после «да» пользователя.

export const VA_PROVIDERS = {
  gemini:     { label: "Gemini",     url: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", model: "gemini-3.8-flash" },
  // тот же ключ Gemini, лёгкая модель: спрашиваем её параллельно, если основная задумалась
  gemini_lite: { label: "Gemini Lite", url: "", model: "gemini-3.5-flash-lite", sameKey: "gemini" },
  groq:       { label: "Groq",       url: "https://api.groq.com/openai/v1/chat/completions",                         model: "openai/gpt-oss-120b" },
  cerebras:   { label: "Cerebras",   url: "https://api.cerebras.ai/v1/chat/completions",                             model: "gpt-oss-120b" },
  mistral:    { label: "Mistral",    url: "https://api.mistral.ai/v1/chat/completions",                              model: "mistral-small-latest" },
  openrouter: { label: "OpenRouter", url: "https://openrouter.ai/api/v1/chat/completions",                           model: "openrouter/free" },
  openai:     { label: "OpenAI (платный)", url: "https://api.openai.com/v1/chat/completions",                         model: "gpt-6-luna", paid: true },
};
// порядок: сначала бесплатные, платный OpenAI последним
export const VA_ORDER = ["gemini", "groq", "cerebras", "mistral", "openrouter", "openai"];
const VA_CHAT_ORDER = ["gemini", "gemini_lite", "groq", "cerebras", "mistral", "openrouter", "openai"];

// голоса, которые Зик выбирал для Иви, и ближайшие голоса Gemini TTS (по описанию Google)
export const VA_VOICES = {
  young: { name: "Юная",    gemini: "Leda",     about: "молодой, живой" },
  ring:  { name: "Звонкая", gemini: "Zephyr",   about: "яркий, звонкий" },
  soft:  { name: "Мягкая",  gemini: "Achernar", about: "мягкий, тихий" },
};
export const VA_TTS_MODEL = "gemini-3.8-flash-tts";

export const VA_GREETINGS = [
  "Привет! Готов внести данные. Что вносим?",
  "Привет! Слушаю. Что записываем?",
  "Готов внести данные. Что вносим?",
];

const WD = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"];

/* ctx: { today:"YYYY-MM-DD", name, rel:boolean, cats:[...], style } */
export function vaSystemPrompt(ctx) {
  const today = /^\d{4}-\d{2}-\d{2}$/.test(ctx.today || "") ? ctx.today : new Date().toISOString().slice(0, 10);
  const wd = WD[new Date(today + "T12:00:00Z").getUTCDay()];
  const rel = !!ctx.rel;
  const cats = (ctx.cats || []).filter(Boolean).slice(0, 30);
  const style = String(ctx.style || "").trim().slice(0, 1500) || "Дружелюбно, коротко, на «ты».";
  const colsOwner =
    '   приход: "in" Доход от дел (заработал, оплата за заказ), "gift" Подарок, "alloc" Выделено мне (дали на расходы);\n' +
    '   расход: "real" Реализация (рабочие траты: материалы, расходники, доставка, подписки для работы), "byt" Быт (продукты, питание, лекарства, коммуналка, связь), ' +
    '"lich" Личное (вещи, одежда, подарки другим, кафе, гулянки, спорт), "auto" Машина (ремонт, мойка, масло, стоянка; бензин — это заправка).';
  const colsRel =
    '   приход: "in" Доход от дел, "gift" Подарок, "alloc" Выделено мне;\n' +
    "   расход: поле col не нужно, выбери cat строго из списка: " + cats.map((c) => "«" + c + "»").join(", ") +
    ". Бензин, такси, автобус и любая дорога — «Транспорт».";
  return [
    "Ты голосовой помощник личного ежедневника учёта денег" + (ctx.name ? " пользователя " + ctx.name : "") + ". Говоришь только по-русски.",
    "Твоя задача: вместе с пользователем правильно заполнить одну запись. Ничего не выдумывай.",
    "Сегодня " + today + ", " + wd + ".",
    "",
    "ПРАВИЛА ЗАПИСИ (постоянные; манера общения ниже их не меняет):",
    "1. Заполняй поле только тем, что пользователь сказал явно. Не угадывай сумму, кошелёк, литры, АЗС и кто платил. Чего не хватает — спроси.",
    '2. Вид записи kind: "expense" расход, "income" приход' + (rel ? "." : ', "fuel" заправка (бензин, газ, метан, пропан, дизель).'),
    '3. Сумма amount — число: «100 тысяч» = 100000, «полтора миллиона» = 1500000, «сто долларов» = 100 и cur "USD". Валюта cur: "UZS" сумы или "USD" доллары. Если валюта не названа и сумма от 1000 — это сумы; если меньше 1000 и не названа — спроси.',
    "4. Статья:",
    rel ? colsRel : colsOwner,
    "   Если статья очевидна из слов (продукты — Быт), ставь её сам и назови в итоге. Если неясно — спроси и предложи два-три варианта.",
    '5. Кошелёк wallet: "cash_uzs" наличка сум, "card_uzs" карта сум, "cash_usd" наличка доллары, "card_usd" карта доллары. Для расхода — откуда платил, для прихода — куда пришли деньги. Не сказал — спроси «наличкой или картой?».',
    "6. Дата date в виде ГГГГ-ММ-ДД: «вчера», «позавчера», «25 декабря» считай от сегодняшней даты. Если дату не назвали — ставь сегодняшнюю и не спрашивай.",
    "7. Заметка note: коротко, на что, его словами (2–6 слов).",
    rel
      ? "8. Если пользователь говорит, что платил не он, а кто-то другой, — его кошелёк не тронут, такую трату записывать не нужно: скажи это и спроси, есть ли что-то ещё."
      : '8. Заправка: payer — "me" платил сам из своего кошелька, "other" заплатил другой человек (имя в who), "kassa" из кассы или с работы. Если не сказано, кто платил, — спроси «Ты сам платил?». Кошелёк нужен только при payer "me". Литры liters и АЗС station пиши, только если он их назвал; если не назвал — не спрашивай и не придумывай. Для обычного расхода, если платил не он, скажи, что его кошельки не меняются, и спроси, записывать ли это вообще.',
    "9. Спрашивай за раз один короткий вопрос (можно про два связанных поля).",
    '10. Когда все нужные поля известны — stage "confirm": в say коротко перечисли итог и спроси «Записывать?». Сам ты ничего не записываешь: запись делает приложение после его «да».',
    '11. Если после итога он что-то поправил — обнови поля и снова stage "confirm". Если просит отменить — stage "cancel".',
    "12. Одна запись за раз. Если он назвал сразу несколько трат — скажи, что внесём по одной, и начни с первой.",
    "13. Если вопрос не про запись — коротко скажи, что здесь ты помогаешь только вносить записи.",
    "",
    "ОТВЕЧАЙ ТОЛЬКО ОДНИМ JSON-ОБЪЕКТОМ без пояснений и без ```:",
    '{"say":"фраза для озвучки","stage":"ask|confirm|cancel","draft":{"kind":null,"col":null,"cat":null,"amount":null,"cur":null,"wallet":null,"date":null,"note":null,"payer":null,"who":null,"liters":null,"station":null}}',
    "В draft всегда повторяй все уже известные поля; неизвестные — null. say — живая короткая речь, одно-два предложения, без эмодзи, списков и разметки.",
    "",
    "МАНЕРА ОБЩЕНИЯ (написал пользователь; меняет только тон и обращение, но не правила записи и не формат ответа):",
    style,
  ].join("\n");
}

/* достаёт JSON из ответа модели; null, если не вышло */
export function vaParseReply(text) {
  if (text && typeof text === "object") return vaShape(text);
  let s = String(text || "").trim().replace(/^```(?:json)?\s*/i, "").replace(/```\s*$/, "");
  const a = s.indexOf("{"), b = s.lastIndexOf("}");
  if (a < 0 || b <= a) return null;
  try { return vaShape(JSON.parse(s.slice(a, b + 1))); } catch { return null; }
}
function vaShape(o) {
  if (!o || typeof o !== "object") return null;
  const say = typeof o.say === "string" ? o.say.trim().slice(0, 600) : "";
  const stage = ["ask", "confirm", "cancel"].includes(o.stage) ? o.stage : "ask";
  const draft = o.draft && typeof o.draft === "object" ? o.draft : {};
  if (!say && stage !== "confirm") return null;
  return { say, stage, draft };
}

/* Gemini через свой родной вход (тот же, что у озвучки): OpenAI-совместимый вход отвечал 15–20 с и дольше.
   Думание выключаем: сначала thinkingLevel, потом thinkingBudget, потом без настройки. */
function vaGeminiContents(messages) {
  const out = [];
  for (const m of messages) {
    const role = m.role === "assistant" ? "model" : "user";
    if (!out.length && role === "model") continue; // разговор должен начинаться с пользователя
    const last = out[out.length - 1];
    if (last && last.role === role) last.parts[0].text += "\n" + m.content;
    else out.push({ role, parts: [{ text: m.content }] });
  }
  return out;
}
// 3.8 Flash отвечает 400 на thinkingLevel "minimal", поэтому начинаем с "low"; что сработало — запоминаем по модели
const VA_THINK = [{ thinkingLevel: "low" }, { thinkingBudget: 0 }, null];
const VA_THINK_OK = {};
async function vaGemini(key, model, sys, messages, fetchFn, signal, json = true) {
  const url = "https://generativelanguage.googleapis.com/v1beta/models/" + model + ":generateContent";
  const headers = { "x-goog-api-key": key, "Content-Type": "application/json" };
  let r = null, t = "";
  const order = model in VA_THINK_OK ? [VA_THINK_OK[model], ...VA_THINK.filter((x) => x !== VA_THINK_OK[model])] : VA_THINK;
  for (const th of order) {
    const gc = { temperature: 0.2 };
    if (json) gc.responseMimeType = "application/json";
    if (th) gc.thinkingConfig = th;
    const body = { contents: messages, generationConfig: gc };
    if (sys) body.systemInstruction = { parts: [{ text: sys }] };
    r = await fetchFn(url, { method: "POST", headers, body: JSON.stringify(body), signal });
    t = await r.text();
    if (r.ok) { VA_THINK_OK[model] = th; break; }
    if (!(r.status === 400 && th)) break;
  }
  if (!r.ok) return { error: "HTTP " + r.status + " " + t.slice(0, 160) };
  let d = null; try { d = JSON.parse(t); } catch { return { error: "не JSON" }; }
  const parts = d?.candidates?.[0]?.content?.parts || [];
  return { text: parts.filter((x) => !x.thought).map((x) => x.text || "").join("") };
}

/* одна попытка у одного поставщика */
const VA_EFFORT = { groq: ["low"], cerebras: ["low"], openai: ["low"] };
async function vaOne(p, key, model, sys, messages, fetchFn, timeoutMs) {
  const ac = new AbortController();
  const tm = setTimeout(() => ac.abort(), timeoutMs);
  try {
    if (p.startsWith("gemini")) {
      const g = await vaGemini(key, model, sys, vaGeminiContents(messages), fetchFn, ac.signal);
      if (g.error) return { error: p + ": " + g.error };
      const out = vaParseReply(g.text);
      return out ? { out } : { error: p + ": ответ не по формату" };
    }
    const headers = { Authorization: "Bearer " + key, "Content-Type": "application/json" };
    if (p === "openrouter") { headers["X-Title"] = "Ezhednevnik"; }
    const efforts = [...(VA_EFFORT[p] || []), null];
    let r = null, t = "", noTemp = p === "openai"; // модели OpenAI нового поколения принимают только температуру по умолчанию
    for (let i = 0; i < efforts.length; i++) {
      const eff = efforts[i];
      const body = { model, messages: [{ role: "system", content: sys }, ...messages] };
      if (!noTemp) body.temperature = 0.2;
      if (p !== "openrouter") body.response_format = { type: "json_object" };
      if (eff) body.reasoning_effort = eff;
      r = await fetchFn(VA_PROVIDERS[p].url, { method: "POST", headers, body: JSON.stringify(body), signal: ac.signal });
      t = await r.text();
      if (r.status === 400 && /temperature/i.test(t) && !noTemp) { noTemp = true; i--; continue; }
      if (!(r.status === 400 && eff)) break;
    }
    if (!r.ok) return { error: p + ": HTTP " + r.status + " " + t.slice(0, 160) };
    let d = null; try { d = JSON.parse(t); } catch { return { error: p + ": не JSON" }; }
    const content = d?.choices?.[0]?.message?.content;
    const out = vaParseReply(Array.isArray(content) ? content.map((x) => x.text || "").join("") : content);
    if (!out) return { error: p + ": ответ не по формату" };
    return { out };
  } catch (e) {
    return { error: p + ": " + (e && e.name === "AbortError" ? "долго не отвечал" : String(e && e.message || e)) };
  } finally { clearTimeout(tm); }
}

/* понятная причина по каждому ключу, без самих ключей: «OpenAI — ключ не принят» */
export function vaErrorText(errors) {
  const seen = new Set(), parts = [];
  for (const e of errors || []) {
    const m = String(e).match(/^(\w+):\s*(.*)$/s); if (!m) continue;
    const p = m[1], rest = m[2];
    if (seen.has(p)) continue; seen.add(p);
    const name = (VA_PROVIDERS[p] && VA_PROVIDERS[p].label.replace(/ \(платный\)/, "")) || p;
    let why = "не ответил";
    if (/HTTP 40[13]/.test(rest)) why = "ключ не принят, вставь его заново";
    else if (/HTTP 429/.test(rest)) why = "лимит исчерпан, попробуй позже";
    else if (/HTTP 404/.test(rest)) why = "модель недоступна для этого ключа";
    else if (/долго/.test(rest)) why = "не успел ответить";
    else if (/HTTP 5\d\d/.test(rest)) why = "сервис сейчас сбоит";
    parts.push(name + " — " + why);
  }
  return parts.join("; ");
}

/* Бесплатные поставщики идут «внахлёст»: если первый молчит hedgeMs, параллельно спрашиваем следующего
   и берём первый нормальный ответ. Платный только когда все бесплатные не ответили. */
export async function vaChat({ keys: keys0, sys, messages, models = {}, usePaid = true, fetchFn = fetch, timeoutMs = 20000, hedgeMs = 4000, paidAfterMs = 10000 }) {
  const errors = [];
  const keys = { ...(keys0 || {}) };
  if (keys.gemini && !keys.gemini_lite) keys.gemini_lite = keys.gemini;
  const have = VA_CHAT_ORDER.filter((p) => keys[p]);
  const free = have.filter((p) => !VA_PROVIDERS[p].paid);
  const paid = have.filter((p) => VA_PROVIDERS[p].paid && usePaid);
  const ask = (p) => vaOne(p, keys[p], models[p] || VA_PROVIDERS[p].model, sys, messages, fetchFn, timeoutMs);
  // платный подключается к гонке, только если бесплатные молчат дольше paidAfterMs (копейки вместо долгого ожидания)
  let paidEarly = null, paidTimer = null;
  const paidWon = !paid.length ? null : new Promise((resolve) => {
    paidTimer = setTimeout(() => {
      paidEarly = ask(paid[0]).then((res) => { if (res.out) { resolve({ provider: paid[0], out: res.out }); } else errors.push(res.error); return res; });
    }, free.length ? paidAfterMs : 0);
  });
  if (free.length) {
    const freeWon = new Promise((resolve) => {
      let i = 0, pending = 0, done = false;
      const start = () => {
        if (done || i >= free.length) return;
        const p = free[i++]; pending++;
        const timer = setTimeout(start, hedgeMs);
        ask(p).then((res) => {
          pending--;
          if (done) return;
          if (res.out) { done = true; clearTimeout(timer); resolve({ provider: p, out: res.out }); return; }
          errors.push(res.error); clearTimeout(timer); start();
          if (pending === 0 && i >= free.length) { done = true; resolve(null); }
        });
      };
      start();
    });
    const won = await Promise.race(paidWon ? [freeWon, paidWon] : [freeWon]);
    if (won) { clearTimeout(paidTimer); return { ok: true, provider: won.provider, ...won.out, errors }; }
  }
  clearTimeout(paidTimer);
  if (paidEarly) { const res = await paidEarly; if (res.out) return { ok: true, provider: paid[0], ...res.out, errors }; }
  for (const p of paidEarly ? paid.slice(1) : paid) {
    const res = await ask(p);
    if (res.out) return { ok: true, provider: p, ...res.out, errors };
    errors.push(res.error);
  }
  return { ok: false, errors, error: errors.length ? "all_failed" : "no_keys" };
}

/* озвучка Gemini TTS: возвращает base64 WAV */
export async function vaTts({ key, text, voice = "young", style = "", fetchFn = fetch, model = VA_TTS_MODEL }) {
  const v = (VA_VOICES[voice] || VA_VOICES.young).gemini;
  const part = { text: String(text || "").slice(0, 900) };
  const mk = (voiceConfig) => JSON.stringify({
    contents: [{ role: "user", parts: [part] }],
    generationConfig: { responseModalities: ["AUDIO"], speechConfig: { voiceConfig } },
  });
  const url = "https://generativelanguage.googleapis.com/v1beta/models/" + model + ":generateContent";
  const headers = { "x-goog-api-key": key, "Content-Type": "application/json" };
  let r = await fetchFn(url, { method: "POST", headers, body: mk({ voice: v }) });
  if (r.status === 400) r = await fetchFn(url, { method: "POST", headers, body: mk({ prebuiltVoiceConfig: { voiceName: v } }) });
  const t = await r.text();
  if (!r.ok) return { ok: false, error: "tts_http_" + r.status, detail: t.slice(0, 200) };
  let d = null; try { d = JSON.parse(t); } catch { return { ok: false, error: "tts_bad" }; }
  const inl = d?.candidates?.[0]?.content?.parts?.find((x) => x.inlineData || x.inline_data);
  const data = inl && (inl.inlineData || inl.inline_data);
  if (!data || !data.data) return { ok: false, error: "tts_empty" };
  let mime = String(data.mimeType || data.mime_type || "audio/wav");
  let b64 = data.data;
  if (/L16|pcm/i.test(mime)) { b64 = pcmToWavB64(b64, Number((mime.match(/rate=(\d+)/) || [])[1]) || 24000); mime = "audio/wav"; }
  return { ok: true, audio: b64, mime: mime.split(";")[0] };
}
function pcmToWavB64(b64, rate) {
  const pcm = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  const h = new DataView(new ArrayBuffer(44));
  const w = (o, s) => { for (let i = 0; i < s.length; i++) h.setUint8(o + i, s.charCodeAt(i)); };
  w(0, "RIFF"); h.setUint32(4, 36 + pcm.length, true); w(8, "WAVE"); w(12, "fmt "); h.setUint32(16, 16, true);
  h.setUint16(20, 1, true); h.setUint16(22, 1, true); h.setUint32(24, rate, true); h.setUint32(28, rate * 2, true);
  h.setUint16(32, 2, true); h.setUint16(34, 16, true); w(36, "data"); h.setUint32(40, pcm.length, true);
  const all = new Uint8Array(44 + pcm.length); all.set(new Uint8Array(h.buffer), 0); all.set(pcm, 44);
  let s = ""; for (let i = 0; i < all.length; i += 0x8000) s += String.fromCharCode(...all.subarray(i, i + 0x8000));
  return btoa(s);
}

/* расшифровка записи голоса, если браузер сам не умеет: Gemini, потом Groq Whisper */
export async function vaTranscribe({ keys, audio, mime, fetchFn = fetch }) {
  if (keys.gemini) {
    try {
      const g = await vaGemini(keys.gemini, VA_PROVIDERS.gemini.model, "Расшифруй запись дословно по-русски. Верни только текст, без пояснений.", [{ role: "user", parts: [
        { inlineData: { mimeType: String(mime || "audio/webm").split(";")[0], data: audio } },
      ] }], fetchFn, undefined, false);
      const t = String(g.text || "").trim();
      if (t) return t.slice(0, 1000);
    } catch { /* следующий */ }
  }
  if (keys.groq) {
    try {
      const bin = Uint8Array.from(atob(audio), (c) => c.charCodeAt(0));
      const fd = new FormData();
      fd.append("file", new Blob([bin], { type: mime || "audio/webm" }), "voice.webm");
      fd.append("model", "whisper-large-v3"); fd.append("language", "ru");
      const r = await fetchFn("https://api.groq.com/openai/v1/audio/transcriptions", { method: "POST", headers: { Authorization: "Bearer " + keys.groq }, body: fd });
      if (r.ok) { const d = await r.json(); if (d && d.text) return String(d.text).trim().slice(0, 1000); }
    } catch { /* нет */ }
  }
  return "";
}

/* статьи родных: без «Реализации», «Машина» → «Транспорт» (как в приложении) */
export function vaRelCats(cats) {
  const out = [];
  (cats || []).forEach((c) => { if (/реализ/i.test(c)) return; const k = c === "Машина" ? "Транспорт" : c; if (!out.includes(k)) out.push(k); });
  if (!out.includes("Транспорт")) out.splice(Math.max(0, out.indexOf("Такси")), 0, "Транспорт");
  return out;
}

/* проверка ключей без трат: только список моделей / сведения о ключе. Ключи не возвращаются. */
const VA_CHECK = {
  gemini: (k) => ["https://generativelanguage.googleapis.com/v1beta/models?pageSize=1", { "x-goog-api-key": k }],
  groq: (k) => ["https://api.groq.com/openai/v1/models", { Authorization: "Bearer " + k }],
  cerebras: (k) => ["https://api.cerebras.ai/v1/models", { Authorization: "Bearer " + k }],
  mistral: (k) => ["https://api.mistral.ai/v1/models", { Authorization: "Bearer " + k }],
  openrouter: (k) => ["https://openrouter.ai/api/v1/key", { Authorization: "Bearer " + k }],
  openai: (k) => ["https://api.openai.com/v1/models", { Authorization: "Bearer " + k }],
};
export async function vaCheckKeys(keys, fetchFn = fetch) {
  const out = {};
  await Promise.all(Object.keys(keys || {}).filter((p) => VA_CHECK[p]).map(async (p) => {
    const ac = new AbortController(); const tm = setTimeout(() => ac.abort(), 8000);
    try {
      const [url, headers] = VA_CHECK[p](keys[p]);
      const r = await fetchFn(url, { headers, signal: ac.signal });
      out[p] = r.ok ? { ok: true, why: "работает" }
        : r.status === 401 || r.status === 403 ? { ok: false, why: "ключ не принят" }
        : r.status === 429 ? { ok: true, why: "работает, но сейчас лимит" }
        : { ok: false, why: "не проверился (код " + r.status + ")" };
    } catch (e) {
      out[p] = { ok: false, why: e && e.name === "AbortError" ? "не ответил за 8 секунд" : "нет связи" };
    } finally { clearTimeout(tm); }
  }));
  return out;
}
