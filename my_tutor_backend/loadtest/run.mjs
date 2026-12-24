// Dars load test: fake students and tutors ("bots") against the TEST project dars-test only.
// Run by .github/workflows/loadtest.yml (Actions → "Load test (dars-test)" → Run workflow).
// Needs: DARS_TEST_PUBLISHABLE_KEY and DARS_TEST_SECRET_KEY (GitHub secrets of the dars-test project).
// Bots: student-NNN@loadtest.dars.invalid / tutor-NNN@loadtest.dars.invalid; a new random password every run.
import { createClient } from '@supabase/supabase-js';
import { randomBytes, randomUUID } from 'node:crypto';
import { appendFileSync, writeFileSync } from 'node:fs';

const LIVE_REF = 'upfaylwpfnqplmqqngoj';
const URL_ = process.env.DARS_TEST_URL || 'https://yjlnwihpfiokwcxhwvfw.supabase.co';
// Pasted keys sometimes carry spaces or line breaks: keys never contain whitespace, so drop it.
const PUB = (process.env.DARS_TEST_PUBLISHABLE_KEY || '').replace(/\s+/g, '');
const SECRET = (process.env.DARS_TEST_SECRET_KEY || '').replace(/\s+/g, '');
const STUDENTS = int(process.env.STUDENTS, 200);
const TUTORS = int(process.env.TUTORS, 20);
const LEVELS = (process.env.LEVELS || '50,100,200').split(',').map(Number).filter((n) => n > 0);
const RATE = int(process.env.RATE, 10); // messages a second while connected
const SECONDS = int(process.env.SECONDS, 30); // per level
const RESET_AFTER = (process.env.RESET_AFTER || 'true') === 'true';
const SOAK = parseInt(process.env.SOAK_SECONDS ?? '300', 10) || 0; // hold the biggest round this long, with mixed use
const STORM = int(process.env.STORM, 10); // searches per student in the search storm
// Batch 8: which live channels the bots open. public = builds before batch 8; both = batch 8 apps (private first, the
// public channel of the same name beside it for calls); private = after batch L (public access switched off).
const CHANNELS = ['public', 'both', 'private'].includes(process.env.CHANNELS) ? process.env.CHANNELS : 'public';
// 19 Dec (chat broadcast): how chat messages reach the bots. postgres = the database's live change feed (all builds
// up to 87); broadcast = new builds: private broadcast "message" on priv:dars-<me>, sent by the server's
// messages_broadcast trigger (migration 49). broadcast needs the private channel, so it opens private whatever CHANNELS says.
const CHAT = process.env.CHAT === 'broadcast' ? 'broadcast' : 'postgres';
// 19 Dec (build 87): the lesson room. ROOM = "pairs at once;seconds each;board messages a second per side",
// default "5,10,25,50,100;30;5"; empty pairs (";30;5") skips the room. Each pair is a confirmed lesson happening now (setup.sql: loadtest_room_lessons).
const [ROOM_PAIRS, ROOM_SECONDS, ROOM_RATE] = roomSettings(process.env.ROOM);
function roomSettings(v) {
  const [a, b, c] = (v === undefined || v === '' ? '5,10,25,50,100;30;5' : String(v)).split(';');
  const pairs = String(a ?? '').split(',').map(Number).filter((n) => n > 0 && n <= 200);
  return [pairs, int(b, 30), int(c, 5)];
}

// ---------------------------------------------------------------- guard: never the live project
if (URL_.includes(LIVE_REF) || PUB.includes(LIVE_REF) || SECRET.includes(LIVE_REF)) {
  console.error('STOP: this points at the LIVE project. The load test runs only on dars-test.');
  process.exit(2);
}
if (!PUB || !SECRET) {
  console.error('Missing DARS_TEST_PUBLISHABLE_KEY / DARS_TEST_SECRET_KEY secrets.');
  process.exit(2);
}

// Key check before anything else: shows only the start of each key (the dashboard shows the same) and its length.
async function checkKeys() {
  const show = (k, n) => `${k.slice(0, n)}… (length ${k.length})`;
  const a = await fetch(`${URL_}/auth/v1/settings`, { headers: { apikey: PUB } }).then((r) => r.status).catch((e) => String(e));
  const b = await fetch(`${URL_}/auth/v1/admin/users?per_page=1`, { headers: { apikey: SECRET, Authorization: `Bearer ${SECRET}` } }).then((r) => r.status).catch((e) => String(e));
  console.log(`publishable key ${show(PUB, 20)} → ${a === 200 ? 'OK' : 'REFUSED (' + a + ')'}`);
  console.log(`secret key      ${show(SECRET, 15)} → ${b === 200 ? 'OK' : 'REFUSED (' + b + ')'}`);
  if (a !== 200 || b !== 200) {
    console.error('STOP: a key is not accepted by dars-test. Copy it again with the copy button in dars-test → Project Settings → API Keys and update the GitHub secret.');
    process.exit(2);
  }
}
await checkKeys();

