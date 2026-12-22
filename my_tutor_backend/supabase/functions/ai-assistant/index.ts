// Supabase Edge Function: ai-assistant (feature 8, 22 Dec 2026: the AI assistant for tutors)
// A tutor asks for a draft of a lesson plan, a game or test, homework or an explanation. This function checks the
// rules in the database (ai_assist_start: switched on, a chosen tutor, the daily limit, the monthly budget), sends
// only what the tutor typed, with names, numbers, e-mails and links taken out, to the provider chosen in the
// dashboard, and gives the draft back to the tutor. It saves nothing; the tutor edits and saves it in the app.
//
// Setup (the owner, in the Supabase dashboard — never in chat or in the repo):
//   1. The provider's key. DeepSeek: platform.deepseek.com → API keys (prepaid balance needed).
//      Gemini: Google AI Studio → Get API key.
//   2. Supabase → Edge Functions → Secrets: add DEEPSEEK_API_KEY and/or GEMINI_API_KEY.
//   3. Deploy this function (Verify JWT ON: only signed-in users):
//        supabase functions deploy ai-assistant
//      or in the dashboard: Edge Functions → Deploy a new function → name "ai-assistant", paste index.ts and logic.ts.
//   4. Dars dashboard → Settings → AI assistant: provider, budget, then ✓; and choose the tutors who may use it.
// With no key the function answers "not_configured" and counts nothing.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { handle, type Start } from "./logic.ts";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

Deno.serve((req) =>
  handle(req, {
    keys: {
      deepseek: (Deno.env.get("DEEPSEEK_API_KEY") ?? "").trim(),
      gemini: (Deno.env.get("GEMINI_API_KEY") ?? "").trim(),
    },
    fetch,
    userId: async (jwt) => {
      const { data, error } = await admin.auth.getUser(jwt);
      return error || !data?.user ? null : data.user.id;
    },
    start: async (uid, kind) => {
      const { data, error } = await admin.rpc("ai_assist_start", { p_user: uid, p_kind: kind });
      return error || !data ? { error: "failed" } : (data as Start);
    },
    finish: async (log, err, usage) => {
      await admin.rpc("ai_assist_finish", { p_log: log, p_error: err, p_tokens_in: usage.tokensIn, p_tokens_out: usage.tokensOut });
    },
  })
);
