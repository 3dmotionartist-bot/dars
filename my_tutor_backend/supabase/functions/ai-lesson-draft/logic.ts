// ai-lesson-draft: the decisions, kept free of Deno / Supabase so they can be tested anywhere
// (tests/ai_lesson_draft.test.mjs). index.ts wires them to the real services.
//
// Privacy: Gemini's free tier may use what is sent to improve Google's models, so only lesson content goes:
// subject, level, length, participation numbers, the shared notes, the plan and the tutor's quick points.
// The student's and the tutor's names, phone numbers, e-mails, links and @handles are taken out first.

export const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export const DEFAULT_MODEL = "gemini-3.5-flash-lite";
export const MAX_POINTS = 1000; // the tutor's quick points
export const MAX_DRAFT = 1500; // the summary box holds 2000; the draft leaves room for the tutor's own lines
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MODEL_RE = /^[a-z0-9][a-z0-9.\-]{2,60}$/;

export type Start = {
  error?: string;
  log_id?: string;
  model?: string;
  subject_ar?: string | null;
  subject_en?: string | null;
  level_ar?: string | null;
  level_en?: string | null;
  minutes?: number;
  participation?: Record<string, number> | null;
  notes?: string;
  plan?: { title?: string; min?: number; done?: boolean }[];
  names?: { student?: string | null; tutor?: string | null };
  tries_left?: number;
};