// Session 1 (app): a private channel has its own name, "priv:<topic>" (two channels with one name on one connection
// are one channel). realtime_can_join strips the prefix. The public twin keeps the plain name.
const chName = (topic, priv) => (priv ? `priv:${topic}` : topic);
function int(v, d) { const n = parseInt(v ?? '', 10); return Number.isFinite(n) && n > 0 ? n : d; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const now = () => performance.now();
const opts = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };
const admin = createClient(URL_, SECRET, opts);
const report = { started: new Date().toISOString(), settings: { STUDENTS, TUTORS, LEVELS, RATE, SECONDS, CHANNELS, CHAT, ROOM_PAIRS, ROOM_SECONDS, ROOM_RATE }, phases: {} };
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), ...a);

async function pool(items, size, fn) {
  const out = new Array(items.length); let i = 0;
  await Promise.all(Array.from({ length: Math.min(size, items.length) }, async () => {
    while (i < items.length) { const k = i++; out[k] = await fn(items[k], k); }
  }));
  return out;
}
function stats(ms) {
  const a = ms.filter((x) => Number.isFinite(x)).sort((x, y) => x - y);
  if (!a.length) return { n: 0 };
  const q = (p) => Math.round(a[Math.min(a.length - 1, Math.floor(p * a.length))]);
  return { n: a.length, p50: q(0.5), p95: q(0.95), max: Math.round(a[a.length - 1]) };
}
async function timed(fn) {
  const t = now();
  try { const r = await fn(); if (r?.error) throw r.error; return { ms: now() - t, ok: true, r }; }
  catch (e) { return { ms: now() - t, ok: false, err: String(e?.message || e).slice(0, 120), status: e?.status }; }
}
function summarize(results) {
  const errs = {};
  for (const x of results.filter((x) => !x.ok)) errs[x.err] = (errs[x.err] || 0) + 1;
  return { ...stats(results.filter((x) => x.ok).map((x) => x.ms)), failed: results.filter((x) => !x.ok).length, errors: errs };
}
async function dbStats() { const { data } = await admin.rpc('loadtest_db_stats'); return data; }

// ---------------------------------------------------------------- 1. accounts
const password = randomBytes(18).toString('base64url');
const bots = [
  ...Array.from({ length: TUTORS }, (_, i) => ({ role: 'tutor', email: `tutor-${String(i + 1).padStart(3, '0')}@loadtest.dars.invalid`, name: `Bot Tutor ${i + 1}` })),
  ...Array.from({ length: STUDENTS }, (_, i) => ({ role: 'student', email: `student-${String(i + 1).padStart(3, '0')}@loadtest.dars.invalid`, name: `Bot Student ${i + 1}` })),
];
async function accounts() {
  const existing = new Map();
  for (let page = 1; ; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw error;
    for (const u of data.users) existing.set(u.email, u.id);
    if (data.users.length < 1000) break;
  }
  const res = await pool(bots, 10, async (b) => timed(async () => {
    const id = existing.get(b.email);
    if (id) { b.id = id; return admin.auth.admin.updateUserById(id, { password }); }
    const r = await admin.auth.admin.createUser({ email: b.email, password, email_confirm: true, user_metadata: { role: b.role, full_name: b.name, birth_year: 1995 } }); // 24 Dec: sign-up needs a year (migration 059)
    b.id = r.data?.user?.id; return r;
  }));
  report.phases.accounts = { created: bots.filter((b) => !existing.has(b.email)).length, reused: bots.filter((b) => existing.has(b.email)).length, ...summarize(res) };
  const prep = await admin.rpc('loadtest_reset');
  const ready = await admin.rpc('loadtest_prepare');
  if (ready.error) throw new Error('loadtest_prepare failed: ' + ready.error.message + ' (was setup.sql run on dars-test?)');
  report.phases.accounts.prepare = ready.data; report.phases.accounts.reset_before = prep.data;
  log('accounts', JSON.stringify(report.phases.accounts));
}

// ---------------------------------------------------------------- 2. sign-in burst
async function signIns() {
  const t0 = now(); let firstLimit = null; let limited = 0;
  const res = await pool(bots, 20, async (b) => {
    b.c = createClient(URL_, PUB, { ...opts, realtime: { params: { eventsPerSecond: 50 } } });
    for (let attempt = 0; attempt < 8; attempt++) {
      const r = await timed(() => b.c.auth.signInWithPassword({ email: b.email, password }));
      if (r.ok) { b.uid = r.r.data.user.id; return r; }
      if (r.status === 429 || /rate limit/i.test(r.err)) {
        limited++; firstLimit ??= { after_s: Math.round((now() - t0) / 1000), signed_in_before: bots.filter((x) => x.uid).length };
        await sleep(15000 * (attempt + 1)); continue;
      }
      return r;
    }
    return { ok: false, err: 'still rate limited after retries', ms: 0 };
  });
  const secs = (now() - t0) / 1000;
  report.phases.sign_in = { ...summarize(res), seconds: Math.round(secs), per_minute: Math.round(res.filter((x) => x.ok).length / secs * 60), rate_limited_replies: limited, first_rate_limit: firstLimit };
  log('sign-in', JSON.stringify(report.phases.sign_in));
}
const students = () => bots.filter((b) => b.role === 'student' && b.uid);
const tutors = () => bots.filter((b) => b.role === 'tutor' && b.uid);

