// Tests for the ai-assistant edge function's decisions (feature 8), with fake providers and a fake database.
// Run: node --experimental-strip-types tests/ai_assistant.test.mjs   (Node 22.6+; part of tests/run.sh)
import {
  handle, scrub, readAsk, buildPrompt, parseJsonObject, cleanQuestion, draftFrom, namesOf, gradeText, MAX_TOKENS, GEMINI_DEFAULT,
} from "../supabase/functions/ai-assistant/logic.ts";

let failed = 0;
const ok = (cond, label) => {
  if (cond) console.log("ok   " + label);
  else { failed++; console.log("FAIL " + label); }
};

const START = {
  log_id: "log-1",
  provider: "deepseek",
  model: "deepseek-flash",
  max_tokens: 8000,
  names: { tutor: "سامر الحلبي", students: ["ليان العلي", "Rami Haddad"] },
  tries_left: 19,
};
const QUIZ = {
  title: "الكسور",
  questions: [
    { t: "mc", q: "كم يساوي 1/2 + 1/4؟", choices: ["3/4", "2/6", "1/6"], answer: 0, why: "نوحّد المقامات." },
    { t: "tf", q: "1/3 أكبر من 1/2", answer: false, why: "كلما كبر المقام صغر الكسر." },
    { t: "match", q: "وصّل", pairs: [["1/2", "0.5"], ["1/4", "0.25"], ["3/4", "0.75"]] },
    { t: "fix", q: "أين الخطأ؟", lines: ["1/2 + 1/3", "= 2/5", "لأننا جمعنا البسط والمقام"], answer: 1, why: "لا نجمع المقامات." },
    { t: "mc", q: "سؤال بلا إجابة صحيحة", choices: ["أ", "ب"], answer: 5 },
    { t: "essay", q: "نوع غير معروف" },
  ],
};
const dsBody = (obj, usage = { prompt_tokens: 300, completion_tokens: 900 }) =>
  JSON.stringify({ choices: [{ message: { content: typeof obj === "string" ? obj : JSON.stringify(obj) } }], usage });

function deps(over = {}, reply = dsBody(QUIZ)) {
  const calls = { fetch: [], start: [], finish: [] };
  const d = {
    keys: { deepseek: "ds-key", gemini: "" },
    fetch: async (url, init) => {
      calls.fetch.push({ url, init, body: JSON.parse(init.body) });
      return new Response(reply, { status: 200 });
    },
    userId: async (jwt) => (jwt === "good.jwt" ? "user-1" : null),
    start: async (uid, kind) => { calls.start.push({ uid, kind }); return { ...START }; },
    finish: async (log, error, usage) => { calls.finish.push({ log, error, usage }); },
    ...over,
  };
  return { d, calls };
}
const req = (body, jwt = "good.jwt", method = "POST") =>
  new Request("https://x/functions/v1/ai-assistant", {
    method,
    headers: { authorization: jwt ? `Bearer ${jwt}` : "", "content-type": "application/json" },
    body: method === "POST" ? JSON.stringify(body) : undefined,
  });
const ASK = { kind: "quiz", lang: "ar", subject: "رياضيات", grade: 7, topic: "جمع الكسور مع ليان", notes: "اتصل بي 0944 123 456 أو sami@mail.com", count: 5, types: ["mc", "tf", "match", "fix"] };

// ---------------------------------------------------------------- scrub
const names = { tutor: "سامر الحلبي", students: ["ليان العلي", "نور"] };
ok(scrub("درس مع ليان العلي ولليان واجب", names) === "درس مع الطالب وللطالب واجب", "a student's whole name and her first name with ل stuck on: «الطالب»");
ok(scrub("أنا سامر", names) === "أنا المعلم", "the tutor's own name: «المعلم»");
ok(scrub("رقمي 0944-123-456 و٠٩٤٤١٢٣٤٥٦", names) === "رقمي [رقم] و[رقم]", "phone numbers in Latin and Arabic digits");
ok(scrub("x@y.com https://a.b/c @handle", {}, false) === "[email] [link] [account]", "e-mails, links and @handles (English)");
ok(scrub("انكسار النور", names, true, false) === "انكسار النور", "on the answer, a first name that is also a word stays (whole names only)");
ok(scrub("ليان العلي", names, true, false) === "الطالب", "…but a whole name is still taken out of the answer");
ok(namesOf({ names: { tutor: null, students: ["a", null, " ", "Bob"] } }).students.join() === "a,Bob", "names from the database: empty ones dropped");

