// Tests for the ai-lesson-draft edge function's decisions, with a fake Gemini and a fake database.
// Run: node --experimental-strip-types tests/ai_lesson_draft.test.mjs   (Node 22.6+; part of tests/run.sh)
import { handle, scrub, buildPrompt, draftFrom, DEFAULT_MODEL, MAX_DRAFT } from "../supabase/functions/ai-lesson-draft/logic.ts";

let failed = 0;
const ok = (cond, label) => {
  if (cond) console.log("ok   " + label);
  else { failed++; console.log("FAIL " + label); }
};

const LESSON = "11111111-2222-4333-8444-555555555555";
const START = {
  log_id: "log-1",
  model: "gemini-3.5-flash-lite",
  subject_ar: "رياضيات", subject_en: "Maths",
  level_ar: "الصف التاسع", level_en: "Grade 9",
  minutes: 60,
  participation: { tutor_talk_sec: 600, student_talk_sec: 400, student_board: 4, student_chars: 80 },
  notes: "سارة حلّت الكسور. رقم سارة 0944 123 456 وبريدها sara@mail.com",
  plan: [{ title: "مراجعة الكسور مع سارة", min: 10, done: true }, { title: "تمارين", min: 20, done: false }],
  names: { student: "سارة الأحمد", tutor: "Omar Haddad" },
  tries_left: 2,
};
const GEMINI_OK = { candidates: [{ content: { parts: [{ text: "**ما درسناه:** الكسور.\nأداء جيد." }] } }] };

function deps(over = {}) {
  const calls = { fetch: [], start: [], finish: [] };
  const d = {
    apiKey: "test-key",
    fetch: async (url, init) => {
      calls.fetch.push({ url, init, body: JSON.parse(init.body) });
      return new Response(JSON.stringify(GEMINI_OK), { status: 200 });
    },
    userId: async (jwt) => (jwt === "good.jwt" ? "user-1" : null),
    start: async (uid, lesson) => { calls.start.push({ uid, lesson }); return { ...START }; },
    finish: async (log, draft, error) => { calls.finish.push({ log, draft, error }); },
    ...over,
  };
  return { d, calls };
}
const post = (body, jwt = "good.jwt") =>
  new Request("https://x/functions/v1/ai-lesson-draft", {
    method: "POST",
    headers: { authorization: `Bearer ${jwt}`, "content-type": "application/json" },
    body: JSON.stringify(body),
  });

// scrub
{
  const t = scrub("سارة وسارة الأحمد ولسارة: 0944-123-456 ، +963 944 123 456 ، ٠٩٤٤١٢٣٤٥٦ sara@mail.com https://x.co/a @sara_1 Omar", { student: "سارة الأحمد", tutor: "Omar Haddad" });
  ok(!/سارة|الأحمد/.test(t), "scrub removes the student's name, also with و / ل stuck to it");
  ok(!/Omar/.test(t) && t.includes("المعلم"), "scrub replaces the tutor's name with «المعلم»");
  ok(!/\d{3}|[٠-٩]{3}/.test(t), "scrub removes phone numbers in Latin and Arabic digits");
  ok(!t.includes("@") && !t.includes("http"), "scrub removes e-mails, links and @handles");
  ok(scrub("Ahmad solved 3 of 5 sums on page 12.", { student: "Ahmad Ali" }, false) === "the student solved 3 of 5 sums on page 12.",
    "scrub keeps short numbers and ordinary words");
  ok(scrub("Al wrote well", { student: "Al" }, false) === "Al wrote well", "a name part shorter than 3 letters is left alone (too many false hits)");
}

// prompt
{
  const { system, user } = buildPrompt(START, "الواجب صفحة 12. اتصل بي على 0933111222", true);
  ok(user.includes("رياضيات") && user.includes("الصف التاسع") && user.includes("60 دقيقة"), "the prompt has the subject, level and length");
  ok(user.includes("تحدّث 40%"), "the prompt has the participation share");
  ok(user.includes("(تم)") && user.includes("(لم يتم)"), "the prompt has the plan steps and whether they were done");
  ok(user.includes("الواجب صفحة 12"), "the prompt has the tutor's quick points");
  ok(!/سارة|الأحمد|Omar|Haddad|0944|0933|sara@/.test(user + system), "no name, phone or e-mail reaches the prompt");
  ok(system.includes("لا تذكر أي اسم") && system.includes("[أكمل هنا]"), "the instructions forbid names and invented facts");
  const en = buildPrompt(START, "", false);
  ok(en.user.includes("Maths") && en.system.includes("plain English"), "English tutors get an English prompt");
}

// Gemini's answer
{
  ok(draftFrom(GEMINI_OK) === "ما درسناه: الكسور.\nأداء جيد.", "the draft is plain text (Markdown marks removed)");
  ok(draftFrom({ candidates: [{ content: { parts: [{ text: "thinking…", thought: true }, { text: "Draft." }] } }] }) === "Draft.",
    "thought parts are left out");
  ok([...draftFrom({ candidates: [{ content: { parts: [{ text: "x".repeat(5000) }] } }] })].length === MAX_DRAFT + 1, "a long answer is cut");
  ok(draftFrom({}) === "", "an empty answer gives an empty draft");
}