// ---------------------------------------------------------------- 3. search, profile, schedule
async function browse() {
  const subj = ['math', 'english', 'physics', 'programming', null];
  const all = await pool(students(), 50, async (s, i) => {
    const a = await timed(() => s.c.rpc('search_tutors', { p_sort: 'recommended', p_limit: 30, p_offset: 0, ...(subj[i % 5] ? { p_subject: subj[i % 5] } : {}) }));
    const t = tutors()[i % tutors().length];
    const b = await timed(() => s.c.from('public_tutors').select().eq('id', t.uid).maybeSingle());
    const c = await timed(() => s.c.rpc('tutor_schedule', { p_tutor: t.uid }));
    return [a, b, c];
  });
  report.phases.browse = { search: summarize(all.map((x) => x[0])), profile: summarize(all.map((x) => x[1])), schedule: summarize(all.map((x) => x[2])) };
  log('browse', JSON.stringify(report.phases.browse));
}

// ---------------------------------------------------------------- 3b. search storm: every student searches STORM times back to back
async function storm() {
  const subj = ['math', 'english', 'physics', 'programming', null]; const t0 = now();
  const all = (await pool(students(), 200, async (s, i) => {
    const out = [];
    for (let k = 0; k < STORM; k++) out.push(await timed(() => s.c.rpc('search_tutors', { p_sort: k % 2 ? 'price_low' : 'recommended', p_limit: 30, p_offset: 0, ...(subj[(i + k) % 5] ? { p_subject: subj[(i + k) % 5] } : {}) })));
    return out;
  })).flat();
  const secs = (now() - t0) / 1000;
  report.phases.storm = { requests: all.length, seconds: +secs.toFixed(1), per_second: Math.round(all.length / secs), ...summarize(all) };
  log('storm', JSON.stringify(report.phases.storm));
}

// ---------------------------------------------------------------- 4b. slot race: many students grab the SAME slot at the same moment; exactly one may win
async function slotRace() {
  const T = tutors(); const S = students().slice(0, 50);
  const slot = new Date(Math.ceil(Date.now() / 3600e3) * 3600e3 + 10 * 24 * 3600e3).toISOString();
  const res = await Promise.all(S.map((s) => timed(() => s.c.rpc('book_lesson', { p_tutor: T[0].uid, p_starts_at: slot, p_duration: 60 }))));
  report.phases.slot_race = { students: S.length, won: res.filter((x) => x.ok).length, refused: res.filter((x) => !x.ok).length, ...summarize(res) };
  log('slot race', JSON.stringify(report.phases.slot_race));
}

// ---------------------------------------------------------------- 4. booking (paid from the test wallet credit)
async function booking() {
  const T = tutors(); const base = Math.ceil(Date.now() / 3600e3) * 3600e3 + 48 * 3600e3;
  const res = await pool(students(), 50, async (s, i) => timed(() => s.c.rpc('book_lesson', {
    p_tutor: T[i % T.length].uid, p_starts_at: new Date(base + Math.floor(i / T.length) * 3600e3).toISOString(), p_duration: 60 })));
  const st = {}; for (const r of res.filter((x) => x.ok)) st[r.r.data?.status] = (st[r.r.data?.status] || 0) + 1;
  // Same slot again: every one must be refused (no double booking under load).
  const clash = await pool(students().slice(0, T.length), T.length, async (s, i) => timed(() => s.c.rpc('book_lesson', {
    p_tutor: T[i % T.length].uid, p_starts_at: new Date(base).toISOString(), p_duration: 60 })));
  report.phases.booking = { ...summarize(res), statuses: st, double_bookings_refused: clash.filter((x) => !x.ok).length + '/' + clash.length };
  log('booking', JSON.stringify(report.phases.booking));
}

// ---------------------------------------------------------------- 5. chats + uploads
async function chats() {
  const T = tutors();
  const res = await pool(students(), 50, async (s, i) => {
    s.tutor = T[i % T.length];
    const r = await timed(() => s.c.rpc('start_conversation', { p_tutor: s.tutor.uid }));
    if (r.ok) s.conv = r.r.data; return r;
  });
  const file = randomBytes(1024 * 1024); const up = students().slice(0, 20);
  const t0 = now();
  const ups = await pool(up, 20, async (s) => timed(() => s.c.storage.from('chat-files').upload(`${s.uid}/loadtest-${randomUUID()}.pdf`, file, { contentType: 'application/pdf' })));
  const secs = (now() - t0) / 1000;
  report.phases.chats = { start_conversation: summarize(res) };
  report.phases.uploads = { files: up.length, size_mb: 1, ...summarize(ups), total_seconds: +secs.toFixed(1), mb_per_second: +(ups.filter((x) => x.ok).length / secs).toFixed(2) };
  for (const s of up) { const l = await s.c.storage.from('chat-files').list(s.uid); await s.c.storage.from('chat-files').remove((l.data || []).filter((f) => f.name.startsWith('loadtest-')).map((f) => `${s.uid}/${f.name}`)); }
  log('chats/uploads', JSON.stringify(report.phases.chats), JSON.stringify(report.phases.uploads));
}

