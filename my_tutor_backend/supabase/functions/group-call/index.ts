// Supabase Edge Function: group-call (group lessons, feature 6, 21 Dec 2026). See logic.ts for what it does.
//
// Setup (the owner, in the Cloudflare and Supabase dashboards — never in chat):
//   1. Cloudflare dashboard -> Realtime -> SFU -> Create application -> copy the "App ID" and the "App token".
//   2. Supabase -> Edge Functions -> Secrets: add CF_REALTIME_APP_ID and CF_REALTIME_APP_TOKEN with those values.
//   3. Deploy: supabase functions deploy group-call   (Verify JWT stays ON: only signed-in users.)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { handle } from "./logic.ts";

const url = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

Deno.serve((req) =>
  handle(req, {
    appId: Deno.env.get("CF_REALTIME_APP_ID") ?? "",
    appToken: Deno.env.get("CF_REALTIME_APP_TOKEN") ?? "",
    fetch,
    rpc: async (jwt, fn, args) => {
      const asUser = createClient(url, anonKey, {
        auth: { persistSession: false },
        global: { headers: { Authorization: `Bearer ${jwt}` } },
      });
      const { data, error } = await asUser.rpc(fn, args);
      if (error) throw new Error(error.message);
      return data;
    },
  })
);
