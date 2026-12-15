// The decisions of the send-emails edge function (batch 4, item 04), kept apart from Deno so tests can run them
// with a fake Resend and a fake database (tests/send_emails.test.mjs).
//
// POST with the header x-dars-hook: <DARS_HOOK_SECRET>  → send up to 20 queued emails through Resend.
//   (Called by a database webhook on email_outbox inserts, and can also be called on a schedule.)
// GET  ?u=<token>[&k=lessons|reminders|weekly|all]     → a small page with one button to stop those emails.
// POST form u=<token>&k=<kind>                          → stops them (the button). The token is the secret.
// Nothing is sent while RESEND_API_KEY is empty: the emails stay queued.

export type Email = { id: number; to_email: string; kind: string; subject: string; body: string; token: string | null };

export type Deps = {
  hookSecret: string;
  resendKey: string;
  from: () => Promise<string>;            // app setting email_from
  unsubscribeBase: string;                // https://<project>.supabase.co/functions/v1/send-emails
  claim: (limit: number) => Promise<Email[]>;
  done: (id: number, ok: boolean, error: string | null) => Promise<void>;
  unsubscribe: (token: string, kind: string) => Promise<boolean>;
  fetch: typeof fetch;
};

const KINDS = ["lessons", "reminders", "weekly", "all"];
const TOKEN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Constant-time comparison, so the secret cannot be guessed from response times. */
export function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

const esc = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

export function unsubscribeLink(base: string, token: string | null, kind: string): string | null {
  return token ? `${base}?u=${encodeURIComponent(token)}&k=${encodeURIComponent(kind)}` : null;
}

/** The email Resend gets: plain text and a simple right-to-left HTML copy, with the stop link at the bottom. */
export function message(e: Email, from: string, base: string) {
  const link = unsubscribeLink(base, e.token, e.kind);
  const footAr = "لإيقاف هذه الرسائل:";
  const footEn = "To stop these emails:";
  const text = e.body + (link ? `\n\n${footAr} ${link}\n${footEn} ${link}\n` : "");
  const html =
    `<div dir="rtl" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.6">` +
    esc(e.body).replace(/\n/g, "<br>") +
    (link ? `<hr><p style="font-size:12px;color:#777">${footAr} <a href="${esc(link)}">${esc(link)}</a><br>${footEn}</p>` : "") +
    `</div>`;
  const headers: Record<string, string> = {};
  if (link) {
    headers["List-Unsubscribe"] = `<${link}>`;
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click";
  }
  return { from, to: [e.to_email], subject: e.subject, text, html, headers };
}

function page(title: string, body: string, status = 200): Response {
  return new Response(
    `<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width">` +
      `<title>${esc(title)}</title><body style="font-family:Tahoma,Arial,sans-serif;max-width:480px;margin:40px auto;padding:0 16px">` +
      body + `</body></html>`,
    { status, headers: { "content-type": "text/html; charset=utf-8" } },
  );
}

export async function handle(req: Request, d: Deps): Promise<Response> {
  const url = new URL(req.url);
  const ctype = req.headers.get("content-type") ?? "";

  // The stop page (GET shows a button; link checkers that open links do not stop anything).
  if (req.method === "GET") {
    const u = url.searchParams.get("u") ?? "";
    const k = url.searchParams.get("k") ?? "all";
    if (!TOKEN.test(u) || !KINDS.includes(k)) return page("درس", "<p>الرابط غير صحيح. The link is not valid.</p>", 400);
    return page("إيقاف الرسائل", `<h2>إيقاف رسائل درس</h2><p>Stop Dars emails</p>
<form method="post"><input type="hidden" name="u" value="${esc(u)}"><input type="hidden" name="k" value="${esc(k)}">
<button style="font-size:16px;padding:10px 20px">إيقاف / Stop</button></form>
<p style="color:#777;font-size:13px">يمكنك تشغيلها مرة أخرى من الإعدادات في التطبيق. You can turn them back on in the app's settings.</p>`);
  }

  // The button, or a mail app's one-click stop (RFC 8058 posts List-Unsubscribe=One-Click to the same link).
  if (req.method === "POST" && !req.headers.get("x-dars-hook")) {
    let u = url.searchParams.get("u") ?? "";
    let k = url.searchParams.get("k") ?? "all";
    if (ctype.includes("application/x-www-form-urlencoded")) {
      const f = new URLSearchParams(await req.text());
      u = f.get("u") ?? u;
      k = f.get("k") ?? k;
    }
    if (!TOKEN.test(u) || !KINDS.includes(k)) return page("درس", "<p>الرابط غير صحيح. The link is not valid.</p>", 400);
    const ok = await d.unsubscribe(u, k);
    return ok
      ? page("تم", "<h2>تم الإيقاف</h2><p>Done: you will not get these emails any more.</p>")
      : page("درس", "<p>الرابط غير صحيح. The link is not valid.</p>", 404);
  }

  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  if (!d.hookSecret || !sameSecret(req.headers.get("x-dars-hook") ?? "", d.hookSecret)) {
    return new Response("unauthorized", { status: 401 });
  }
  if (!d.resendKey) return Response.json({ sent: 0, reason: "not_configured" });

  const from = await d.from();
  const batch = await d.claim(20);
  let sent = 0, failed = 0;
  for (const e of batch) {
    try {
      const r = await d.fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { "content-type": "application/json", authorization: `Bearer ${d.resendKey}` },
        body: JSON.stringify(message(e, from, d.unsubscribeBase)),
      });
      if (r.ok) { sent++; await d.done(e.id, true, null); }
      else { failed++; await d.done(e.id, false, `resend ${r.status}: ${(await r.text()).slice(0, 300)}`); }
    } catch (err) {
      failed++;
      await d.done(e.id, false, String(err).slice(0, 300));
    }
  }
  return Response.json({ sent, failed });
}