// ---------------------------------------------------------------- 6. people online + message delivery + call signalling
const live = new Map(); // uid -> channel
let connectErrors = {};
function connect(b) {
  if (live.has(b.uid)) return Promise.resolve(true);
  return new Promise((resolve) => {
    let done = false; const fin = (ok) => { if (!done) { done = true; resolve(ok); } };
    // Batch 8: my own updates channel is private in the new apps (public only before batch 8).
    const priv = CHAT === 'broadcast' || CHANNELS !== 'public';
    let ch = b.c.channel(chName(`dars-${b.uid}`, priv), { config: { private: priv } });
    ch = CHAT === 'broadcast'
      // New builds (chat broadcast): the message row arrives as a private broadcast; notifications stay on the
      // change feed, filtered to my own like the app does.
      ? ch.on('broadcast', { event: 'message' }, (m) => onMsg(b, m?.payload))
        .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notifications', filter: `user_id=eq.${b.uid}` }, () => {})
      : ch.on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'messages' }, (p) => onMsg(b, p.new))
        .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notifications' }, () => {});
    ch.subscribe((status, err) => { if (status === 'SUBSCRIBED') { live.set(b.uid, ch); fin(true); } else if (status !== 'CLOSED') { connectErrors[status + (err ? ': ' + String(err.message || err).slice(0, 80) : '')] = (connectErrors[status + (err ? ': ' + String(err.message || err).slice(0, 80) : '')] || 0) + 1; if (!done) b.c.removeChannel(ch).catch(() => {}); fin(false); } });
    setTimeout(() => { if (!done) { connectErrors.timeout = (connectErrors.timeout || 0) + 1; b.c.removeChannel(ch).catch(() => {}); } fin(false); }, 20000);
  });
}
let pending = new Map(); let delays = []; let wrongPerson = 0;
function onMsg(b, row) {
  if (b.role !== 'tutor' || !row?.body?.startsWith('LT|')) return;
  const [, id, t] = row.body.split('|');
  if (row.sender_id === b.uid) return;
  if (!bots.some((s) => s.uid === row.sender_id && s.tutor?.uid === b.uid)) { wrongPerson++; return; }
  if (pending.delete(id)) delays.push(Date.now() - Number(t));
}
async function online() {
  report.phases.online = [];
  const T = tutors(); const S = students().filter((s) => s.conv);
  for (const level of LEVELS) {
    const want = [...T, ...S].slice(0, level);
    connectErrors = {};
    const t0 = now();
    const ok = await pool(want, 25, (b) => connect(b));
    const connected = live.size; const connectSec = (now() - t0) / 1000;
    const before = await dbStats();
    // senders: connected students whose tutor is connected too
    const senders = S.filter((s) => live.has(s.uid) && live.has(s.tutor.uid));
    pending = new Map(); delays = []; wrongPerson = 0; let sent = 0, sendFail = 0; const sendMs = [];
    const end = Date.now() + SECONDS * 1000; let k = 0;
    while (Date.now() < end && senders.length) {
      const s = senders[k++ % senders.length]; const id = randomUUID().slice(0, 8);
      pending.set(id, true); sent++;
      timed(() => s.c.from('messages').insert({ conversation_id: s.conv, sender_id: s.uid, body: `LT|${id}|${Date.now()}`, client_id: randomUUID() }))
        .then((r) => { if (r.ok) sendMs.push(r.ms); else { sendFail++; pending.delete(id); } });
      await sleep(1000 / RATE);
    }
    await sleep(10000); // late deliveries
    const calls = await signalling(Math.min(25, Math.floor(senders.length / 1)));
    const after = await dbStats();
    const row = { level, connected, connect_failed: ok.filter((x) => !x).length, connect_errors: connectErrors, connect_seconds: +connectSec.toFixed(1), senders: senders.length,
      messages_sent: sent, send_failed: sendFail, send_ms: stats(sendMs), delivered: delays.length, lost: pending.size,
      delivery_ms: stats(delays), wrong_person: wrongPerson, call_signalling_round_trip_ms: calls,
      db_before: before, db_after: after };
    report.phases.online.push(row); log('online', JSON.stringify(row));
  }
}
// Soak: keep everyone of the last round online for SOAK seconds while they chat (3/s), search (about 2/s) and set up calls.
async function soak() {
  if (!SOAK || !live.size) return;
  const S = students().filter((s) => s.conv && live.has(s.uid) && live.has(s.tutor.uid));
  pending = new Map(); delays = []; wrongPerson = 0;
  let sent = 0, sendFail = 0; const searchRes = []; const calls = []; const minutes = [];
  const end = Date.now() + SOAK * 1000; let k = 0, minuteStart = Date.now(), minuteDelays = 0;
  const searcher = (async () => { while (Date.now() < end) { const s = S[Math.floor(Math.random() * S.length)]; searchRes.push(await timed(() => s.c.rpc('search_tutors', { p_sort: 'recommended', p_limit: 30, p_offset: 0 }))); await sleep(500); } })();
  const caller = (async () => { while (Date.now() < end) { calls.push(await signalling(5)); await sleep(20000); } })();
  while (Date.now() < end && S.length) {
    const s = S[k++ % S.length]; const id = randomUUID().slice(0, 8); pending.set(id, true); sent++;
    timed(() => s.c.from('messages').insert({ conversation_id: s.conv, sender_id: s.uid, body: `LT|${id}|${Date.now()}`, client_id: randomUUID() }))
      .then((r) => { if (!r.ok) { sendFail++; pending.delete(id); } });
    if (Date.now() - minuteStart >= 60000) { minutes.push(stats(delays.slice(minuteDelays)).p50); minuteDelays = delays.length; minuteStart = Date.now(); }
    await sleep(1000 / 3);
  }
  await Promise.all([searcher, caller]); await sleep(10000);
  minutes.push(stats(delays.slice(minuteDelays)).p50);
  const db = await dbStats();
  report.phases.soak = { seconds: SOAK, online: live.size, messages_sent: sent, send_failed: sendFail, delivered: delays.length, lost: pending.size,
    delivery_ms: stats(delays), delivery_p50_each_minute: minutes, wrong_person: wrongPerson, searches: summarize(searchRes),
    call_rounds: calls.length, call_round_trip_p50: stats(calls.map((c) => c.p50)).p50, call_lost: calls.reduce((a, c) => a + (c.lost_or_failed || 0), 0), db };
  log('soak', JSON.stringify(report.phases.soak));
}

