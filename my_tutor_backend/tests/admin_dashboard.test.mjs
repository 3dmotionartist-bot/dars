// Round I1b: dashboard money rounding, "Adjust balance" in pounds, calls switch, panels with their own errors.
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import assert from "node:assert/strict";
const require = createRequire(import.meta.url);
const here = new URL("../../my_tutor_admin/", import.meta.url);
const M = require(new URL("money.js", here).pathname);
const app = readFileSync(new URL("app.js", here), "utf8");
const html = readFileSync(new URL("index.html", here), "utf8");
let n = 0;
const ok = (cond, label) => { assert.ok(cond, label); n++; console.log("ok   " + label); };

ok(M.usdToSyp(24.33, 150) === 3650 && M.usdToSyp(24.330000000000002, 150) === 3650 && M.usdToSyp(24.329999999999998, 150) === 3650,
  "24.33 $ × 150 = 3,649.5 → 3,650 whatever the float noise (was 3,649 on one screen, 3,650 on another)");
ok(M.usdToSyp(-24.33, 150) === -3650 && M.usdToSyp(0, 150) === 0, "negative amounts round the same way");
ok(M.sypToUsd(2400, 150) === 16 && M.sypToUsd(1000, 150) === 6.666667, "2,400 pounds typed → $16 stored (was $2,400); 1,000 → $6.666667 (6 decimals)");
ok(M.usdToSyp(24.33 + M.sypToUsd(500, 150), 150) === 4150 && M.usdToSyp(M.sypToUsd(500, 150), 150) === 500,
  "Round I1c: 3,650 + 500 pounds shows 4,150 (was 4,149), and 500 pounds round-trips");
ok(/storageKey: ADMIN_KEY/.test(app) && /const ADMIN_KEY = "dars-admin-auth"/.test(app),
  "Round I1c: the dashboard keeps its sign-in under its own name, apart from the web app on the same site");
ok(/\$\{usdAmt > 0 \? "\+" : ""\}\$\{money\(usdAmt\)\}/.test(app), "Round I1c: a deduction shows its minus sign in both amounts");
ok(M.sypToUsd(25, 0) === 25, "with no rate the amount is in dollars");
ok(M.isLargeAdjust(150) && M.isLargeAdjust(-150) && !M.isLargeAdjust(100), "over $100 (15,000 pounds at 150) needs the extra tick");
ok(html.indexOf('src="money.js"') > 0 && html.indexOf('src="money.js"') < html.indexOf('src="app.js"'), "money.js loads before app.js");
ok(/amountLabel: rate > 0 \? t\("adjust_amount_syp"\)/.test(app) && /api\.walletAdjust\(id, usdAmt, note\)/.test(app),
  "Adjust balance: typed in pounds, the converted dollars are sent, after a second confirm");
