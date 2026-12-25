// ai-assistant (feature 8, 22 Dec 2026): the decisions, kept free of Deno / Supabase so they can be tested
// anywhere (tests/ai_assistant.test.mjs). index.ts wires them to the real services.
//
// A tutor asks for a draft of a lesson plan, a game or test, homework or an explanation. Only what the tutor
// typed goes to the provider (subject, school year, topic, notes, length or number of questions), with names,
// phone numbers, e-mails, links and @handles taken out first. The names taken out are the tutor's own and those
// of the tutor's students (from the database). Nothing about a student is ever sent. The draft comes back to the
// tutor only; nothing is saved here and nothing reaches a student until the tutor saves and sends it.
//
// Providers: DeepSeek (OpenAI-style chat API) or Google Gemini, chosen in the dashboard (ai_assistant_provider).

export const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export const KINDS = ["plan", "quiz", "homework", "explain"] as const;
export type Kind = (typeof KINDS)[number];
export const QTYPES = ["mc", "tf", "match", "fix"] as const;
export const MAX_TOPIC = 200;
export const MAX_NOTES = 1000;
export const MAX_TOKENS = 8000; // the answer (and the model's own checking); the database holds a running draft at this cost
const MODEL_RE = /^[a-z0-9][a-z0-9.\-]{2,60}$/;
// Build 107 (1): Gemini 3.8 Flash, Google's strongest Flash model with a free tier (3.5 Flash-Lite got fractions wrong)
export const GEMINI_DEFAULT = "gemini-3.8-flash";

export type Start = {
  error?: string;
  log_id?: string;
  provider?: string;
  model?: string;
  max_tokens?: number;
  names?: { tutor?: string | null; students?: string[] };
  tries_left?: number;
};

export type Ask = {
  kind: Kind;
  ar: boolean;
  subject: string;
  grade: number | null;
  topic: string;
  notes: string;
  minutes: number; // plan
  count: number; // quiz
  types: string[]; // quiz
};

export type Usage = { tokensIn: number; tokensOut: number };