// Pairs of connected bots join a call room (like dars-call-<room>) and bounce 10 broadcasts.
// Batch 8: with CHANNELS=private / both the room is private, so it must be one the server lets the pair into: the
// "typing" channel of their own chat (dars-typing-<chat>, same kind of rule as a call room). With "both" each side also
// joins the public channel of the same name and sends on both, as the batch 8 apps do; a ping heard twice counts once.
async function signalling(pairs) {
  const S = students().filter((s) => live.has(s.uid) && live.has(s.tutor?.uid) && (CHANNELS === 'public' || s.conv));
  const rtts = []; let failed = 0;
  await Promise.all(S.map(async (s) => {
    const room = CHANNELS === 'public' ? `dars-call-lt${randomUUID().slice(0, 12)}` : `dars-typing-${s.conv}`;
    const kinds = CHANNELS === 'both' ? [true, false] : [CHANNELS === 'private'];
    const open = (c) => kinds.map((priv) => c.channel(chName(room, priv), { config: { private: priv, broadcast: { self: false } } }));
    const A = open(s.c), B = open(s.tutor.c);
    const join = (ch) => new Promise((r) => { ch.subscribe((st) => st === 'SUBSCRIBED' && r(true)); setTimeout(() => r(false), 15000); });
    const seenB = new Set(), seenA = new Set();
    for (const b of B) b.on('broadcast', { event: 'ping' }, ({ payload }) => { if (seenB.has(payload.i)) return; seenB.add(payload.i); for (const x of B) x.send({ type: 'broadcast', event: 'pong', payload }); });
    const waits = new Map();
    for (const a of A) a.on('broadcast', { event: 'pong' }, ({ payload }) => { if (seenA.has(payload.i)) return; seenA.add(payload.i); const w = waits.get(payload.i); if (w) { waits.delete(payload.i); rtts.push(Date.now() - payload.t); w(); } });
    const joined = await Promise.all([...B, ...A].map(join));
    if (joined.some((x) => !x)) { failed++; for (const c of A) await s.c.removeChannel(c); for (const c of B) await s.tutor.c.removeChannel(c); return; }
    for (let i = 0; i < 10; i++) {
      await Promise.race([new Promise((r) => { waits.set(i, r); for (const a of A) a.send({ type: 'broadcast', event: 'ping', payload: { i, t: Date.now() } }); }), sleep(5000)]);
      if (waits.delete(i)) failed++;
      await sleep(200);
    }
    for (const c of A) await s.c.removeChannel(c);
    for (const c of B) await s.tutor.c.removeChannel(c);
  }));
  return { pairs: S.length, ...stats(rtts), lost_or_failed: failed };
}