ok((app.match(/adjust_amount_syp: "/g) || []).length === 2, "…with Arabic and English labels");
ok(/\["chat_calls_anytime", "s_calls", "calls", "s_calls_h"\]/.test(app) && (app.match(/calls_lesson_only: "/g) || []).length === 2,
  "Settings → Calls in chat: Only during the lesson / Any time");
ok(/rpc\("admin_setting_history", \{ p_key: "chat_calls_anytime"/.test(app), "…shows who changed it and when");
ok(/Promise\.allSettled/.test(app) && !/await Promise\.all\(missing/.test(app), "one failing list no longer empties the whole page");
ok(/S\.err\.deletions \?/.test(app) && /S\.err\.students \? loadErr\("students"\)/.test(app), "the Students page shows each panel's own error");
ok(/\["tutor_lessons_computer_only", "s_comp_only", "bool", "s_comp_only_h"\]/.test(app) && /case "phone-lessons"/.test(app)
  && (app.match(/phone_lessons_on: "/g) || []).length === 2, "Batch 2: Settings switch 'Tutors teach from the computer' + per-tutor exception button");
// Batch 3
const call = readFileSync(new URL("../my_tutor_call/index.html", here), "utf8");
const sri = (call.match(/supabase\.js" integrity="(sha384-[A-Za-z0-9+/=]+)"/) || [])[1];
ok(sri && app.includes(`const SUPABASE_SRI = "${sri}"`) && /loadScript\(SUPABASE_CDN, SUPABASE_SRI\)/.test(app) && /s\.integrity = integrity; s\.crossOrigin = "anonymous"/.test(app),
  "Batch 3 (05.1): the Supabase library is loaded with the same integrity hash as the call page");
ok(!/type="password"[^>]*id="login-pass"|id="login-pass"[^>]*type="password"/.test(app) && /pwInput\('id="login-pass"/.test(app) && /pwInput\('id="dlg-text"/.test(app)
  && /case "eye":/.test(app) && (app.match(/pw_show: "/g) || []).length === 2, "Batch 3 (3.1): every password box has the show / hide eye");
ok(/agechanges: \(\) => sb\.from\("admin_age_changes"\)/.test(app) && /rpc\("decide_age_change", \{ p_id: Number\(id\), p_approve: ok \}\)/.test(app)
  && /case "age-ok"/.test(app) && /case "age-no"/.test(app) && (app.match(/age_changes: "/g) || []).length === 2,
  "Batch 3 (3.3): Students page lists year-of-birth changes waiting for Dars, with Approve / Refuse");
ok(/\["app_font", "s_font", "font", "s_font_h"\]/.test(app) && /\["hidden_curricula", "s_curricula", "curricula", "s_curricula_h"\]/.test(app)
  && /\["tajawal", "Tajawal"\], \["plex", "IBM Plex Sans Arabic"\]/.test(app) && /rpc\("admin_setting_history", \{ p_key: name\.slice\(5\)/.test(app)
  && (app.match(/s_font: "/g) || []).length === 2 && (app.match(/s_curricula: "/g) || []).length === 2,
  "Batch 3: Settings → App font (Tajawal / IBM Plex Sans Arabic) and the curricula offered, each with the last change");
// Batch 3-fix
ok(/const FRESH = \["agechanges", "deletions"\]/.test(app) && /\(fresh && FRESH\.includes\(n\)\)/.test(app) && /loadPage\(false, true\);\n  \}/.test(app),
  "Batch 3-fix (E.7): year-of-birth changes and deletion requests load again every time the Students page opens");
ok(/addEventListener\("visibilitychange"[\s\S]{0,200}FRESH\.includes\(n\)\)\) loadPage\(false, true\)/.test(app),
  "…and when the dashboard tab comes back to the front");
// Batch 3-fix2
ok(M.usdToSyp(M.sypToUsd(10000, 150), 150) === 10000 && M.usdToSyp(M.sypToUsd(-10000, 150), 150) === -10000
  && M.usdToSyp(M.sypToUsd(9999, 150) + M.sypToUsd(1, 150), 150) === 10000,
  "Batch 3-fix2: +10,000 SYP typed is stored and shown as 10,000 (and −10,000 as −10,000), never 10,001");
ok(/students: \["students", "levels", "deletions", "agechanges", "settings"\]/.test(app) && /if \(S\.data\.settings === undefined\)/.test(app),
  "…the Students page loads the dollar rate, so the balance box is always in pounds (test 1b: it asked for dollars)");
ok(/amountValue: sypRate\(\) > 0 \? sypOf\(r\.amount\)/.test(app) && /const got = amt == null \? null : M\.sypToUsd\(amt, sypRate\(\)\)/.test(app),
  "…a top-up confirmed in pounds uses the same exact conversion (no cents)");
ok(/\.in\("role", \["student", "parent", "admin"\]\)/.test(app) && /r\.role === "admin" \? `<span class="pill">\$\{t\("role_admin"\)\}/.test(app),
  "Batch 3-fix2: admin accounts are listed on the Students page, marked Admin, with Adjust balance (no block / password buttons)");
// Launch fixes (test 1c)
ok(/const attDevice = \(a\) =>/.test(app) && /fmtTime\(a\.at\)\}\$\{esc\(attDevice\(a\)\)\}/.test(app) && /dev_windows: "تطبيق ويندوز"/.test(app) && /dev_android: "Android app"/.test(app),
  "Launch fixes (C.5): Admin → Lessons shows the device of each join / leave");
ok(/S\.loadedAt = new Date\(\)/.test(app) && /id="updated-at">\$\{t\("updated_at"\)\} \$\{fmtTime\(S\.loadedAt\)\}/.test(app),
  "Launch fixes: the top bar shows when the lists were last loaded (Updated hh:mm) next to Refresh");
ok(/const AUTO_REFRESH_MS = 60000/.test(app) && /setInterval\(\(\) => \{ if \(document\.visibilityState === "visible" && idle\(\)\) loadPage\(true, false, true\); \}, AUTO_REFRESH_MS\)/.test(app)
  && /const idle = \(\) => S\.user && !S\.dialog && !S\.drawer/.test(app),
  "…and the open page reloads every minute and when the tab comes back — never over an open dialog or while typing");
ok(/async function act\(fn, reloadNames, msg\)[\s\S]{0,300}await loadPage\(true\)/.test(app), "…and after every action");
// Batch 6 (9.5)
ok(/setRecordChecked: \(id, on\) => rpc\("admin_set_record_checked", \{ p_tutor: id, p_checked: on \}\)/.test(app)
  && /case "record-check": act\(\(\) => api\.setRecordChecked\(id, el\.dataset\.on === "1"\), \["tutors"\]\)/.test(app)
  && /data-act="record-check"/.test(app) && (app.match(/record_on: "/g) || []).length === 2 && (app.match(/record_off: "/g) || []).length === 2,
  "Batch 6 (9.5): the tutor drawer switches the «تم التحقق من السجل» badge on and off");
ok(/esc\(r\.first_lesson_text \|\| "—"\)/.test(app) && (app.match(/f_first_lesson_text: "/g) || []).length === 2,
  "Batch 6 (9.5): the drawer shows the first-lesson text, and a waiting change to it has its own label");
// Batch 11 (14.10)
ok(/"reports", "library", "leads", "catalog", "config"\]/.test(app) && /\["g_quality", \["reviews", "reports", "library", "leads"\]\]/.test(app)
  && /library: pageLibrary/.test(app) && / library: "المكتبة"/.test(app) && / library: "Library"/.test(app),
  "Batch 11 (14.10): a Library page in the menu, in Arabic and English");
ok(/library: \["lib_pending", "lib_approved", "lib_dars", "lib_reported", "subjects"\]/.test(app)
  && /if \(name\.startsWith\("lib_"\)\) return rpc\("admin_library_items", \{ p_state: name\.slice\(4\) \}\)/.test(app),
  "…its four lists (waiting, in the library, Dars items, reported) come from admin_library_items");
ok(/reviewLibrary: \(id, ok, note\) => rpc\("admin_review_teach_item", \{ p_id: id, p_ok: ok, p_note: note \|\| null \}\)/.test(app)
  && /case "lib-ok": act\(\(\) => api\.reviewLibrary\(id, true\), LIB_LISTS\)/.test(app)
  && /case "lib-no": ask\(\{[^\n]*required: true, run: \(v\) => act\(\(\) => api\.reviewLibrary\(id, false, v\), LIB_LISTS\)/.test(app),
  "…Approve, or Reject with a reason the tutor receives");
ok(/archiveLibrary: \(id\) => rpc\("archive_teach_item", \{ p_id: id \}\)/.test(app) && /case "lib-archive": ask\(/.test(app),
  "…Remove hides an item after a confirm (nothing is deleted)");
ok(/const path = "dars\/" \+ crypto\.randomUUID\(\) \+ "\/" \+ safeFileName\(file\.name\)/.test(app)
  && /sb\.storage\.from\("library"\)\.upload\(path, file/.test(app) && /file_path: "library\/" \+ path/.test(app)
  && /rpc\("admin_save_library_item", \{ p_item: item \}\)/.test(app),
  "…Add a Dars item uploads the file to the private library bucket under dars/ and saves it approved");
ok(/const LIB_MAX_BYTES = 20 \* 1024 \* 1024/.test(app) && /LIB_MIMES = \["application\/pdf", "image\/jpeg", "image\/png", "image\/webp"\]/.test(app)
  && /if \(!file && !val\("note"\)\) return toast\(t\("lib_need"\), true\)/.test(app),
  "…same file limits as the server (20 MB, PDF or picture), and a file or text is needed");
ok((app.match(/lib_rule: "/g) || []).length === 2 && (app.match(/t_teach_item: "/g) || []).length === 2,
  "…the rights rule is shown on the page, and a report on a library item is labelled on the Reports page");
{
  const vm = await import("node:vm"); const ctx = { window: {} }; vm.createContext(ctx);
  vm.runInContext(readFileSync(new URL("demo-data.js", here), "utf8"), ctx);
  const items = ctx.window.DARS_DEMO.teach_items || [];
  ok(items.some((x) => x.library === "pending") && items.some((x) => !x.owner_id) && items.some((x) => x.reports > 0),
    "…the demo shows an item in each list");
}
// Session 1 (12): the TURN password is never written into the page
ok(/\["turn_credential", "s_turn_pass", "secret"\]/.test(app) && /kind === "secret"/.test(app)
  && /type="password" autocomplete="new-password" dir="ltr" value=""/.test(app) && /case "secret-replace"/.test(app),
  "Session 1 (12): Settings shows the TURN password only as set / not set, with a Replace button and an empty field");
ok(/if \(kind === "secret"\) \{ if \(!el\.hidden && el\.value\.trim\(\)\) out\[key\] = el\.value\.trim\(\); return; \}/.test(app),
  "…Save keeps the old password unless Replace was pressed and a new one typed");
ok((app.match(/secret_replace: "/g) || []).length === 2, "…with Arabic and English labels");
{
  // render check: the value never appears in the settings HTML
  const m = app.match(/const input = kind === "secret"\n\s*\? (`[\s\S]*?`)\n\s*\+ (`[\s\S]*?`)\n\s*\+ (`[\s\S]*?`)\n/);
  ok(m && !/\$\{[^}]*\bv\b(?!\s*\?)[^}]*\}/.test(m[2]) && !m.slice(1).join("").includes("esc(v"), "…the HTML for it never uses the stored value");
}
new (await import("node:vm")).Script(app);
ok(true, "app.js parses");
console.log(`${n} dashboard checks passed`);