// ---------------------------------------------------------------- readAsk
ok(readAsk({ kind: "poem", topic: "x" }) === null && readAsk({ kind: "plan", topic: "   " }) === null, "an unknown kind or an empty topic is not a request");
const a1 = readAsk({ kind: "plan", topic: "x".repeat(500), grade: 13, minutes: 999, notes: "n".repeat(5000) });
ok(a1.topic.length === 200 && a1.notes.length === 1000 && a1.grade === null && a1.minutes === 180, "topic cut to 200, notes to 1000, a wrong year dropped, minutes at most 180");
const a2 = readAsk({ kind: "quiz", topic: "t", count: 99, types: ["mc", "essay", "mc"] });
ok(a2.count === 15 && a2.types.join() === "mc" && a2.ar, "quiz: 15 questions at most, unknown types dropped, Arabic by default");
ok(readAsk({ kind: "quiz", topic: "t" }).types.join() === "mc,tf" && readAsk({ kind: "quiz", topic: "t", count: 1 }).count === 3, "no types: multiple choice and true/false; at least 3 questions");
ok(gradeText(12, true) === "البكالوريا" && gradeText(7, true) === "الصف السابع" && gradeText(10, false) === "Grade 10", "school year names");

// ---------------------------------------------------------------- prompt
const p = buildPrompt(readAsk(ASK), START.names);
ok(!/ليان|سامر|0944|sami@/.test(p.system + p.user), "the prompt holds no names, numbers or e-mails");
ok(p.user.includes("جمع الكسور مع الطالب") && p.user.includes("الصف السابع") && p.user.includes("رياضيات"), "…but the topic, the year and the subject");
ok(/"t":"fix"/.test(p.system) && /5 أسئلة|من 5/.test(p.system) && /JSON/.test(p.system), "the quiz prompt asks for 5 questions in the app's format, as JSON");
for (const k of ["plan", "homework", "explain"]) {
  const q = buildPrompt(readAsk({ kind: k, topic: "fractions", lang: "en" }), {});
  ok(/JSON/.test(q.system) && q.user.includes("Topic: fractions") && /Syrian curriculum/.test(q.system), `the ${k} prompt in English`);
}

// ---------------------------------------------------------------- answers
ok(parseJsonObject("```json\n{\"a\":1}\n```").a === 1 && parseJsonObject("Here: {\"a\":2} done").a === 2 && parseJsonObject("[1]") === null && parseJsonObject("{bad") === null,
  "the JSON object is found inside fences or words; anything else is null");
const id = (s) => s;
ok(cleanQuestion({ t: "mc", q: "q", choices: ["a", "a"], answer: 0 }, ["mc"], id) === null, "multiple choice with the same choice twice is dropped");
ok(cleanQuestion({ t: "mc", q: "q", choices: ["a", "b"], answer: "1" }, ["mc"], id).answer === 1, "an answer index written as text is read");
ok(cleanQuestion({ t: "tf", q: "q", answer: "maybe" }, ["tf"], id) === null, "true/false without true or false is dropped");
ok(cleanQuestion({ t: "match", pairs: [["a", "x"], ["b", "x"]] }, ["match"], id) === null, "matching with two equal right sides is dropped");
ok(cleanQuestion({ t: "fix", q: "q", lines: ["a"], answer: 0 }, ["fix"], id) === null, "spot the mistake needs 2 lines or more");
ok(cleanQuestion({ t: "tf", q: "q", answer: true }, ["mc"], id) === null, "a type the tutor didn't ask for is dropped");
const qz = draftFrom("quiz", QUIZ, readAsk(ASK), START.names);
ok(qz.title === "الكسور" && qz.questions.length === 4 && qz.questions.map((q) => q.t).join() === "mc,tf,match,fix", "a quiz draft keeps the 4 good questions and drops the broken ones");
const pl = draftFrom("plan", { title: "", steps: [{ title: "مراجعة", min: 10 }, { title: "", min: 5 }, { title: "شرح", min: 999 }, { title: "تمارين", min: 590 }] }, readAsk({ kind: "plan", topic: "الكسور" }), {});
ok(pl.title === "الكسور" && pl.steps.length === 3 && pl.steps[1].min === 180 && pl.steps[2].min === 180, "a plan: no title → the topic; empty steps dropped; 180 min a step at most");
const long = draftFrom("plan", { steps: Array.from({ length: 40 }, (_, i) => ({ title: "s" + i, min: 100 })) }, readAsk({ kind: "plan", topic: "t" }), {});
ok(long.steps.length === 6, "…and 10 hours (600 minutes) in all at most");
ok(draftFrom("homework", { title: "واجب", details: "**حلّ** التمارين" }, readAsk({ kind: "homework", topic: "t" }), {}).details === "حلّ التمارين", "homework: Markdown marks removed");
ok(draftFrom("explain", { title: "x" }, readAsk({ kind: "explain", topic: "t" }), {}) === null && draftFrom("quiz", { questions: [] }, readAsk(ASK), {}) === null,
  "an answer with nothing usable is no draft");