// ---------------------------------------------------------------- 7. lesson room (19 Dec, build 87)
// Like the app when a lesson starts: both sides record "join", mark the room open, read the room's files, open the
// call channel (dars-call-lesson-<id>) and the room channel (dars-room-lesson-<id>), then draw on the board (ROOM_RATE
// board messages a second each way), bounce call-signalling pings, send one attendance heartbeat and leave.
// Channels follow CHANNELS: private (after batch L), both (build 87 now: private + public twin), public (old builds).
async function lessonRoom() {
  report.phases.room = [];
  const byId = new Map(bots.filter((b) => b.uid).map((b) => [b.uid, b]));
  for (const P of ROOM_PAIRS) {
    const made = await admin.rpc('loadtest_room_lessons', { p_pairs: P });
    if (made.error) { report.phases.room.push({ pairs: P, error: 'loadtest_room_lessons: ' + made.error.message }); break; }
    const pairs = (made.data || []).map((r) => ({ lesson: r.lesson, s: byId.get(r.student), t: byId.get(r.tutor) })).filter((p) => p.s && p.t);
    const kinds = CHANNELS === 'both' ? [true, false] : [CHANNELS !== 'public'];
    const statuses = {}; const joinMs = []; const opens = [];
    const delays = []; let sent = 0, sendRefused = 0, wrongRoom = 0; const seen = new Set();
    const pingRtt = []; let pingLost = 0;
    const sides = pairs.flatMap((p) => [{ p, me: p.s, tutor: false }, { p, me: p.t, tutor: true }]);
    const t0 = now();
    const before = await dbStats();
    // 1. open the room: attendance join, mark room, files (the app does these as the room opens)
    await pool(sides, 50, async (x) => {
      opens.push(await timed(() => x.me.c.rpc('log_lesson_attendance', { p_lesson: x.p.lesson, p_event: 'join', p_device: 'loadtest' })));
      opens.push(await timed(() => x.me.c.rpc('mark_lesson_room', { p_lesson: x.p.lesson })));
      opens.push(await timed(() => x.me.c.rpc('lesson_room_files', { p_lesson: x.p.lesson })));
    });
    // 2. join both channels (and the public twin with CHANNELS=both)
    await pool(sides, 50, async (x) => {
      x.ch = [];
      for (const topic of [`dars-call-lesson-${x.p.lesson}`, `dars-room-lesson-${x.p.lesson}`]) {
        for (const priv of kinds) {
          const ch = x.me.c.channel(chName(topic, priv), { config: { private: priv, broadcast: { self: false } } });
          if (topic.startsWith('dars-room-')) {
            ch.on('broadcast', { event: 'r' }, ({ payload }) => {
              if (!payload || payload.lesson !== x.p.lesson) { wrongRoom++; return; }
              if (payload.tutor === x.tutor) return;
              const k = payload.id; if (seen.has(k)) return; seen.add(k); delays.push(Date.now() - payload.t);
            });
          } else {
            ch.on('broadcast', { event: 'ping' }, ({ payload }) => { if (x.tutor) for (const c of x.ch.filter((c) => c.topic.includes('-call-'))) c.send({ type: 'broadcast', event: 'pong', payload }); });
            ch.on('broadcast', { event: 'pong' }, ({ payload }) => { if (!x.tutor) { const w = x.waits?.get(payload.i); if (w) { x.waits.delete(payload.i); pingRtt.push(Date.now() - payload.t); w(); } } });
          }
          const j0 = now();
          const ok = await new Promise((r) => {
            let done = false; const fin = (v) => { if (!done) { done = true; r(v); } };
            ch.subscribe((st, err) => { statuses[st] = (statuses[st] || 0) + 1; if (st === 'SUBSCRIBED') fin(true); else if (st !== 'CLOSED') { if (err) statuses['err: ' + String(err.message || err).slice(0, 80)] = (statuses['err: ' + String(err.message || err).slice(0, 80)] || 0) + 1; fin(false); } });
            setTimeout(() => fin(false), 20000);
          });
          if (ok) { joinMs.push(now() - j0); x.ch.push({ ch, topic: (priv ? 'p:' : 'o:') + topic, send: (m) => ch.send(m) }); }
          else { statuses.join_failed = (statuses.join_failed || 0) + 1; try { await x.me.c.removeChannel(ch); } catch {} }
        }
      }
    });
    const joinSec = (now() - t0) / 1000;
    const inRoom = sides.filter((x) => x.ch.some((c) => c.topic.includes('-room-'))).length;
    // 3. draw on the board both ways, ping the call channel, one attendance heartbeat
    const end = Date.now() + ROOM_SECONDS * 1000;
    const beats = [];
    await Promise.all([
      ...sides.map(async (x) => {
        const room = x.ch.filter((c) => c.topic.includes('-room-'));
        if (!room.length) return;
        let k = 0;
        while (Date.now() < end) {
          const payload = { lesson: x.p.lesson, tutor: x.tutor, id: `${x.p.lesson}-${x.tutor ? "t" : "s"}-${k++}`, t: Date.now(), ops: [{ o: 'stroke', pts: Array.from({ length: 20 }, (_, i) => [i, i * 2]) }] };
          sent++;
          const res = await Promise.all(room.map((c) => c.send({ type: 'broadcast', event: 'r', payload }).catch((e) => String(e))));
          if (!res.includes('ok')) sendRefused++;
          await sleep(1000 / ROOM_RATE);
        }
      }),
      ...sides.filter((x) => !x.tutor).map(async (x) => {
        const call = x.ch.filter((c) => c.topic.includes('-call-'));
        if (!call.length) return;
        x.waits = new Map();
        for (let i = 0; i < 5 && Date.now() < end; i++) {
          await Promise.race([new Promise((r) => { x.waits.set(i, r); for (const c of call) c.send({ type: 'broadcast', event: 'ping', payload: { i, t: Date.now() } }); }), sleep(5000)]);
          if (x.waits.delete(i)) pingLost++;
          await sleep(3000);
        }
      }),
      (async () => { await sleep(Math.min(ROOM_SECONDS * 500, 30000)); await pool(sides, 50, async (x) => beats.push(await timed(() => x.me.c.rpc('log_lesson_attendance', { p_lesson: x.p.lesson, p_event: 'here', p_device: 'loadtest' })))); })(),
    ]);
    await sleep(5000); // late deliveries
    const after = await dbStats();
    // 4. leave
    const leaves = await pool(sides, 50, async (x) => {
      for (const c of x.ch) { try { await x.me.c.removeChannel(c.ch); } catch {} }
      return timed(() => x.me.c.rpc('log_lesson_attendance', { p_lesson: x.p.lesson, p_event: 'leave', p_device: 'loadtest' }));
    });
    const row = { pairs: P, people: sides.length, in_room: inRoom, join_seconds: +joinSec.toFixed(1), channel_join_ms: stats(joinMs), statuses,
      room_open_calls: summarize(opens), board_messages_sent: sent, delivered: delays.length, lost: Math.max(0, sent - delays.length), send_refused: sendRefused,
      board_delay_ms: stats(delays), wrong_room: wrongRoom, call_ping_ms: stats(pingRtt), call_ping_lost: pingLost,
      heartbeat: summarize(beats), leave: summarize(leaves), db_before: before, db_after: after };
    report.phases.room.push(row); log('room', JSON.stringify(row));
    await sleep(3000);
  }
}

