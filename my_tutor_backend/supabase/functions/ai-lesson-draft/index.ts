// Supabase Edge Function: ai-lesson-draft (AI lesson report draft with Google Gemini, batch 10 item 14.5)
// The tutor's report screen asks for a short draft of the lesson report. This function checks the rules in the
// database (ai_draft_start: switched on, both people agreed, the tutor's own lesson, the daily cap), sends only
// lesson content with names, numbers, e-mails and links taken out to Gemini, and saves the draft on the lesson
// (ai_draft_finish). The tutor edits it; nothing reaches the student until the tutor presses Send.
//
// Setup (the owner, in the Supabase dashboard — never in chat or in the repo):
//   1. Google AI Studio → Get API key → Create API key (free tier, no card).
//   2. Supabase → Edge Functions → Secrets: add GEMINI_API_KEY with that key.
//   3. Deploy this function (Verify JWT ON: only signed-in users):
//        supabase functions deploy ai-lesson-draft
//      or in the dashboard: Edge Functions → Deploy a new function → name "ai-lesson-draft", paste index.ts and
//      logic.ts.
//   4. Dars dashboard → Settings → "AI lesson report draft" ✓ (app setting ai_report_enabled).
// With no key the function answers "not_configured" and counts nothing.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { handle, type Start } from "./logic.ts";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

Deno.serve((req) =>
  handle(req, {
    apiKey: (Deno.env.get("GEMINI_API_KEY") ?? "").trim(),
    fetch,
    userId: async (jwt) => {
      const { data, error } = await admin.auth.getUser(jwt);
      return error || !data?.user ? null : data.user.id;
    },
    start: async (uid, lesson) => {
      const { data, error } = await admin.rpc("ai_draft_start", { p_user: uid, p_lesson: lesson });
      return error || !data ? { error: "failed" } : (data as Start);
    },
    finish: async (log, draft, err) => {
      await admin.rpc("ai_draft_finish", { p_log: log, p_draft: draft, p_error: err });
    },
  })
);
