// Tests for the send-emails edge function's decisions, with a fake Resend and a fake database.
// Run: node --experimental-strip-types tests/send_emails.test.mjs   (Node 22.6+; part of tests/run.sh)
import { handle, message, sameSecret } from "../supabase/functions/send-emails/logic.ts";

let failed = 0;
const ok = (cond, label) => {
  if (cond) console.log("ok   " + label);
  else { failed++; console.log("FAIL " + label); }
};

const TOK = "11111111-2222-4333-8444-555555555555";
const BASE = "https://x.supabase.co/functions/v1/send-emails";
const MAIL = { id: 7, to_email: "kid@example.org", kind: "lessons", subject: "تم نقل الدرس | Lesson rescheduled",
               body: "تم نقل الدرس <b>\n\nYour lesson was moved.", token: TOK };

function deps(over = {}) {
  const calls = { fetch: [], done: [], unsub: [], claim: 0 };
  const d = {
    hookSecret: "hook-secret",
    resendKey: "re_test",
    unsubscribeBase: BASE,
    from: async () => "Dars <no-reply@dars.example>",
    claim: async () => { calls.claim++; return [{ ...MAIL }, { ...MAIL, id: 8, token: null }]; },
    done: async (id, ok, err) => { calls.done.push({ id, ok, err }); },
    unsubscribe: async (t, k) => { calls.unsub.push({ t, k }); return t === TOK; },
    fetch: async (url, init) => { calls.fetch.push({ url, init, body: JSON.parse(init.body) }); return new Response("{}", { status: 200 }); },
    ...over,
  };
  return { d, calls };
}
const post = (headers = {}) => new Request(BASE, { method: "POST", headers: { "x-dars-hook": "hook-secret", ...headers }, body: "{}" });

{
  const { d, calls } = deps();
  const r = await handle(new Request(BASE, { method: "POST", headers: { "x-dars-hook": "wrong" }, body: "{}" }), d);
  ok(r.status === 401 && calls.claim === 0, "a call without the webhook secret is refused and sends nothing");
}
{
  const { d, calls } = deps({ resendKey: "" });
  const r = await handle(post(), d);
  ok((await r.json()).reason === "not_configured" && calls.claim === 0, "with no Resend key nothing is taken from the queue");
}
{
  const { d, calls } = deps();
  const j = await (await handle(post(), d)).json();
  ok(j.sent === 2 && calls.done.every((x) => x.ok), "queued emails are sent and marked sent");
  const b = calls.fetch[0].body;
  ok(calls.fetch[0].url === "https://api.resend.com/emails" && calls.fetch[0].init.headers.authorization === "Bearer re_test",
    "… through Resend with the secret key");
  ok(b.from === "Dars <no-reply@dars.example>" && b.to[0] === "kid@example.org", "… from the sender in the settings, to the person");
  ok(b.text.includes(`${BASE}?u=${TOK}&k=lessons`) && b.headers["List-Unsubscribe"].includes(TOK), "… with the stop link and the mail-app stop header");
  ok(b.html.includes("&lt;b&gt;") && !b.html.includes("<b>"), "… and text in the HTML copy is escaped");
  ok(!calls.fetch[1].body.headers["List-Unsubscribe"], "an email with no token has no stop header");
}
{
  const { d, calls } = deps({ fetch: async () => new Response("rate limited", { status: 429 }) });
  const j = await (await handle(post(), d)).json();
  ok(j.failed === 2 && calls.done.every((x) => !x.ok && x.err.includes("429")), "a refused email goes back to the queue with the reason");
}
{
  const { d, calls } = deps();
  const r = await handle(new Request(`${BASE}?u=${TOK}&k=weekly`), d);
  const html = await r.text();
  ok(r.status === 200 && html.includes("<form method=\"post\">") && calls.unsub.length === 0, "opening the stop link shows a button and stops nothing yet");
  const r2 = await handle(new Request(BASE, { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
                                              body: `u=${TOK}&k=weekly` }), d);
  ok(r2.status === 200 && calls.unsub[0].k === "weekly", "pressing the button stops that kind of email");
  const r3 = await handle(new Request(`${BASE}?u=${TOK}&k=all`, { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
                                                                    body: "List-Unsubscribe=One-Click" }), d);
  ok(r3.status === 200 && calls.unsub[1].k === "all", "a mail app's one-click stop works too");
  const r4 = await handle(new Request(`${BASE}?u=not-a-token&k=all`), d);
  ok(r4.status === 400, "a bad link is refused");
  const r5 = await handle(new Request(`${BASE}?u=${TOK}&k=<script>`), d);
  ok(r5.status === 400, "an unknown kind is refused");
}
ok(sameSecret("abc", "abc") && !sameSecret("abc", "abd") && !sameSecret("abc", "ab"), "secret comparison");
ok(message({ ...MAIL, token: null }, "f", BASE).text === MAIL.body, "no footer without a token");

if (failed) { console.log(`${failed} send-emails test(s) failed`); process.exit(1); }
