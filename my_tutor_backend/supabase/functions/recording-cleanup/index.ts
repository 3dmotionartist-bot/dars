// Supabase Edge Function: recording-cleanup (21 Dec 2026, feature 7: lesson recording)
// Removes lesson recording files from Storage once a recording is deleted or its keep days are over. The database
// queues the files in recording_purge_queue; this function removes them through the Storage API (Storage does not
// allow deleting files with SQL). Decisions in logic.ts (tested by tests/recording_cleanup.test.mjs).
//
// Setup (the owner, in the dashboards — never in chat or in the repo):
//   1. DARS_HOOK_SECRET is already in Supabase → Edge Functions → Secrets (from push-notifications).
//   2. Deploy with "Verify JWT" OFF (the webhook proves itself with x-dars-hook):
//        supabase functions deploy recording-cleanup --no-verify-jwt
//   3. Supabase → Database → Webhooks → new webhook "dars_recording_cleanup" on table recording_purge_queue,
//      event Insert, type "Supabase Edge Functions" → recording-cleanup, POST, header  x-dars-hook: <DARS_HOOK_SECRET>.
// Until then nothing is lost: expired and deleted recordings can't be played or read by anyone; their files only
// take space until the function runs.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { handle } from "./logic.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

Deno.serve((req) =>
  handle(req, {
    hookSecret: (Deno.env.get("DARS_HOOK_SECRET") ?? "").trim(),
    claim: async (limit) => {
      const { data, error } = await db.rpc("recording_purge_claim", { p_limit: limit });
      return error || !Array.isArray(data) ? [] : data;
    },
    remove: async (paths) => {
      const { error } = await db.storage.from("lesson-recordings").remove(paths);
      return { error: error ? String(error.message ?? error) : null };
    },
    done: async (ids, ok, err) => {
      await db.rpc("recording_purge_done", { p_ids: ids, p_ok: ok, p_error: err });
    },
  })
);