// the whole request
{
  const { d, calls } = deps();
  const r = await handle(post({ lesson_id: LESSON, points: "الواجب صفحة 12", lang: "ar" }), d);
  const j = await r.json();
  ok(r.status === 200 && j.draft.startsWith("ما درسناه") && j.tries_left === 2, "a good request returns the draft and the tries left");
  ok(calls.start[0].uid === "user-1" && calls.start[0].lesson === LESSON, "the rules are checked for the signed-in tutor and the lesson");
  ok(calls.fetch[0].url.includes("/models/gemini-3.5-flash-lite:generateContent"), "Gemini is called with the model from the settings");
  ok(calls.fetch[0].init.headers["x-goog-api-key"] === "test-key" && !calls.fetch[0].url.includes("test-key"),
    "the key goes in a header, never in the address");
  ok(!JSON.stringify(calls.fetch[0].body).match(/سارة|Omar|0944|sara@/), "nothing identifying is sent to Gemini");
  ok(calls.finish[0].log === "log-1" && calls.finish[0].draft.startsWith("ما درسناه") && calls.finish[0].error === null,
    "the draft is saved on the lesson");
  ok(!JSON.stringify(j).includes("سارة") && !JSON.stringify(j).includes("names"), "the answer to the app carries only the draft");
}
{
  const { d, calls } = deps({ apiKey: "" });
  const r = await handle(post({ lesson_id: LESSON }), d);
  ok(r.status === 503 && (await r.json()).error === "not_configured" && calls.start.length === 0 && calls.fetch.length === 0,
    "with no key: not_configured, nothing counted, nothing sent");
}
{
  const { d, calls } = deps();
  const r1 = await handle(post({ lesson_id: LESSON }, "bad"), d);
  const r2 = await handle(new Request("https://x/", { method: "POST", body: "{}" }), d);
  ok(r1.status === 401 && r2.status === 401 && calls.start.length === 0, "no signed-in user: refused before anything");
  const r3 = await handle(post({ lesson_id: "not-a-uuid" }), d);
  ok(r3.status === 400 && calls.start.length === 0, "a bad lesson id is refused");
  const r4 = await handle(new Request("https://x/", { method: "GET" }), d);
  ok(r4.status === 405, "only POST");
  const r5 = await handle(new Request("https://x/", { method: "OPTIONS" }), d);
  ok(r5.status === 200 && r5.headers.get("access-control-allow-origin") === "*", "the browser's preflight is answered");
}
for (const [code, status] of [["off", 409], ["consent", 409], ["not_yet", 409], ["not_found", 404], ["daily_limit", 429], ["lesson_limit", 429]]) {
  const { d, calls } = deps({ start: async () => ({ error: code }) });
  const r = await handle(post({ lesson_id: LESSON }), d);
  ok(r.status === status && (await r.json()).error === code && calls.fetch.length === 0 && calls.finish.length === 0,
    `a refusal from the database (${code}) sends nothing to Gemini`);
}
{
  const { d, calls } = deps({ fetch: async () => new Response("{}", { status: 429 }) });
  const r = await handle(post({ lesson_id: LESSON }), d);
  ok(r.status === 429 && (await r.json()).error === "busy" && calls.finish[0].error === "busy" && calls.finish[0].draft === null,
    "Google's own limit: «busy», the try is recorded as failed");
}
{
  const { d, calls } = deps({ fetch: async () => { throw new Error("timeout"); } });
  const r = await handle(post({ lesson_id: LESSON }), d);
  ok(r.status === 502 && (await r.json()).error === "ai_failed" && calls.finish[0].error === "unreachable", "Google not reachable: ai_failed");
}
{
  const { d, calls } = deps({ fetch: async () => new Response(JSON.stringify({ candidates: [] }), { status: 200 }) });
  const r = await handle(post({ lesson_id: LESSON }), d);
  ok(r.status === 502 && calls.finish[0].error === "empty", "an empty answer saves nothing");
}
{
  const { d, calls } = deps({ start: async () => ({ ...START, model: "../evil?x=1" }) });
  await handle(post({ lesson_id: LESSON }), d);
  ok(calls.fetch[0].url.includes(`/models/${DEFAULT_MODEL}:`), "a strange model name in the settings falls back to the default");
}
{
  const { d } = deps({ fetch: async () => new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: "Great work, سارة!" }] } }] }), { status: 200 }) });
  const j = await (await handle(post({ lesson_id: LESSON }), d)).json();
  ok(!j.draft.includes("سارة"), "a name in the answer is taken out too");
}

if (failed) { console.log(`${failed} failed`); process.exit(1); }
