// Supabase Edge Function: send-emails (batch 4, item 04)
// Sends the emails the database queues in email_outbox (booking, move, cancel, 1-hour-or-more reminders, the
// weekly summary for parents) through Resend, and serves the "stop these emails" link. Decisions in logic.ts
// (tested by tests/send_emails.test.mjs). No payment or payout emails (postponed with online payments).
//
// Setup (the owner, in the dashboards — never in chat or in the repo). Emails stay OFF until all of this is done:
//   1. A domain of your own, added and verified in Resend (resend.com → Domains). The free plan is enough to start.
//   2. Resend → API Keys → Create (sending access only).
//   3. Supabase → Edge Functions → Secrets: RESEND_API_KEY = that key. (DARS_HOOK_SECRET is already there from
//      push-notifications; the same one is used here.)
//   4. Deploy with "Verify JWT" OFF (the webhook proves itself with x-dars-hook; the stop link needs no sign-in):
//        supabase functions deploy send-emails --no-verify-jwt
//   5. Supabase → Database → Webhooks → new webhook "dars_send_emails" on table email_outbox, event Insert,
//      type "Supabase Edge Functions" → send-emails, POST, header  x-dars-hook: <DARS_HOOK_SECRET>.
//   6. Dars dashboard → Settings: "Email sender" = Dars <no-reply@your-domain>, then tick "Send emails".
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { handle, type Email } from "./logic.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

Deno.serve((req) =>
  handle(req, {
    hookSecret: (Deno.env.get("DARS_HOOK_SECRET") ?? "").trim(),
    resendKey: (Deno.env.get("RESEND_API_KEY") ?? "").trim(),
    unsubscribeBase: `${Deno.env.get("SUPABASE_URL")}/functions/v1/send-emails`,
    fetch,
    from: async () => {
      const { data } = await db.from("app_settings").select("value").eq("key", "email_from").maybeSingle();
      return typeof data?.value === "string" && data.value.includes("@") ? data.value : "Dars <no-reply@example.com>";
    },
    claim: async (limit) => {
      const { data, error } = await db.rpc("email_claim", { p_limit: limit });
      return error || !data ? [] : (data as Email[]);
    },
    done: async (id, ok, err) => {
      await db.rpc("email_done", { p_id: id, p_ok: ok, p_error: err });
    },
    unsubscribe: async (token, kind) => {
      const { data, error } = await db.rpc("email_unsubscribe", { p_token: token, p_kind: kind });
      return !error && data === true;
    },
  })
);