// ---------------------------------------------------------------- handle
{
  const { d } = deps();
  ok((await handle(new Request("https://x", { method: "OPTIONS" }), d)).status === 200, "OPTIONS answers for the browser");
  ok((await handle(req(ASK, "", "GET"), d)).status === 405, "GET is refused");
  ok((await handle(req(ASK, "bad.jwt"), d)).status === 401, "a bad sign-in is refused");
  ok((await handle(req({ kind: "quiz" }), d)).status === 400, "no topic: bad request");
}
{
  const { d, calls } = deps({ keys: { deepseek: "", gemini: "" } });
  const r = await handle(req(ASK), d);
  ok(r.status === 503 && (await r.json()).error === "not_configured" && calls.start.length === 0, "no key at all: not set up, nothing counted");
}
for (const [code, status] of [["off", 403], ["not_chosen", 403], ["not_tutor", 403], ["daily_limit", 429], ["budget_limit", 429]]) {
  const { d, calls } = deps({ start: async () => ({ error: code }) });
  const r = await handle(req(ASK), d);
  ok(r.status === status && (await r.json()).error === code && calls.fetch.length === 0, `the database says ${code}: ${status}, nothing sent`);
}
{
  const { d, calls } = deps({ start: async () => ({ ...START, provider: "gemini", model: "gemini-3.8-flash" }) });
  const r = await handle(req(ASK), d);
  ok(r.status === 503 && calls.finish[0].error === "not_configured" && calls.fetch.length === 0, "Gemini chosen but only a DeepSeek key: not set up, the row is dropped");
}
{
  const { d, calls } = deps();
  const r = await handle(req(ASK), d);
  const b = await r.json();
  const sent = calls.fetch[0];
  ok(r.status === 200 && b.kind === "quiz" && b.draft.questions.length === 4 && b.tries_left === 19, "DeepSeek: the quiz draft comes back with the tries left");
  ok(sent.url === "https://api.deepseek.com/chat/completions" && sent.init.headers.authorization === "Bearer ds-key" && sent.body.model === "deepseek-flash"
     && sent.body.response_format.type === "json_object" && sent.body.max_tokens === MAX_TOKENS, "…asked of DeepSeek's chat API in JSON mode, with the key in the header only");
  ok(!/ليان|سامر|0944|sami@/.test(JSON.stringify(sent.body)), "…and nothing sent holds a name, a number or an e-mail");
  ok(calls.start[0].kind === "quiz" && calls.finish[0].error === null && calls.finish[0].usage.tokensIn === 300 && calls.finish[0].usage.tokensOut === 900,
    "…the database records the tokens (for the cost)");
}
{
  const GEM = { candidates: [{ content: { parts: [{ text: "thinking", thought: true }, { text: JSON.stringify({ title: "خطة", steps: [{ title: "مراجعة", min: 10 }] }) }] } }],
    usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 50, thoughtsTokenCount: 25 } };
  const { d, calls } = deps({ keys: { deepseek: "", gemini: "g-key" }, start: async () => ({ ...START, provider: "gemini", model: "gemini-3.8-flash" }) }, JSON.stringify(GEM));
  const r = await handle(req({ kind: "plan", topic: "الكسور" }), d);
  const b = await r.json();
  ok(r.status === 200 && b.draft.steps[0].title === "مراجعة", "Gemini: a plan draft (thinking parts skipped)");
  ok(calls.fetch[0].url.endsWith("/gemini-3.8-flash:generateContent") && calls.fetch[0].init.headers["x-goog-api-key"] === "g-key"
     && calls.fetch[0].body.generationConfig.responseMimeType === "application/json", "…asked of Gemini in JSON mode");
  ok(calls.finish[0].usage.tokensIn === 100 && calls.finish[0].usage.tokensOut === 75, "…thinking tokens are counted in the cost");
}
{
  const { d, calls } = deps({ fetch: async () => new Response("{}", { status: 429 }) });
  const r = await handle(req(ASK), d);
  ok(r.status === 429 && (await r.json()).error === "busy" && calls.finish[0].error === "busy", "the provider is busy: 429, logged");
}
{
  const { d, calls } = deps({ fetch: async () => { throw new Error("down"); } });
  const r = await handle(req(ASK), d);
  ok(r.status === 502 && calls.finish[0].error === "unreachable", "the provider can't be reached: 502, logged");
}
{
  const { d, calls } = deps({}, dsBody("not json at all", { prompt_tokens: 10, completion_tokens: 20 }));
  const r = await handle(req(ASK), d);
  ok(r.status === 502 && calls.finish[0].error === "bad_answer" && calls.finish[0].usage.tokensOut === 20, "an answer that isn't usable: 502, its tokens still cost");
}
{
  const { d } = deps({}, dsBody({ title: "x", questions: [{ t: "mc", q: "اتصل بليان العلي على 0944123456", choices: ["a", "b"], answer: 0 }] }));
  const b = await (await handle(req(ASK), d)).json();
  ok(b.draft.questions[0].q === "اتصل بالطالب على [رقم]", "a whole name or a number in the answer is taken out too");
}

