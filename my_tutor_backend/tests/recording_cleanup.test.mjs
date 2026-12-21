// Tests for the recording-cleanup edge function's decisions, with a fake Storage and a fake database.
// Run: node --experimental-strip-types tests/recording_cleanup.test.mjs   (Node 22.6+; part of tests/run.sh)
import { handle, safePath, sameSecret, BATCH } from "../supabase/functions/recording-cleanup/logic.ts";

let failed = 0;
const ok = (cond, label) => {
  if (cond) console.log("ok   " + label);
  else { failed++; console.log("FAIL " + label); }
};
const R = "11111111-2222-4333-8444-555555555555", U = "66666666-7777-4888-8999-aaaaaaaaaaaa";
const P = (n) => `${R}/${U}/${n}-voice.m4a`;
const URL_ = "https://x.supabase.co/functions/v1/recording-cleanup";
const post = (secret = "hook-secret") => new Request(URL_, { method: "POST", headers: { "x-dars-hook": secret }, body: "{}" });

function deps(queue, over = {}) {
  const calls = { claim: 0, remove: [], done: [] };
  const q = [...queue];
  const d = {
    hookSecret: "hook-secret",
    claim: async (limit) => { calls.claim++; return q.splice(0, limit); },
    remove: async (paths) => { calls.remove.push(paths); return { error: null }; },
    done: async (ids, ok, err) => { calls.done.push({ ids, ok, err }); },
    ...over,
  };
  return { d, calls };
}

{
  const { d, calls } = deps([{ id: 1, path: P(0) }]);
  const r = await handle(post("wrong"), d);
  ok(r.status === 401 && calls.claim === 0, "a call without the webhook secret is refused and removes nothing");
}
{
  const { d, calls } = deps([{ id: 1, path: P(0) }], { hookSecret: "" });
  const r = await handle(post(""), d);
  ok(r.status === 401 && calls.claim === 0, "with no secret set up, every call is refused");
}
{
  const { d, calls } = deps([{ id: 1, path: P(0) }]);
  const r = await handle(new Request(URL_, { method: "GET" }), d);
  ok(r.status === 405 && calls.claim === 0, "only POST");
}
{
  const { d, calls } = deps([{ id: 1, path: P(0) }, { id: 2, path: P(1) }]);
  const r = await handle(post(), d);
  const b = await r.json();
  ok(r.status === 200 && b.removed === 2, "two queued files are removed");
  ok(calls.remove.length === 1 && calls.remove[0].join() === [P(0), P(1)].join(), "… in one Storage call with their paths");
  ok(calls.done.length === 1 && calls.done[0].ok === true && calls.done[0].ids.join() === "1,2", "… and marked done");
}
{
  const many = Array.from({ length: BATCH + 30 }, (_, i) => ({ id: i + 1, path: P(i) }));
  const { d, calls } = deps(many);
  const b = await (await handle(post(), d)).json();
  ok(b.removed === BATCH + 30 && calls.remove.length === 2 && calls.remove[0].length === BATCH, "more than 100 files go in batches of 100");
}
{
  const { d, calls } = deps([{ id: 1, path: "receipts/someone/pay.jpg" }, { id: 2, path: `${R}/${U}/../x` }, { id: 3, path: P(3) }]);
  const b = await (await handle(post(), d)).json();
  ok(b.skipped === 2 && b.removed === 1, "a path that is not a recording file is never removed");
  ok(calls.remove.length === 1 && calls.remove[0].join() === P(3), "… only the recording file goes to Storage");
  ok(calls.done.some((c) => c.ok === false && c.ids.join() === "1,2"), "… the others are marked failed");
}
{
  let tries = 0;
  const { d, calls } = deps(Array.from({ length: 250 }, (_, i) => ({ id: i + 1, path: P(i) })), {
    remove: async () => { tries++; return { error: "Storage is down" }; },
  });
  const b = await (await handle(post(), d)).json();
  ok(b.failed === BATCH && tries === 1 && calls.claim === 1, "Storage failing: stops after the first batch");
  ok(calls.done[0].ok === false && calls.done[0].err === "Storage is down", "… marked failed with the reason (tried again later)");
}
{
  const { d, calls } = deps([{ id: 1, path: P(0) }], { remove: async () => { throw new Error("network"); } });
  const b = await (await handle(post(), d)).json();
  ok(b.failed === 1 && calls.done[0].err === "network", "a thrown error counts as failed, not a crash");
}
{
  const { d } = deps([]);
  const b = await (await handle(post(), d)).json();
  ok(b.removed === 0 && b.failed === 0, "nothing queued: nothing to do");
}
ok(safePath(P(0)) && safePath(`${R}/${U}/3-board.json`) && !safePath(`${R}/${U}`) && !safePath(42), "the path check knows recording files");
ok(sameSecret("abc", "abc") && !sameSecret("abc", "abd") && !sameSecret("abc", "abcd"), "secret comparison");

if (failed) { console.log(`${failed} recording-cleanup checks FAILED`); process.exit(1); }
console.log("recording-cleanup checks passed");