export type Deps = {
  apiKey: string; // Supabase secret GEMINI_API_KEY (typed in by the owner); empty = not set up yet
  fetch: typeof fetch;
  userId: (jwt: string) => Promise<string | null>;
  start: (uid: string, lesson: string) => Promise<Start>; // ai_draft_start (service role)
  finish: (log: string, draft: string | null, error: string | null) => Promise<void>; // ai_draft_finish
  timeoutMs?: number;
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/** Takes names, phone numbers, e-mails, links and @handles out of [text]. */
export function scrub(text: string, names: { student?: string | null; tutor?: string | null } = {}, ar = true): string {
  let t = String(text ?? "");
  t = t.replace(/\b(?:https?:\/\/|www\.)\S+/gi, ar ? "[رابط]" : "[link]");
  t = t.replace(/[\p{L}\p{N}._%+\-]+@[\p{L}\p{N}.\-]+\.[\p{L}]{2,}/gu, ar ? "[بريد]" : "[email]");
  t = t.replace(/(?<![\p{L}\p{N}])@[\p{L}\p{N}_.]{2,}/gu, ar ? "[حساب]" : "[account]");
  // 7 or more digits (Latin, Arabic-Indic or Persian), with spaces, dashes, dots, brackets or a plus between them
  t = t.replace(/\+?[0-9٠-٩۰-۹](?:[\s\-.()]*[0-9٠-٩۰-۹]){6,}/g, ar ? "[رقم]" : "[number]");
  const swap = (full: string | null | undefined, as: string) => {
    const parts = String(full ?? "").split(/\s+/).map((p) => p.trim()).filter((p) => [...p].length >= 3);
    // the whole name first, then each part (with Arabic و / ف and ب / ل / ك that may be stuck to its front)
    const list = [String(full ?? "").trim(), ...parts].filter((p) => [...p].length >= 3).sort((a, b) => b.length - a.length);
    for (const p of list) {
      const re = new RegExp(`(?<![\\p{L}\\p{N}])([وف]?[بلك]?)${esc(p)}(?![\\p{L}\\p{N}])`, "giu");
      t = t.replace(re, (_m, pre) => pre + as);
    }
  };
  swap(names.student, ar ? "الطالب" : "the student");
  swap(names.tutor, ar ? "المعلم" : "the tutor");
  return t;
}

const pct = (a: number, b: number) => (a + b > 0 ? Math.round((100 * a) / (a + b)) : 0);

/** The prompt sent to Gemini: lesson content only. */
export function buildPrompt(s: Start, points: string, ar: boolean): { system: string; user: string } {
  const names = s.names ?? {};
  const p = s.participation ?? {};
  const n = (k: string) => Number((p as Record<string, unknown>)[k] ?? 0) || 0;
  const lines: string[] = [];
  const subject = ar ? s.subject_ar ?? s.subject_en : s.subject_en ?? s.subject_ar;
  const level = ar ? s.level_ar ?? s.level_en : s.level_en ?? s.level_ar;
  if (subject) lines.push(`${ar ? "المادة" : "Subject"}: ${subject}`);
  if (level) lines.push(`${ar ? "المرحلة" : "Level"}: ${level}`);
  if (s.minutes) lines.push(`${ar ? "مدة الدرس" : "Lesson length"}: ${s.minutes} ${ar ? "دقيقة" : "minutes"}`);
  const talk = n("tutor_talk_sec") + n("student_talk_sec");
  if (talk > 0 || n("student_board") > 0 || n("student_chars") > 0) {
    lines.push(
      ar
        ? `مشاركة الطالب: تحدّث ${pct(n("student_talk_sec"), n("tutor_talk_sec"))}% من وقت الحديث، أضاف ${n("student_board")} على اللوح، كتب ${n("student_chars")} حرفاً في الملاحظات.`
        : `Student participation: talked ${pct(n("student_talk_sec"), n("tutor_talk_sec"))}% of the talking time, added ${n("student_board")} to the board, typed ${n("student_chars")} letters in the notes.`,
    );
  }
  const plan = (s.plan ?? []).filter((x) => x && String(x.title ?? "").trim());
  if (plan.length) {
    lines.push(ar ? "خطة الدرس:" : "Lesson plan:");
    for (const x of plan.slice(0, 30)) {
      const done = x.done === true ? (ar ? " (تم)" : " (done)") : x.done === false ? (ar ? " (لم يتم)" : " (not done)") : "";
      lines.push(`- ${scrub(String(x.title), names, ar)}${done}`);
    }
  }
  const notes = scrub(String(s.notes ?? "").trim(), names, ar);
  if (notes) lines.push(`${ar ? "الملاحظات المشتركة في الدرس" : "Shared notes from the lesson"}:\n${notes}`);
  const pts = scrub(String(points ?? "").trim().slice(0, MAX_POINTS), names, ar);
  if (pts) lines.push(`${ar ? "نقاط المعلم السريعة" : "The tutor's quick points"}:\n${pts}`);

  const system = ar
    ? "أنت تساعد معلماً خصوصياً في كتابة مسودة قصيرة لتقرير الدرس تصل إلى الطالب وولي أمره بعد أن يراجعها المعلم ويعدّلها. " +
      "اكتب بالعربية الفصحى البسيطة، بنص عادي بلا تنسيق Markdown، في 60 إلى 140 كلمة، بهذه الأجزاء: ما درسناه، كيف كان أداء الطالب ومشاركته، الواجب أو الخطوة القادمة. " +
      "استعمل كلمة «الطالب» ولا تذكر أي اسم. لا تخترع معلومة غير موجودة في المعطيات؛ إن نقص شيء (مثل الواجب) فاكتب مكانه [أكمل هنا]. كن لطيفاً ومشجعاً وصادقاً."
    : "You help a private tutor write a short draft of a lesson report that goes to the student and parent after the tutor reviews and edits it. " +
      "Write in plain English, plain text with no Markdown, 60 to 140 words, in these parts: what we covered, how the student did and took part, homework or the next step. " +
      "Say 'the student' and never use a name. Do not invent anything that is not in the input; if something is missing (such as homework), write [fill in here]. Be kind, encouraging and honest.";
  return { system, user: lines.join("\n") || (ar ? "لا توجد معطيات عن الدرس." : "No lesson details.") };
}

/** Gemini's answer → plain text: the parts joined, Markdown marks removed, cut to MAX_DRAFT. */
export function draftFrom(body: unknown): string {
  const parts = (body as { candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] } }[] })
    ?.candidates?.[0]?.content?.parts ?? [];
  let t = parts.filter((p) => p && !p.thought && typeof p.text === "string").map((p) => p.text).join("").trim();
  t = t.replace(/\*\*|__|`/g, "").replace(/^#+\s*/gm, "").replace(/\n{3,}/g, "\n\n").trim();
  return [...t].length > MAX_DRAFT ? [...t].slice(0, MAX_DRAFT).join("").trimEnd() + "…" : t;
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
  const lesson = String(body.lesson_id ?? "");
  if (!UUID_RE.test(lesson)) return json(400, { error: "bad_request" });
  const ar = body.lang !== "en";
  const points = String(body.points ?? "").slice(0, MAX_POINTS);

  // No key yet: the feature is not set up. Nothing is counted and nothing is sent.
  if (!d.apiKey) return json(503, { error: "not_configured" });

  const s = await d.start(uid, lesson);
  if (s.error || !s.log_id) {
    const code = s.error ?? "failed";
    const status = code === "not_found" ? 404 : code === "daily_limit" || code === "lesson_limit" ? 429 : 409;
    return json(status, { error: code });
  }

  const model = MODEL_RE.test(String(s.model ?? "")) ? String(s.model) : DEFAULT_MODEL;
  const { system, user } = buildPrompt(s, points, ar);
  let res: Response;
  try {
    res = await d.fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
      method: "POST",
      headers: { "content-type": "application/json", "x-goog-api-key": d.apiKey },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: system }] },
        contents: [{ role: "user", parts: [{ text: user }] }],
        generationConfig: { temperature: 0.4, maxOutputTokens: 4096 },
      }),
      signal: AbortSignal.timeout(d.timeoutMs ?? 30000),
    });
  } catch {
    await d.finish(s.log_id, null, "unreachable");
    return json(502, { error: "ai_failed" });
  }
  if (!res.ok) {
    const code = res.status === 429 ? "busy" : `http_${res.status}`;
    await d.finish(s.log_id, null, code);
    return json(res.status === 429 ? 429 : 502, { error: res.status === 429 ? "busy" : "ai_failed" });
  }
  let draft = "";
  try {
    draft = draftFrom(await res.json());
  } catch { /* not JSON */ }
  // the model never saw the names, but scrub its answer too in case the notes spelled one in a way we missed
  draft = scrub(draft, s.names ?? {}, ar).trim();
  if (!draft) {
    await d.finish(s.log_id, null, "empty");
    return json(502, { error: "ai_failed" });
  }
  await d.finish(s.log_id, draft, null);
  return json(200, { draft, tries_left: Math.max(0, Number(s.tries_left ?? 0)) });
}
