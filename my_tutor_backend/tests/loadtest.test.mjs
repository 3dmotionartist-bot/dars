// Load test scripts (my_tutor_backend/loadtest): static checks, no network. 19 Dec (build 87): lesson room + report.
import { readFileSync } from "node:fs";
const here = new URL("../loadtest/", import.meta.url);
const run = readFileSync(new URL("run.mjs", here), "utf8");
const setup = readFileSync(new URL("setup.sql", here), "utf8");
const wf = readFileSync(new URL("../../.github/workflows/loadtest.yml", here), "utf8");
const can = readFileSync(new URL("../supabase/migrations/20261218000047_tester18dec.sql", here), "utf8");
let n = 0;
const ok = (c, m) => { if (!c) { console.error("FAIL " + m); process.exit(1); } n++; console.log("ok   " + m); };

ok(/LIVE_REF = 'upfaylwpfnqplmqqngoj'/.test(run) && /process\.exit\(2\)/.test(run), "the bots stop at once on the live project");
ok((setup.match(/not like '%@loadtest\.dars\.invalid'/g) || []).length >= 2, "setup.sql and the room lessons refuse a project with real accounts");

// Lesson room channels are names the server lets a lesson's two people into
ok(run.includes("`dars-call-lesson-${x.p.lesson}`") && run.includes("`dars-room-lesson-${x.p.lesson}`"), "room bots open dars-call-lesson-<id> and dars-room-lesson-<id>");
ok(/t like 'dars-call-%'/.test(can) && /t like 'dars-room-%'/.test(can) && /room like 'lesson-%'/.test(can) && /is_lesson_member\(substring\(room from 8\)\)/.test(can),
  "realtime_can_join lets lesson members into dars-call-lesson-<id> / dars-room-lesson-<id>");
ok(/const chName = \(topic, priv\) => \(priv \? `priv:\$\{topic\}` : topic\)/.test(run) && (run.match(/channel\(chName\(/g) || []).length === 3,
  "private channels are opened as priv:<topic>, like the app (session 1), in chat, call signalling and the lesson room");
ok(/if t like 'priv:%' then t := substring\(t from 6\)/.test(can), "realtime_can_join reads priv:<topic> as <topic>");
ok(/const kinds = CHANNELS === 'both' \? \[true, false\] : \[CHANNELS !== 'public'\]/.test(run), "room channels are private (private), private + public twin (both) or public (public)");
ok(/'log_lesson_attendance', \{ p_lesson: x\.p\.lesson, p_event: 'join'/.test(run) && /p_event: 'here'/.test(run) && /p_event: 'leave'/.test(run)
  && /'mark_lesson_room'/.test(run) && /'lesson_room_files'/.test(run), "room bots do what the app does: join, mark room, files, heartbeat, leave");
ok(run.includes('id: `${x.p.lesson}-${x.tutor ? "t" : "s"}-${k++}`'), "a board message is counted per room, so a tutor bot in several rooms is not counted once");
ok(/await soak\(\); if \(ROOM_PAIRS\.length\) await lessonRoom\(\);/.test(run), "the room runs after the 30 Nov phases, which stay unchanged");

// 19 Dec chat broadcast: CHAT input
ok(/const CHAT = process\.env\.CHAT === 'broadcast' \? 'broadcast' : 'postgres'/.test(run), "CHAT is postgres (builds up to 87) unless broadcast is asked for");
ok(/ch\.on\('broadcast', \{ event: 'message' \}, \(m\) => onMsg\(b, m\?\.payload\)\)/.test(run) && /const priv = CHAT === 'broadcast' \|\| CHANNELS !== 'public'/.test(run),
  "with CHAT=broadcast the bots hear chat as a private broadcast on priv:dars-<me>, like new builds");
ok(/table: 'notifications', filter: `user_id=eq\.\$\{b\.uid\}`/.test(run), "… and keep only their own notifications on the change feed, like the app");
ok(/chat:\n\s+description:[^\n]*\n\s+type: choice\n\s+options: \[postgres, broadcast\]\n\s+default: postgres/.test(wf) && /CHAT: \$\{\{ inputs\.chat \}\}/.test(wf),
  "the workflow has the chat input (default postgres) and passes it on");
const mig = readFileSync(new URL("../supabase/migrations/20261219000049_chat_broadcast.sql", here), "utf8");
ok(mig.includes("perform realtime.send(row_json, ev, 'priv:dars-' || member::text, true)"), "the server sends each message to priv:dars-<member>, the topic the bots and the app join");

// ROOM input
const int = (v, d) => { const x = parseInt(v ?? "", 10); return Number.isFinite(x) && x > 0 ? x : d; };
const rs = new Function("int", run.match(/function roomSettings[\s\S]*?\n}/)[0] + "; return roomSettings;")(int);
ok(JSON.stringify(rs(undefined)) === "[[5,10,25,50,100],30,5]", "ROOM default: 5, 10, 25, 50, 100 pairs, 30 s, 5 board messages a second");
ok(JSON.stringify(rs("25,50;45;8")) === "[[25,50],45,8]" && JSON.stringify(rs(";30;5")) === "[[],30,5]", "ROOM input is read, empty pairs skips the room");
ok(/room:\n\s+description:[^\n]*\n\s+default: '5,10,25,50,100;30;5'/.test(wf) && /ROOM: \$\{\{ inputs\.room \}\}/.test(wf), "the workflow has the room input and passes it on");
ok((wf.match(/^      [a-z_]+:\n        (description|type)/gm) || []).length <= 10, "the workflow keeps GitHub's limit of 10 inputs");

// Room lessons and the saved report: only the secret key, bots only
ok(/create or replace function public\.loadtest_room_lessons\(p_pairs int\)/.test(setup) && /notes = 'loadtest-room'/.test(setup) && /'confirmed', 0, 'loadtest-room'/.test(setup),
  "loadtest_room_lessons makes confirmed lessons happening now, marked loadtest-room, and removes the old ones first");
ok(/alter table public\.loadtest_reports enable row level security/.test(setup), "loadtest_reports is closed to app users");
ok(/revoke execute on function public\.loadtest_room_lessons\(int\), public\.loadtest_save_report\(jsonb, text\) from public, anon, authenticated/.test(setup)
  && /grant execute on function public\.loadtest_room_lessons\(int\), public\.loadtest_save_report\(jsonb, text\) to service_role/.test(setup),
  "room lessons and report saving: secret key only");
ok(/admin\.rpc\('loadtest_save_report', \{ p_report: report, p_summary: md \}\)/.test(run), "every run keeps its report on dars-test");
console.log(`${n} load test checks passed`);