// ---------------------------------------------------------------- build 107: maths self-check, stronger default model
{
  const qa = readAsk({ kind: "quiz", lang: "en", topic: "adding fractions", count: 3, types: ["match"] });
  const pq = buildPrompt(qa, {});
  ok(/check/i.test(pq.system + pq.user) && /5\/6/.test(pq.system + pq.user), "the quiz prompt asks for a worked check of every answer (1/2 + 1/3 = 5/6)");
  const qar = buildPrompt(readAsk({ kind: "quiz", lang: "ar", topic: "كسور", count: 3, types: ["mc"] }), {});
  ok(/check/.test(qar.system + qar.user), "the Arabic quiz prompt asks for the same check field");
  const q = cleanQuestion({ t: "mc", q: "1/2 + 1/3 = ?", choices: ["5/6", "2/5"], answer: 0, check: "3/6 + 2/6 = 5/6" }, ["mc"], (x) => x);
  ok(q && !("check" in q), "the model's working is not kept in the draft");
  ok(GEMINI_DEFAULT === "gemini-3.8-flash" && MAX_TOKENS === 8000, "the default Gemini model is 3.8 Flash, with room for its own checking");
}
{
  const G2 = { candidates: [{ content: { parts: [{ text: JSON.stringify({ title: "خطة", steps: [{ title: "مراجعة", min: 10 }] }) }] } }] };
  const { d, calls } = deps({ keys: { deepseek: "", gemini: "g-key" }, start: async () => ({ ...START, provider: "gemini", model: "" }) }, JSON.stringify(G2));
  await handle(req({ kind: "plan", topic: "الكسور" }), d);
  ok(calls.fetch[0].url.endsWith(`/${GEMINI_DEFAULT}:generateContent`), "no model in Settings: Gemini 3.8 Flash is used");
  ok(calls.fetch[0].body.generationConfig.temperature <= 0.3, "Gemini is asked for steady, careful answers (low temperature)");
}

if (failed) { console.log(`${failed} FAILED`); process.exit(1); }
console.log("ai-assistant: all passed");