// ---------------------------------------------------------------- report
function markdown() {
  const p = report.phases; const L = [];
  L.push('# Dars load test (dars-test)', '', `Started ${report.started}, ${STUDENTS} students + ${TUTORS} tutors, ${RATE} messages/s for ${SECONDS}s per level. Live channels: ${CHANNELS}. Chat delivery: ${CHAT === 'broadcast' ? 'private broadcast (new builds)' : 'postgres_changes (builds up to 87)'}.`, '');
  const ms = (s) => s?.n ? `${s.p50} / ${s.p95} / ${s.max} ms (n=${s.n})` : '–';
  if (p.accounts) L.push(`**Accounts:** ${p.accounts.created} created, ${p.accounts.reused} reused, ${p.accounts.failed} failed. Prepared: ${JSON.stringify(p.accounts.prepare)}`);
  if (p.sign_in) L.push(`**Sign-in burst:** ${p.sign_in.n} ok, ${p.sign_in.failed} failed in ${p.sign_in.seconds}s (${p.sign_in.per_minute}/min). Rate-limit replies: ${p.sign_in.rate_limited_replies}${p.sign_in.first_rate_limit ? `, first after ${p.sign_in.first_rate_limit.after_s}s with ${p.sign_in.first_rate_limit.signed_in_before} signed in` : ''}. Time p50/p95/max: ${ms(p.sign_in)}`);
  if (p.browse) L.push(`**Search tutors:** ${ms(p.browse.search)}, failed ${p.browse.search.failed}  `, `**Open profile:** ${ms(p.browse.profile)}, failed ${p.browse.profile.failed}  `, `**Tutor calendar:** ${ms(p.browse.schedule)}, failed ${p.browse.schedule.failed}`);
  if (p.booking) L.push(`**Booking:** ${ms(p.booking)}, failed ${p.booking.failed} ${JSON.stringify(p.booking.errors)}; statuses ${JSON.stringify(p.booking.statuses)}; double bookings refused ${p.booking.double_bookings_refused}`);
  if (p.chats) L.push(`**Start chat:** ${ms(p.chats.start_conversation)}, failed ${p.chats.start_conversation.failed}`);
  if (p.storm) L.push(`**Search storm:** ${p.storm.requests} searches (${STORM} per student, all at once) in ${p.storm.seconds}s = ${p.storm.per_second}/s; each ${ms(p.storm)}, failed ${p.storm.failed} ${JSON.stringify(p.storm.errors)}`);
  if (p.slot_race) L.push(`**Same-slot race:** ${p.slot_race.students} students booked the same slot at once: ${p.slot_race.won} won (must be 1), ${p.slot_race.refused} refused`);
  if (p.uploads) L.push(`**Uploads:** ${p.uploads.files} × 1 MB at once: ${p.uploads.mb_per_second} MB/s, each ${ms(p.uploads)}, failed ${p.uploads.failed}`);
  if (p.online?.length) {
    L.push('', '| Online | Connected (failed) | Messages sent / delivered / lost | Delivery delay p50 / p95 / max | Send time p50 | Wrong person | Call signalling round trip p50 / p95 | DB connections | ', '|---|---|---|---|---|---|---|---|');
    for (const r of p.online) L.push(`| ${r.level} | ${r.connected} (${r.connect_failed}) in ${r.connect_seconds}s | ${r.messages_sent} / ${r.delivered} / ${r.lost} | ${r.delivery_ms.n ? `${r.delivery_ms.p50} / ${r.delivery_ms.p95} / ${r.delivery_ms.max} ms` : '–'} | ${r.send_ms.p50 ?? '–'} ms | ${r.wrong_person} | ${r.call_signalling_round_trip_ms.p50 ?? '–'} / ${r.call_signalling_round_trip_ms.p95 ?? '–'} ms (${r.call_signalling_round_trip_ms.pairs} pairs, ${r.call_signalling_round_trip_ms.lost_or_failed} lost) | ${r.db_after?.connections} |`);
  }
  if (p.soak) L.push('', `**Soak (${p.soak.seconds}s with ${p.soak.online} online, chatting 3/s + searching + calls):** ${p.soak.messages_sent} sent / ${p.soak.delivered} delivered / ${p.soak.lost} lost; delay ${ms(p.soak.delivery_ms)}; median delay each minute ${JSON.stringify(p.soak.delivery_p50_each_minute)} ms; wrong person ${p.soak.wrong_person}; searches ${ms(p.soak.searches)}, failed ${p.soak.searches.failed}; call set-up ${p.soak.call_round_trip_p50} ms over ${p.soak.call_rounds} rounds, ${p.soak.call_lost} lost; database ${JSON.stringify(p.soak.db)}`);
  if (p.room?.length) {
    L.push('', `**Lesson room** (${ROOM_SECONDS}s each, ${ROOM_RATE} board messages/s each way, call + room channels: ${CHANNELS}; ${TUTORS} tutors share the rooms):`, '',
      '| Pairs (people) | In room | Join time p50 / p95 | Room open calls p50 / p95 (failed) | Board sent / delivered / lost (refused) | Board delay p50 / p95 / max | Call ping p50 / p95 (lost) | Heartbeat p50 (failed) | DB connections | Channel replies |',
      '|---|---|---|---|---|---|---|---|---|---|');
    for (const r of p.room) {
      if (r.error) { L.push(`| ${r.pairs} | ${r.error} |||||||||`); continue; }
      L.push(`| ${r.pairs} (${r.people}) | ${r.in_room} in ${r.join_seconds}s | ${r.channel_join_ms.p50 ?? '–'} / ${r.channel_join_ms.p95 ?? '–'} ms | ${r.room_open_calls.p50 ?? '–'} / ${r.room_open_calls.p95 ?? '–'} ms (${r.room_open_calls.failed}) | ${r.board_messages_sent} / ${r.delivered} / ${r.lost} (${r.send_refused}) | ${r.board_delay_ms.n ? `${r.board_delay_ms.p50} / ${r.board_delay_ms.p95} / ${r.board_delay_ms.max} ms` : '–'} | ${r.call_ping_ms.p50 ?? '–'} / ${r.call_ping_ms.p95 ?? '–'} ms (${r.call_ping_lost}) | ${r.heartbeat.p50 ?? '–'} ms (${r.heartbeat.failed}) | ${r.db_after?.connections} | ${JSON.stringify(r.statuses)} |`);
    }
  }
  if (p.error) L.push('', `**Stopped early:** ${p.error}`);
  L.push('', 'Times are from a GitHub server (USA) to the project in Frankfurt, so every figure includes that distance. Check Supabase → dars-test → Reports for the processor graph during the run.');
  return L.join('\n');
}

try {
  log('target', URL_);
  await accounts(); await signIns(); await browse(); await storm(); await booking(); await slotRace(); await chats(); await online(); await soak(); if (ROOM_PAIRS.length) await lessonRoom();
} catch (e) { report.phases.error = String(e?.message || e); console.error(e); }
finally {
  if (RESET_AFTER) { const r = await admin.rpc('loadtest_reset'); report.reset_after = r.data ?? r.error?.message; }
  for (const b of bots) { try { await b.c?.removeAllChannels(); } catch {} }
  const md = markdown();
  writeFileSync('report.json', JSON.stringify(report, null, 2)); writeFileSync('report.md', md);
  // 19 Dec: keep the report on dars-test too (table loadtest_reports), so it can be read without the artifact.
  try { const r = await admin.rpc('loadtest_save_report', { p_report: report, p_summary: md }); console.log('report saved on dars-test:', r.data ?? r.error?.message); } catch (e) { console.log('report not saved on dars-test:', String(e)); }
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, md + '\n');
  console.log('\n' + md);
  process.exit(report.phases.error ? 1 : 0);
}