export type Deps = {
  keys: { deepseek?: string; gemini?: string }; // Supabase secrets DEEPSEEK_API_KEY / GEMINI_API_KEY
  fetch: typeof fetch;
  userId: (jwt: string) => Promise<string | null>;
  start: (uid: string, kind: string) => Promise<Start>; // ai_assist_start (service role)
  finish: (log: string, error: string | null, usage: Usage) => Promise<void>; // ai_assist_finish
  timeoutMs?: number;
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const str = (v: unknown) => (typeof v === "string" ? v : typeof v === "number" ? String(v) : "");
const cut = (s: string, n: number) => ([...s].length > n ? [...s].slice(0, n).join("").trimEnd() : s);
const clean = (v: unknown, n: number) => cut(str(v).replace(/\r/g, "").trim(), n);

/** Who to take out of the text: the tutor (written as «المعلم») and the tutor's students («الطالب»). */
export type Names = { tutor?: string | null; students?: string[] };

/** Takes names, phone numbers, e-mails, links and @handles out of [text]. With [parts] false only whole names
 * are taken out: used on the model's answer, which never saw the names, so a first name that is also an ordinary
 * word (نور, أمل) stays in a physics or reading answer. */
export function scrub(text: string, names: Names = {}, ar = true, parts = true): string {
  let t = String(text ?? "");
  t = t.replace(/\b(?:https?:\/\/|www\.)\S+/gi, ar ? "[رابط]" : "[link]");
  t = t.replace(/[\p{L}\p{N}._%+\-]+@[\p{L}\p{N}.\-]+\.[\p{L}]{2,}/gu, ar ? "[بريد]" : "[email]");
  t = t.replace(/(?<![\p{L}\p{N}])@[\p{L}\p{N}_.]{2,}/gu, ar ? "[حساب]" : "[account]");
  // 7 or more digits (Latin, Arabic-Indic or Persian), with spaces, dashes, dots, brackets or a plus between them
  t = t.replace(/\+?[0-9٠-٩۰-۹](?:[\s\-.()]*[0-9٠-٩۰-۹]){6,}/g, ar ? "[رقم]" : "[number]");
  // whole names first, then each part of 3 letters or more (with Arabic و / ف and ب / ل / ك stuck to its front)
  const swap = new Map<string, string>();
  const add = (full: unknown, as: string) => {
    const f = String(full ?? "").trim();
    for (const p of [f, ...(parts ? f.split(/\s+/) : [])]) if ([...p].length >= 3 && !swap.has(p)) swap.set(p, as);
  };
  add(names.tutor, ar ? "المعلم" : "the tutor");
  for (const n of Array.isArray(names.students) ? names.students : []) add(n, ar ? "الطالب" : "the student");
  for (const p of [...swap.keys()].sort((a, b) => b.length - a.length)) {
    const re = new RegExp(`(?<![\\p{L}\\p{N}])([وف]?[بلك]?)${esc(p)}(?![\\p{L}\\p{N}])`, "giu");
    // ل before «ال» becomes «لل» (لليان → للطالب)
    t = t.replace(re, (_m, pre: string) => {
      const as = swap.get(p)!;
      return pre.endsWith("ل") && as.startsWith("ال") ? pre.slice(0, -1) + "ل" + as.slice(1) : pre + as;
    });
  }
  return t;
}

/** The names to take out, as the database gave them. */
export function namesOf(s: Start): Names {
  const n = s.names ?? {};
  return { tutor: n.tutor ?? "", students: (Array.isArray(n.students) ? n.students : []).map((x) => String(x ?? "")).filter((x) => x.trim()) };
}

/** The tutor's request, checked. Null = not a request we can answer. */
export function readAsk(body: Record<string, unknown>): Ask | null {
  const kind = str(body.kind) as Kind;
  if (!KINDS.includes(kind)) return null;
  const topic = clean(body.topic, MAX_TOPIC);
  if (!topic) return null;
  const g = Number(body.grade);
  const m = Number(body.minutes);
  const c = Number(body.count);
  const types = (Array.isArray(body.types) ? body.types : []).map(str).filter((x) => (QTYPES as readonly string[]).includes(x));
  return {
    kind,
    ar: body.lang !== "en",
    subject: clean(body.subject, 60),
    grade: Number.isInteger(g) && g >= 1 && g <= 12 ? g : null,
    topic,
    notes: clean(body.notes, MAX_NOTES),
    minutes: Number.isFinite(m) ? Math.min(180, Math.max(15, Math.round(m))) : 60,
    count: Number.isFinite(c) ? Math.min(15, Math.max(3, Math.round(c))) : 8,
    types: types.length ? [...new Set(types)] : ["mc", "tf"],
  };
}

const AR_GRADES = ["الأول", "الثاني", "الثالث", "الرابع", "الخامس", "السادس", "السابع", "الثامن", "التاسع"];
export function gradeText(g: number | null, ar: boolean): string {
  if (!g) return "";
  if (!ar) return g === 12 ? "Grade 12 (baccalaureate)" : `Grade ${g}`;
  if (g <= 9) return `الصف ${AR_GRADES[g - 1]}`;
  return g === 10 ? "الأول الثانوي" : g === 11 ? "الثاني الثانوي" : "البكالوريا";
}

const QT_AR: Record<string, string> = { mc: "اختيار من متعدد (mc)", tf: "صح أو خطأ (tf)", match: "توصيل (match)", fix: "اكتشف الخطأ (fix)" };
const QT_EN: Record<string, string> = { mc: "multiple choice (mc)", tf: "true or false (tf)", match: "matching (match)", fix: "spot the mistake (fix)" };

/** The prompt: only what the tutor typed, with names and contacts taken out. */
export function buildPrompt(a: Ask, names: Names): { system: string; user: string } {
  const ar = a.ar;
  const lines: string[] = [];
  if (a.subject) lines.push(`${ar ? "المادة" : "Subject"}: ${scrub(a.subject, names, ar)}`);
  const g = gradeText(a.grade, ar);
  if (g) lines.push(`${ar ? "الصف" : "School year"}: ${g}`);
  lines.push(`${ar ? "الموضوع" : "Topic"}: ${scrub(a.topic, names, ar)}`);
  if (a.notes) lines.push(`${ar ? "ملاحظات المعلّم" : "The tutor's notes"}:\n${scrub(a.notes, names, ar)}`);

  const common = ar
    ? "أنت مساعد لمعلّم خصوصي في سوريا يدرّس وفق المنهاج السوري. تكتب مسودة يراجعها المعلّم ويعدّلها قبل أن يراها أي طالب. " +
      "اكتب بالعربية الفصحى البسيطة المناسبة لعمر الصف. كن دقيقاً علمياً؛ إن لم تكن متأكداً من معلومة فلا تكتبها. " +
      "لا تذكر أسماء أشخاص ولا أرقام هواتف ولا روابط. " +
      "قبل أن تجيب راجع بنفسك كل معلومة وكل عملية حسابية خطوة بخطوة، وصحّح أي خطأ. " +
      "أجب بكائن JSON واحد فقط، بلا أي نص قبله أو بعده، وبلا Markdown."
    : "You help a private tutor in Syria who teaches the Syrian curriculum. You write a draft the tutor reviews and edits before any student sees it. " +
      "Write in plain English suited to the school year. Be accurate; leave out anything you are not sure of. " +
      "Never include people's names, phone numbers or links. " +
      "Before you answer, re-check every fact and every calculation yourself, step by step, and fix any mistake. " +
      "Answer with one JSON object only, no text before or after it, no Markdown.";
  let task = "";
  switch (a.kind) {
    case "plan":
      task = ar
        ? `اكتب خطة درس مدتها نحو ${a.minutes} دقيقة، من 3 إلى 8 خطوات بوقت لكل خطوة (مجموع الدقائق قريب من ${a.minutes}). ` +
          'الشكل: {"title": "اسم الخطة (حتى 80 حرفاً)", "steps": [{"title": "ما يفعله المعلم والطالب في هذه الخطوة (حتى 110 حروف)", "min": عدد الدقائق}]}'
        : `Write a lesson plan of about ${a.minutes} minutes, 3 to 8 timed steps (the minutes add up to about ${a.minutes}). ` +
          'Shape: {"title": "plan name (up to 80 letters)", "steps": [{"title": "what the tutor and student do in this step (up to 110 letters)", "min": minutes}]}';
      break;
    case "quiz": {
      const t = a.types.map((x) => (ar ? QT_AR : QT_EN)[x]).join(ar ? "، " : ", ");
      task = ar
        ? `اكتب لعبة من ${a.count} أسئلة من هذه الأنواع فقط: ${t}. لكل سؤال شرح قصير للإجابة في "why". ` +
          'الشكل: {"title": "عنوان اللعبة (حتى 80 حرفاً)", "questions": [ ... ]} حيث كل سؤال واحد من: ' +
          '{"t":"mc","q":"السؤال","choices":["...","...","...","..."],"answer":رقم الخيار الصحيح بدءاً من 0,"why":"..."} ، ' +
          '{"t":"tf","q":"العبارة","answer":true أو false,"why":"..."} ، ' +
          '{"t":"match","q":"وصّل كل عنصر بما يناسبه","pairs":[["يسار","يمين"], ... من 3 إلى 6 أزواج، الأطراف اليمنى كلها مختلفة],"why":"..."} ، ' +
          '{"t":"fix","q":"أين الخطأ في هذا الحل؟","lines":["سطر 1","سطر 2", ... من 3 إلى 6 أسطر، واحد فقط فيه خطأ],"answer":رقم السطر الخاطئ بدءاً من 0,"why":"..."}. ' +
          "اجعل الخيارات قصيرة (حتى 150 حرفاً)، وفي اختيار من متعدد من 3 إلى 4 خيارات وإجابة صحيحة واحدة فقط. " +
          'تحقّق ذاتي إلزامي: لكل سؤال اكتب في الحقل "check" حلّك المختصر خطوة بخطوة (مثلاً 1/2 + 1/3 = 3/6 + 2/6 = 5/6)، ' +
          'ثم تأكد أن "answer" و"why" وكل زوج في التوصيل يطابق هذا الحل تماماً. إن لم تكن متأكداً 100% من إجابة سؤال فاحذف السؤال.'

        : `Write a game of ${a.count} questions of these types only: ${t}. Each has a short explanation of the answer in "why". ` +
          'Shape: {"title": "game title (up to 80 letters)", "questions": [ ... ]} where each question is one of: ' +
          '{"t":"mc","q":"the question","choices":["...","...","...","..."],"answer":index of the right choice from 0,"why":"..."} , ' +
          '{"t":"tf","q":"the statement","answer":true or false,"why":"..."} , ' +
          '{"t":"match","q":"Match each item","pairs":[["left","right"], ... 3 to 6 pairs, all right sides different],"why":"..."} , ' +
          '{"t":"fix","q":"Where is the mistake in this working?","lines":["line 1","line 2", ... 3 to 6 lines, exactly one wrong],"answer":index of the wrong line from 0,"why":"..."}. ' +
          "Keep choices short (up to 150 letters); multiple choice has 3 or 4 choices and exactly one right answer. " +
          'Required self-check: for each question write your own short step-by-step working in a "check" field (e.g. 1/2 + 1/3 = 3/6 + 2/6 = 5/6), ' +
          'then make sure "answer", "why" and every matching pair agree with that working exactly. If you are not 100% sure of an answer, leave the question out.';
      break;
    }
    case "homework":
      task = ar
        ? "اكتب واجباً منزلياً قصيراً يحتاج من 20 إلى 40 دقيقة: تعليمات واضحة ثم من 3 إلى 8 تمارين مرقمة، بلا الحلول. " +
          'الشكل: {"title": "عنوان الواجب (حتى 80 حرفاً)", "details": "نص الواجب، أسطر عادية (حتى 1500 حرف)"}'
        : "Write short homework of 20 to 40 minutes: clear instructions, then 3 to 8 numbered exercises, without the answers. " +
          'Shape: {"title": "homework title (up to 80 letters)", "details": "the homework text, plain lines (up to 1500 letters)"}';
      break;
    case "explain":
      task = ar
        ? "اكتب شرحاً مبسطاً للموضوع يستعمله المعلّم في الدرس: الفكرة الأساسية، مثال محلول خطوة بخطوة، وخطأ شائع وكيف يُتجنّب. " +
          'الشكل: {"title": "عنوان قصير (حتى 80 حرفاً)", "text": "الشرح، أسطر عادية بلا Markdown (حتى 2500 حرف)"}'
        : "Write a simple explanation of the topic for the tutor to use in the lesson: the main idea, one worked example step by step, and one common mistake and how to avoid it. " +
          'Shape: {"title": "short title (up to 80 letters)", "text": "the explanation, plain lines with no Markdown (up to 2500 letters)"}';
      break;
  }
  return { system: `${common}\n${task}`, user: lines.join("\n") };
}

/** The JSON object in a model's answer (also when it came inside ``` fences or with words around it). */
export function parseJsonObject(text: string): Record<string, unknown> | null {
  let t = String(text ?? "").trim();
  const fence = t.match(/```(?:json)?\s*([\s\S]*?)```/i);
  if (fence) t = fence[1].trim();
  const a = t.indexOf("{"), b = t.lastIndexOf("}");
  if (a < 0 || b <= a) return null;
  try {
    const v = JSON.parse(t.slice(a, b + 1));
    return v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

const plain = (s: string) => s.replace(/\*\*|__|`/g, "").replace(/^#+\s*/gm, "").replace(/\n{3,}/g, "\n\n").trim();

/** One question in the app's game format, or null when it breaks the app's rules (QuizQuestion.problem). */
export function cleanQuestion(raw: unknown, allowed: string[], fix: (s: string) => string): Record<string, unknown> | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const t = str(r.t);
  if (!allowed.includes(t)) return null;
  const q = fix(clean(r.q, 600));
  const why = fix(clean(r.why, 600));
  const base: Record<string, unknown> = { t, q, ...(why ? { why } : {}) };
  const idx = (v: unknown) => (typeof v === "number" && Number.isInteger(v) ? v : Number.isInteger(Number(v)) && str(v) !== "" ? Number(v) : -1);
  switch (t) {
    case "mc": {
      if (!q) return null;
      const choices = (Array.isArray(r.choices) ? r.choices : []).map((c) => fix(clean(c, 200))).filter((c) => c);
      const answer = idx(r.answer);
      if (choices.length < 2 || choices.length > 6 || answer < 0 || answer >= choices.length) return null;
      if (new Set(choices).size !== choices.length) return null;
      return { ...base, choices, answer };
    }
    case "tf": {
      if (!q) return null;
      const a = r.answer === true || r.answer === "true" ? true : r.answer === false || r.answer === "false" ? false : null;
      return a === null ? null : { ...base, answer: a };
    }
    case "match": {
      const pairs = (Array.isArray(r.pairs) ? r.pairs : [])
        .filter((p) => Array.isArray(p) && p.length >= 2)
        .map((p) => [fix(clean((p as unknown[])[0], 200)), fix(clean((p as unknown[])[1], 200))])
        .filter((p) => p[0] && p[1]);
      if (pairs.length < 2 || pairs.length > 8) return null;
      if (new Set(pairs.map((p) => p[1])).size !== pairs.length) return null;
      return { ...base, q: q || "", pairs };
    }
    case "fix": {
      if (!q) return null;
      const lines = (Array.isArray(r.lines) ? r.lines : []).map((l) => fix(clean(l, 300))).filter((l) => l);
      const answer = idx(r.answer);
      if (lines.length < 2 || lines.length > 10 || answer < 0 || answer >= lines.length) return null;
      return { ...base, lines, answer };
    }
  }
  return null;
}

/** The model's answer as a draft the app can open, or null when it is unusable. Every text is checked again for
 * contacts and whole names. */
export function draftFrom(kind: Kind, obj: Record<string, unknown> | null, a: Ask, names: Names): Record<string, unknown> | null {
  if (!obj) return null;
  const fix = (s: string) => scrub(s, names, a.ar, false);
  const title = fix(clean(obj.title, 120)) || cut(a.topic, 120);
  switch (kind) {
    case "plan": {
      const steps: { title: string; min: number }[] = [];
      let total = 0;
      for (const s of Array.isArray(obj.steps) ? obj.steps : []) {
        if (!s || typeof s !== "object") continue;
        const t = fix(clean((s as Record<string, unknown>).title, 120));
        const m = Math.round(Number((s as Record<string, unknown>).min));
        if (!t || !Number.isFinite(m)) continue;
        const min = Math.min(180, Math.max(1, m));
        if (steps.length >= 30 || total + min > 600) break;
        steps.push({ title: t, min });
        total += min;
      }
      return steps.length ? { title, steps } : null;
    }
    case "quiz": {
      const questions = (Array.isArray(obj.questions) ? obj.questions : [])
        .map((q) => cleanQuestion(q, a.types, fix))
        .filter((q): q is Record<string, unknown> => q !== null)
        .slice(0, 50);
      return questions.length ? { title, questions } : null;
    }
    case "homework": {
      const details = fix(plain(clean(obj.details, 2000)));
      return details ? { title, details } : null;
    }
    case "explain": {
      const text = fix(plain(clean(obj.text, 4000)));
      return text ? { title, text } : null;
    }
  }
  return null;
}

type Called = { ok: true; text: string; usage: Usage } | { ok: false; code: string; usage: Usage };
const n0 = (v: unknown) => (Number.isFinite(Number(v)) ? Math.max(0, Math.round(Number(v))) : 0);

/** One call to the provider. */
export async function callProvider(
  provider: string, model: string, key: string, p: { system: string; user: string }, maxTokens: number, f: typeof fetch, timeoutMs: number,
): Promise<Called> {
  const none: Usage = { tokensIn: 0, tokensOut: 0 };
  let res: Response;
  try {
    if (provider === "gemini") {
      res = await f(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
        method: "POST",
        headers: { "content-type": "application/json", "x-goog-api-key": key },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: p.system }] },
          contents: [{ role: "user", parts: [{ text: p.user }] }],
          generationConfig: { temperature: 0.3, maxOutputTokens: maxTokens, responseMimeType: "application/json" },
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } else {
      res = await f("https://api.deepseek.com/chat/completions", {
        method: "POST",
        headers: { "content-type": "application/json", authorization: `Bearer ${key}` },
        body: JSON.stringify({
          model,
          messages: [{ role: "system", content: p.system }, { role: "user", content: p.user }],
          response_format: { type: "json_object" },
          max_tokens: maxTokens,
          temperature: 0.5,
          stream: false,
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });
    }
  } catch {
    return { ok: false, code: "unreachable", usage: none };
  }
  if (!res.ok) return { ok: false, code: res.status === 429 ? "busy" : `http_${res.status}`, usage: none };
  let body: Record<string, unknown> = {};
  try {
    body = (await res.json()) ?? {};
  } catch { /* not JSON */ }
  if (provider === "gemini") {
    const u = (body.usageMetadata ?? {}) as Record<string, unknown>;
    const usage = { tokensIn: n0(u.promptTokenCount), tokensOut: n0(u.candidatesTokenCount) + n0(u.thoughtsTokenCount) };
    const parts = ((body as { candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] } }[] })
      .candidates?.[0]?.content?.parts ?? []);
    const text = parts.filter((x) => x && !x.thought && typeof x.text === "string").map((x) => x.text).join("");
    return { ok: true, text, usage };
  }
  const u = (body.usage ?? {}) as Record<string, unknown>;
  const usage = { tokensIn: n0(u.prompt_tokens), tokensOut: n0(u.completion_tokens) };
  const text = str((body as { choices?: { message?: { content?: string } }[] }).choices?.[0]?.message?.content);
  return { ok: true, text, usage };
}

export async function handle(req: Request, d: Deps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json(405, { error: "method" });
  const auth = req.headers.get("authorization") ?? "";
  const jwt = auth.toLowerCase().startsWith("bearer ") ? auth.slice(7).trim() : "";
  const uid = jwt ? await d.userId(jwt) : null;
  if (!uid) return json(401, { error: "sign_in" });

  let body: Record<string, unknown> = {};
  try {
    body = (await req.json()) ?? {};
  } catch { /* empty body */ }
  const a = readAsk(body);
  if (!a) return json(400, { error: "bad_request" });
  // No key at all yet: the feature is not set up. Nothing is counted and nothing is sent.
  if (!d.keys.deepseek && !d.keys.gemini) return json(503, { error: "not_configured" });

  const s = await d.start(uid, a.kind);
  if (s.error || !s.log_id) {
    const code = s.error ?? "failed";
    const status = code === "bad_request" ? 400 : code === "daily_limit" || code === "budget_limit" ? 429
      : code === "off" || code === "not_tutor" || code === "not_chosen" ? 403 : 409;
    return json(status, { error: code });
  }
  const provider = s.provider === "gemini" ? "gemini" : "deepseek";
  const key = (provider === "gemini" ? d.keys.gemini : d.keys.deepseek) ?? "";
  if (!key) {
    await d.finish(s.log_id, "not_configured", { tokensIn: 0, tokensOut: 0 }); // the database drops the row
    return json(503, { error: "not_configured" });
  }
  const model = MODEL_RE.test(String(s.model ?? "")) ? String(s.model) : provider === "gemini" ? GEMINI_DEFAULT : "deepseek-flash";
  const maxTokens = Math.min(MAX_TOKENS, Math.max(500, Number(s.max_tokens) || MAX_TOKENS));
  const names = namesOf(s);
  const prompt = buildPrompt(a, names);
  const r = await callProvider(provider, model, key, prompt, maxTokens, d.fetch, d.timeoutMs ?? 60000);
  if (!r.ok) {
    await d.finish(s.log_id, r.code, r.usage);
    return json(r.code === "busy" ? 429 : 502, { error: r.code === "busy" ? "busy" : "ai_failed" });
  }
  const draft = draftFrom(a.kind, parseJsonObject(r.text), a, names);
  if (!draft) {
    await d.finish(s.log_id, "bad_answer", r.usage);
    return json(502, { error: "ai_failed" });
  }
  await d.finish(s.log_id, null, r.usage);
  return json(200, { kind: a.kind, draft, tries_left: Math.max(0, Number(s.tries_left ?? 0)) });
}
