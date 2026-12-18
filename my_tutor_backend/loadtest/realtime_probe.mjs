// Tester 18 Dec (item 2): proves that someone who is not in a lesson or chat cannot join its live channels
// (dars-room-…, dars-call-…, dars-typing-…), neither the private channel nor its public twin.
// Read-only: it only tries to join channels and sends nothing; it creates no account and writes no data.
//
//   cd my_tutor_backend/loadtest && npm install --no-audit --no-fund
//   DARS_URL=https://<project>.supabase.co DARS_PUBLISHABLE_KEY=<publishable key> node realtime_probe.mjs
//
// Optional, to also try as a signed-in account that is NOT in the lesson (e.g. the tester's child account):
//   PROBE_EMAIL=… PROBE_PASSWORD=…   (typed in your own terminal, never pasted into a chat)
// Optional real ids to try (a lesson id and a chat id the probe account is not part of):
//   PROBE_LESSON=<lesson uuid> PROBE_CHAT=<conversation uuid>
//
// Exit code 0 = every join was refused by the server (closed). 1 = at least one join got in (still open).
// 2 = setup problem, or Realtime did not answer (cannot tell).
import { createClient } from '@supabase/supabase-js';
import { randomUUID } from 'node:crypto';

const URL_ = (process.env.DARS_URL || '').trim();
const KEY = (process.env.DARS_PUBLISHABLE_KEY || '').replace(/\s+/g, '');
if (!URL_ || !KEY) {
  console.error('Set DARS_URL and DARS_PUBLISHABLE_KEY (Project Settings → API Keys → publishable key).');
  process.exit(2);
}
const lesson = process.env.PROBE_LESSON || randomUUID();
const chat = process.env.PROBE_CHAT || randomUUID();
const topics = [`dars-room-lesson-${lesson}`, `dars-call-lesson-${lesson}`, `dars-typing-${chat}`, `dars-room-${randomUUID()}`, `dars-call-${randomUUID()}`];
const opts = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };

// SUBSCRIBED = got in; the server's error answer (e.g. "Unauthorized") = refused; no answer or a broken
// connection = could not tell (never counted as closed).
function tryJoin(client, topic, priv) {
  return new Promise((resolve) => {
    const ch = client.channel(topic, { config: { private: priv } });
    let done = false;
    const finish = async (r) => { if (done) return; done = true; try { await client.removeChannel(ch); } catch {} resolve(r); };
    ch.subscribe((status, err) => {
      if (status === 'SUBSCRIBED') finish({ joined: true, status });
      else if (status === 'CHANNEL_ERROR' || status === 'CLOSED' || status === 'TIMED_OUT') {
        const why = String(err?.message || '').slice(0, 160);
        const unknown = status !== 'CHANNEL_ERROR' || /transport|socket|network|timeout/i.test(why) || !why;
        finish({ joined: false, unknown, status, why });
      }
    });
    setTimeout(() => finish({ joined: false, unknown: true, status: 'NO_ANSWER' }), 10000);
  });
}

let unknown = 0;
async function probe(label, client) {
  let open = 0;
  for (const t of topics) {
    for (const priv of [true, false]) {
      const r = await tryJoin(client, t, priv);
      if (r.joined) open++;
      if (r.unknown) unknown++;
      console.log(`${r.joined ? 'OPEN   ' : r.unknown ? 'NO REPLY' : 'refused'}  ${label.padEnd(10)} ${priv ? 'private' : 'public '}  ${t}  (${r.status}${r.why ? ': ' + r.why : ''})`);
    }
  }
  return open;
}

let open = 0;
const anon = createClient(URL_, KEY, opts);
open += await probe('signed out', anon);
anon.removeAllChannels();

if (process.env.PROBE_EMAIL && process.env.PROBE_PASSWORD) {
  const me = createClient(URL_, KEY, opts);
  const { error } = await me.auth.signInWithPassword({ email: process.env.PROBE_EMAIL, password: process.env.PROBE_PASSWORD });
  if (error) { console.error('Sign-in failed: ' + error.message); process.exit(2); }
  await me.realtime.setAuth();
  open += await probe('non-member', me);
  me.removeAllChannels();
  await me.auth.signOut();
}

if (open > 0) {
  console.log(`\nSTILL OPEN: ${open} join(s) got in. "Allow public access" is probably still on.`);
  process.exit(1);
}
if (unknown > 0) {
  console.log(`\nCOULD NOT TELL: ${unknown} join(s) got no answer from Realtime (network or firewall). Run it again from another network.`);
  process.exit(2);
}
console.log('\nCLOSED: every join was refused by the server.');
process.exit(0);
