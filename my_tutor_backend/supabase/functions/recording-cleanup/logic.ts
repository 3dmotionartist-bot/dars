// The decisions of the recording-cleanup edge function (21 Dec 2026, feature 7: lesson recording), kept apart from
// Deno so tests can run them with a fake Storage and a fake database (tests/recording_cleanup.test.mjs).
//
// POST with the header x-dars-hook: <DARS_HOOK_SECRET>  → removes the queued recording files from the private bucket
// "lesson-recordings" (recording_purge_queue: recordings that were deleted or whose keep days are over).
// Called by a database webhook on recording_purge_queue inserts; can also be called on a schedule.
// A file that is already gone counts as removed. A failed batch is marked failed and tried again later (5 times).

export type Item = { id: number; path: string };

export type Deps = {
  hookSecret: string;
  claim: (limit: number) => Promise<Item[]>;
  remove: (paths: string[]) => Promise<{ error: string | null }>;
  done: (ids: number[], ok: boolean, error: string | null) => Promise<void>;
};

export const BATCH = 100;
export const MAX_ROUNDS = 20;
const PATH = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/[A-Za-z0-9._-]{1,80}$/i;

/** Constant-time comparison, so the secret cannot be guessed from response times. */
export function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

/** Only "<recording id>/<user id>/<file>" paths inside the recordings bucket are ever removed. */
export function safePath(p: unknown): p is string {
  return typeof p === "string" && PATH.test(p) && !p.includes("..");
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

export async function handle(req: Request, d: Deps): Promise<Response> {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const given = req.headers.get("x-dars-hook") ?? "";
  if (!d.hookSecret || !sameSecret(given, d.hookSecret)) return json({ error: "Not allowed" }, 401);

  let removed = 0, failed = 0, skipped = 0;
  for (let round = 0; round < MAX_ROUNDS; round++) {
    const items = await d.claim(BATCH);
    if (!items.length) break;
    const good = items.filter((i) => safePath(i.path));
    const bad = items.filter((i) => !safePath(i.path));
    if (bad.length) {
      skipped += bad.length;
      await d.done(bad.map((i) => i.id), false, "not a recording file");
    }
    if (!good.length) continue;
    let error: string | null = null;
    try {
      error = (await d.remove(good.map((i) => i.path))).error;
    } catch (e) {
      error = String((e as Error)?.message ?? e).slice(0, 300);
    }
    await d.done(good.map((i) => i.id), error == null, error);
    if (error == null) removed += good.length;
    else {
      failed += good.length;
      break; // Storage is failing: stop here, the rest is tried on the next call
    }
  }
  return json({ removed, failed, skipped });
}
