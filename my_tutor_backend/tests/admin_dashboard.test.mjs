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
ok(/const FRESH = \["agechanges", "deletions"(?:, "[a-z_]+")*\]/.test(app) && /\(fresh && FRESH\.includes\(n\)\)/.test(app) && /loadPage\(false, true\);\n  \}/.test(app),
  "Batch 3-fix (E.7): year-of-birth changes and deletion requests load again every time the Students page opens");
ok(/addEventListener\("visibilitychange"[\s\S]{0,200}FRESH\.includes\(n\)\)\) loadPage\(false, true\)/.test(app),
  "…and when the dashboard tab comes back to the front");
// Batch 3-fix2
ok(M.usdToSyp(M.sypToUsd(10000, 150), 150) === 10000 && M.usdToSyp(M.sypToUsd(-10000, 150), 150) === -10000
  && M.usdToSyp(M.sypToUsd(9999, 150) + M.sypToUsd(1, 150), 150) === 10000,
  "Batch 3-fix2: +10,000 SYP typed is stored and shown as 10,000 (and −10,000 as −10,000), never 10,001");
ok(/students: \["students", "levels", "deletions", "agechanges", "settings"(, "packages")?\]/.test(app) && /if \(S\.data\.settings === undefined\)/.test(app),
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
ok(/"reports", "library", "leads", (?:"invites", )?(?:"aiassist", )?"catalog", "config"\]/.test(app) && /\["g_quality", \["reviews", "reports", "library", "leads"(?:, "invites")?(?:, "aiassist")?\]\]/.test(app)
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
// Build 83 (17 Dec): every setting shows its last change; labels in both languages; payment deadline; packages; refund box
{
  const i18n = new Function("return " + app.match(/const I18N = (\{[\s\S]*?\n  \});\n/)[1])();
  const settings = new Function("return " + app.match(/const SETTINGS = (\[[\s\S]*?\n  \]);\n/)[1])();
  const missing = [];
  for (const [key, label, , help] of settings) {
    for (const lang of ["ar", "en"]) {
      if (typeof i18n[lang][label] !== "string" || !i18n[lang][label]) missing.push(lang + ":" + label + " (" + key + ")");
      if (typeof i18n[lang][help || label + "_h"] !== "string") missing.push(lang + ":" + (help || label + "_h") + " (" + key + ")");
    }
  }
  ok(settings.length > 30 && !missing.length, "Build 83 (10.2): every setting has its label and help in Arabic and English" + (missing.length ? " — missing " + missing.join(", ") : ""));
  ok(/const helpText = \(key\) => \(key in I18N\[S\.lang\]/.test(app) && /const h = helpText\(help \|\| label \+ "_h"\)/.test(app) && !/t\(label \+ "_h"\)/.test(app),
    "…and a missing help line is left out, never shown as a raw name (s_top_up_min_h)");
  ok(/rpc\("admin_settings_last_changes"\)/.test(app) && /config: \["settings", "settings_changes", "curricula"\]/.test(app)
    && /\$\{lastChange\(key, kind\)\}<\/div>`;/.test(app) && (app.match(/never_changed: "/g) || []).length === 2,
    "…every setting shows «Last change: name · time» from one call (admin_settings_last_changes)");
  ok(/if \(v == null \|\| kind === "secret"/.test(app), "…a secret's value is never shown in its last change");
  ok(/\["unpaid_hold_hours", "s_unpaid_hold", "int", "s_unpaid_hold_h"\]/.test(app) && /\["pending_payment_hours", "s_pending", "int"\]/.test(app)
    && /s_pending: "Top-up receipt window \(hours\)"/.test(app),
    "Build 83 (3.5): the booking payment deadline edits unpaid_hold_hours; pending_payment_hours is labelled as the top-up window it is");
  ok(/packages: \(\) => sb\.rpc\("admin_packages", \{\}\)/.test(app) && /rpc\("admin_refund_package", \{ p_package: id, p_note: note \|\| null, p_refund: refund \}\)/.test(app)
    && /case "pk-refund":/.test(app) && /\$\{packagesPanel\(\)\}/.test(app) && (app.match(/pk_refund_info: "/g) || []).length === 2,
    "Build 83 (3a): Students page lists packages with Refund / remove and a box that shows what goes back");
  ok(/rpc\("admin_lesson_refund_preview", \{ p_lesson: id \}\)/.test(app) && /esc\(t\("lesson_n"\)\)\}\$\{esc\(num/.test(app) && /\$\{money\(amt\)\}/.test(app),
    "Build 83 (3b): the lesson refund box shows «Lesson #N» and the amount in pounds with dollars");
  ok(/data-act="report-chat"/.test(app) && /case "report-chat": go\("chats"\); openChat\(id\)/.test(app),
    "Build 83 (3c): a chat report has Open chat, which opens it on the Chats page");
  ok(/"Tutor did not show up": "المدرس لم يحضر"/.test(app) && /esc\(reasonText\(r\.reason\)\)/.test(app),
    "Build 83 (3d): the fixed dispute reasons show in Arabic on the Arabic dashboard");
  const lessonsScreen = readFileSync(new URL("../my_tutor_app/lib/screens/student/lessons_screen.dart", here), "utf8");
  const sent = [...lessonsScreen.matchAll(/disputeLesson\(l, '([^']+)'\)/g)].map((m) => m[1]);
  ok(sent.length >= 3 && sent.every((r) => app.includes(JSON.stringify(r) + ": ")), "…every reason the app sends has its Arabic (" + sent.length + ")");
  ok(/tutor_cancels: by\[r\.user_id\]/.test(app) && (app.match(/tutor_cancels: "/g) || []).length === 2,
    "Build 83 (3e): the tutor list and page show «Cancelled by tutor (180 days)» when the number is there");
  const vm = await import("node:vm"); const ctx = { window: {} }; vm.createContext(ctx);
  vm.runInContext(readFileSync(new URL("demo-data.js", here), "utf8"), ctx);
  const D = ctx.window.DARS_DEMO;
  ok(D.packages.some((p) => p.status === "active") && D.settings_changes.length && D.tutors.some((x) => x.tutor_cancels > 0)
    && D.reports.some((r) => r.target_type === "conversation" && D.conversations.some((c) => c.id === r.target_id)) && D.settings.unpaid_hold_hours === 6,
    "…and the demo shows packages, settings history, tutor cancellations and a chat report that opens");
}
new (await import("node:vm")).Script(app);
ok(true, "app.js parses");
// Feature 4 (20 Dec): invite code settings (start OFF) and the Invites page; the old referral commission is gone
ok(/\["invite_enabled", "s_invite_on", "bool", "s_invite_on_h"\]/.test(app) && /\["invite_discount_pct", "s_invite_pct", "pct", "s_invite_pct_h"\]/.test(app)
  && /\["invite_max_syp", "s_invite_max", "num", "s_invite_max_h"\]/.test(app) && /\["invite_monthly_cap", "s_invite_cap", "int", "s_invite_cap_h"\]/.test(app),
  "Feature 4: Settings → invite code on/off, discount %, largest discount in pounds, monthly cap");
ok(!/referral_commission|s_referral/.test(app), "…and the unused referral commission setting is gone");
ok(/invites: \(\) => sb\.rpc\("admin_invite_redemptions", \{\}\)/.test(app) && /invites: pageInvites/.test(app) && /"leads", "invites"(?:, "aiassist")?\]/.test(app),
  "…the Invite codes page lists every code used (admin_invite_redemptions)");
for (const k of ["s_invite_on", "s_invite_pct", "s_invite_max", "s_invite_cap", "invites", "inv_waiting", "inv_discounted", "inv_rewarded", "inv_no_reward", "inv_reversed", "inv_no_discount",
  "flag_inviter_phone", "flag_second_account", "flag_no_phone_id", "flag_shared_phone", "flag_shared_receipt", "flag_monthly_cap", "flag_not_paid", "flag_inviter_inactive", "flag_cancelled_late"])
  ok((app.match(new RegExp("\\b" + k + ': "', "g")) || []).length === 2, "…text " + k + " in Arabic and English");
{
  const vm2 = await import("node:vm"); const c2 = { window: {} }; vm2.createContext(c2);
  vm2.runInContext(readFileSync(new URL("demo-data.js", here), "utf8"), c2);
  const D2 = c2.window.DARS_DEMO;
  ok(D2.settings.invite_enabled === false && D2.settings.referral_commission === undefined && D2.invites.some((r) => r.flags.includes("second_account")),
    "…the demo starts with the invite code off and shows a flagged code");
}
// Tester 18 Dec: contact details hidden in a tutor's profile texts show as a warning in review
ok(/Number\(r\.contact_flags\) > 0 \? ` <span class="pill bad"/.test(app) && /Number\(r\.contact_flags\) > 0 \? `<div class="pill bad"/.test(app)
  && (app.match(/contact_warn: "/g) || []).length === 2 && (app.match(/contact_warn_h: "/g) || []).length === 2,
  "Tester 18 Dec: the tutor list and the tutor drawer warn when contact details were hidden in the profile");
for (const k of ["profile", "teach_item", "review_card", "homework", "lesson_notes", "lesson_board", "lesson_plan", "lesson_file", "quiz_result", "lesson"])
  ok((app.match(new RegExp("src_" + k + ': "', "g")) || []).length === 2, "…flag source " + k + " has Arabic and English names");
ok(/sb\.channel\("admin-monitor", \{ config: \{ private: true \} \}\)/.test(app), "Tester 18 Dec: the live alerts channel is private (public access is switched off)");
// 20 Dec: Subjects & levels → Add subject (Arabic + English name), the server makes the id
ok(/data-act="add-subject"/.test(app) && /id="new-sar"/.test(app) && /id="new-sen"/.test(app), "20 Dec: Subjects & levels has an Add subject row (Arabic and English name)");
ok(/rpc\("admin_add_subject", \{ p_name_ar: nameAr, p_name_en: nameEn \}\)/.test(app), "…which calls admin_add_subject on the server");
ok(/if \(!nameAr \|\| !nameEn\) \{ toast\(t\("subject_names_needed"\), true\); break; \}/.test(app), "…and asks for both names before sending");
for (const k of ["add_subject", "subject_added", "subject_names_needed", "add_subject_h"])
  ok((app.match(new RegExp(k + ': "', "g")) || []).length === 2, "…text " + k + " in Arabic and English");
ok(/\["subjects", "levels"\]/.test(app) && !/factor[^\n]*input/.test(app.slice(app.indexOf("function pageCatalog"), app.indexOf("const SETTINGS"))),
  "…level price factors stay read-only on that page");
// 20 Dec batch, item 2 (test 10.2): no blinking menu badges after a save
ok(/function dropAfterAct\(reloadNames\) \{[\s\S]{0,200}filter\(\(n\) => !shown\.includes\(n\)\)[\s\S]{0,80}S\.statsStale = true;/.test(app)
  && !/reloadNames\.concat\("stats"\)\.forEach\(\(n\) => delete S\.data\[n\]\)/.test(app),
  "20 Dec (10.2): a save no longer deletes the menu counts; the page's own lists reload in place");
ok(/\(S\.data\.stats === undefined \|\| S\.statsStale\) && S\.page !== "overview"\) \{ S\.statsStale = false; api\.stats\(\)\.then\(\(s\) => \{ S\.data\.stats = s; render\(\); \}\)/.test(app),
  "…the counts are fetched again in the background and the old numbers stay until the new ones arrive");
// 20 Dec batch, item 4: the Today page
ok(/const PAGES = \["today",/.test(app) && /page: "today", mode:/.test(app) && /: "today"\); \/\/ 20 Dec \(4\): Today first/.test(app),
  "20 Dec (4): Today is the first page after sign-in");
ok(/if \(name === "today"\) (?:return rpc\("admin_today", \{ p_hours: 24 \}\)|\{[^\n]*\n\s*const \[d, ages\] = await Promise\.all\(\[rpc\("admin_today", \{ p_hours: 24 \}\))/.test(app) && /function pageToday\(\)/.test(app),
  "…it reads admin_today (last 24 hours)");
for (const k of ["td_pay", "td_refused", "td_expired", "td_calls_failed", "td_crashes", "td_flags", "td_reports", "td_live", "td_invites", "td_problems"])
  ok((app.match(new RegExp(k + ': "', "g")) || []).length === 2, "…" + k + " in Arabic and English");
ok(!/function pageToday\(\)[\s\S]{0,6000}data-act="(approve|reject|refund|flag|problem-status)"/.test(app.slice(app.indexOf("function pageToday()"), app.indexOf("function pageOverview()"))),
  "…read only: no buttons that change anything, only links");
// items 8, 10, 11
ok(/rpc\("admin_tutor_checklists"\)/.test(app) && /label: t\("start_pct"\)/.test(app), "20 Dec (8): Admin -> Tutors shows each tutor's start %");
ok(/rpc\("admin_problem_reports", \{ p_limit: 300 \}\)/.test(app) && /function pageProblems\(\)/.test(app) && /createSignedUrl\(path, 300\)/.test(app),
  "20 Dec (10): Admin -> Problems lists the reports; screenshots open with a 5-minute private link");
ok(/rpc\("admin_export_month", \{ p_kind: kind, p_month: month \}\)/.test(app) && /function pageExport\(\)/.test(app)
  && /\["bookings", "payments", "earnings", "refunds"\]/.test(app), "20 Dec (11): Export page: bookings, payments, tutor earnings and refunds of a month");
ok(html.indexOf('src="csv.js"') > 0 && html.indexOf('src="csv.js"') < html.indexOf('src="app.js"'), "…csv.js loads before app.js");
const C = require(new URL("csv.js", here).pathname);
const csv = C.toCsv([{ lesson: 12, student: "سارة, \"S\"", price_usd: 20 }, { lesson: 13, student: "=HYPERLINK(\"x\")", price_usd: 10.5, extra: "a\nb" }], 150);
const lines = csv.slice(1).split("\r\n");
ok(csv.charCodeAt(0) === 0xfeff, "…the CSV starts with a BOM so Excel reads Arabic");
ok(lines[0] === "lesson,student,price_usd,price_syp,extra,usd_to_syp", "…dollar columns get a pounds twin at the rate used, and the rate column");
ok(lines[1] === '12,"سارة, ""S""",20,3000,,150', "…commas and quotes are quoted");
ok(lines[2].startsWith("13,\"'=HYPERLINK(\"\"x\"\")\",10.5,1575,\"a"), "…a cell that could run as a formula in Excel is made plain text");
ok(C.toCsv([{ a_usd: 1 }], 0).slice(1).split("\r\n")[0] === "a_usd" && C.fileName("payments", "2026-12") === "dars-payments-2026-12.csv", "…no rate: dollars only; file name has the month");
// Feature 7 (21 Dec): lesson recordings
ok(/recordings: \(\) => sb\.rpc\("admin_lesson_recordings", \{\}\)/.test(app) && /recordings: pageRecordings/.test(app) && /"groups", "recordings", "live"/.test(app),
  "Feature 7: Lesson recordings page in the menu, loaded from admin_lesson_recordings");
ok(/case "recording-delete"/.test(app) && /rpc\("admin_delete_lesson_recording", \{ p_recording: id, p_note: note \|\| null \}\)/.test(app) && (app.match(/rec_delete_info: "/g) || []).length === 2,
  "…Delete recording asks first and says it can't be played after (Arabic and English)");
ok(/\["recording_enabled", "s_rec_on", "bool", "s_rec_on_h"\]/.test(app) && /\["recording_keep_days", "s_rec_keep", "int", "s_rec_keep_h"\]/.test(app) && /\["recording_max_minutes", "s_rec_max", "int", "s_rec_max_h"\]/.test(app),
  "…Settings: recording switch, keep days and longest recording");
ok(!/play|audio|signedUrl/i.test(app.slice(app.indexOf("function pageRecordings"), app.indexOf("function pageCatalog"))),
  "…the admin page has no way to play a recording");
// Feature 6 (21 Dec): group lessons
ok(/groups: \(\) => sb\.rpc\("admin_group_lessons", \{\}\)/.test(app) && /groups: pageGroups/.test(app) && /"lessons", "groups", (?:"recordings", )?"live"/.test(app),
  "Feature 6: Group lessons page in the menu, loaded from admin_group_lessons");
ok(/case "group-cancel"/.test(app) && /rpc\("admin_cancel_group_lesson", \{ p_group: id, p_note: note \|\| null \}\)/.test(app) && (app.match(/gr_cancel_info: "/g) || []).length === 2,
  "…Cancel group lesson asks first, says everyone is refunded in full (Arabic and English)");
ok(/\["group_lessons_enabled", "s_group_on", "bool", "s_group_on_h"\]/.test(app) && /\["group_cutoff_hours", "s_group_cut", "int", "s_group_cut_h"\]/.test(app),
  "…Settings: group lessons switch, fewest / most students and the check time");
// Feature 8 (22 Dec): the AI assistant for tutors
ok(/aiassist: \(\) => sb\.rpc\("admin_ai_assistant_usage", \{\}\)/.test(app) && /aiassist: pageAiAssist/.test(app) && /"leads", "invites", "aiassist"\]/.test(app),
  "Feature 8: AI assistant page in the menu, loaded from admin_ai_assistant_usage");
ok(/\["ai_assistant_enabled", "s_aia_on", "bool", "s_aia_on_h"\]/.test(app) && /\["ai_assistant_monthly_budget_usd", "s_aia_budget", "num", "s_aia_budget_h"\]/.test(app)
  && /\["ai_assistant_provider", "s_aia_provider", "text", "s_aia_provider_h"\]/.test(app) && /\["ai_assistant_daily_per_tutor", "s_aia_daily", "int", "s_aia_daily_h"\]/.test(app),
  "…Settings: switch, scope, provider, model, daily limit, monthly budget and prices");
ok(/if \(!\["deepseek", "gemini"\]\.includes\(out\.ai_assistant_provider\)\) out\.ai_assistant_provider = "deepseek"/.test(app)
  && /if \(!\["chosen", "all"\]\.includes\(out\.ai_assistant_scope\)\) out\.ai_assistant_scope = "chosen"/.test(app),
  "…a provider or scope the server doesn't know is never saved");
ok(/case "ai-tutor": case "ai-add"/.test(app) && /api\.saveSettings\(\{ ai_assistant_tutors: next \}\)/.test(app) && /\$\{aiTutorButton\(r\.user_id\)\}/.test(app),
  "…a tutor is chosen or removed from the AI page or the tutor's page");
ok(["s_aia_on", "s_aia_budget", "ai_note", "ai_off", "aiassist"].every((k) => (app.match(new RegExp(`\\b${k}: "`, "g")) || []).length === 2),
  "…every AI assistant word in Arabic and English");
ok(!/draft|prompt|topic/i.test(app.slice(app.indexOf("function pageAiAssist"), app.indexOf("// ------------------------------------------------------------------ safety"))),
  "…the page shows no text a tutor typed and no draft");
// Feature 9 (22 Dec): the premium tutor plan
ok(/premium: \(\) => sb\.rpc\("admin_premium_list", \{\}\)/.test(app) && /premium: pagePremium/.test(app) && /\["g_money", \["payments", "payouts", "premium", "export"\]\]/.test(app),
  "Feature 9: Premium plan page in the money menu, loaded from admin_premium_list");
ok(/\["premium_enabled", "s_pr_on", "bool", "s_pr_on_h"\]/.test(app) && /\["premium_search_lift_enabled", "s_pr_lift", "bool", "s_pr_lift_h"\]/.test(app)
  && /\["premium_wallet_charges_enabled", "s_pr_charges", "bool", "s_pr_charges_h"\]/.test(app),
  "…Settings: three separate switches (whole plan, search lift, wallet charges)");
ok(/\["premium_price_usd", "s_pr_price", "num", "s_pr_price_h"\]/.test(app) && /\["premium_commission_rate", "s_pr_comm", "pct", "s_pr_comm_h"\]/.test(app)
  && /\["premium_lift_points", "s_pr_points", "num", "s_pr_points_h"\]/.test(app) && /\["premium_item_limit", "s_pr_items", "int", "s_pr_items_h"\]/.test(app),
  "…Settings: price, period, grace, lift strength and rules, items, AI extras, commission");
ok(/premiumGrant: \(tutor, days\) => rpc\("admin_premium_grant", \{ p_tutor: tutor, p_days: days \}\)/.test(app)
  && /premiumRefund: \(charge, note, end\) => rpc\("admin_premium_refund", \{ p_charge: Number\(charge\), p_note: note \|\| null, p_end_plan: !!end \}\)/.test(app)
  && /premiumEnd: \(tutor\) => rpc\("admin_premium_end", \{ p_tutor: tutor \}\)/.test(app),
  "…give days, refund a charge (optionally ending the plan) and end a plan call the server");
ok(/case "premium-refund"/.test(app) && /alt: \{ label: t\("pr_refund_end"\)/.test(app) && /case "premium-end"/.test(app) && /danger: true, run: \(\) => act\(\(\) => api\.premiumEnd\(id\)/.test(app),
  "…refund and end ask first; ending is marked as a danger");
ok(/c\.refunded_at\s*\? `<span class="pill">\$\{esc\(t\("pr_refunded"\)\)\}<\/span>`/.test(app), "…a refunded charge shows Refunded and has no second Refund button");
ok(["premium", "pr_off", "pr_note", "pr_refund_info", "pr_end_info", "pr_grant_info", "s_pr_on", "s_pr_lift", "s_pr_charges", "s_pr_comm_h"].every((k) => (app.match(new RegExp(`\\b${k}: "`, "g")) || []).length === 2),
  "…every premium plan word in Arabic and English");
ok(/const FRESH = \[[^\]]*"premium"\]/.test(app) && /S\.page === "recordings" \|\| S\.page === "premium"/.test(app),
  "24 Dec (premium test, note 6): the Premium plan page loads again when opened and every 15 s while open");
// Build 107 (7): the Today counts (refused sign-ups too) load anew when Today opens and every 15 s while it is open
ok(/const FRESH = \[[^\]]*"today"[^\]]*\]/.test(app) && /S\.page === "premium" \|\| S\.page === "today"\) && document\.visibilityState === "visible" && idle\(\)\) loadPage\(true, false, true\)/.test(app),
  "build 107 (7): Today reloads when opened and every 15 s, so a refused sign-up shows without Refresh");
// Build 107 (14): two-step sign-in (TOTP)
const al = app.slice(app.indexOf("async function afterLogin("), app.indexOf("async function boot()"));
ok(/if \(!mfaDone\) \{[\s\S]{0,200}await mfaStep\(\) !== "ok"\) \{ S\.user = null; return render\(\); \}/.test(al) && al.indexOf("mfaStep") < al.indexOf("S.user = { id: user.id"),
  "build 107 (14): after the password, the second step comes before any admin page");
ok(/sb\.rpc\("admin_mfa_state"\)/.test(app) && /if \(!st \|\| !st\.required\) return "ok";/.test(app),
  "…it asks the database whether the step is required (an older database without it works as before)");
ok(/getAuthenticatorAssuranceLevel\(\)[\s\S]{0,120}currentLevel === "aal2"\) return "ok"/.test(app), "…a session that already passed the step goes straight in");
ok(/f\.status === "verified"\)[\s\S]{0,40}if \(ready\) \{ S\.mfa = \{ mode: "verify"/.test(app) && /mfa\.enroll\(\{ factorType: "totp"/.test(app) && /mfa\.unenroll\(\{ factorId: f\.id \}\)/.test(app),
  "…an admin with a code app is asked for a code; the first time, a QR code to scan (an unfinished set-up is removed first)");
ok(/mfa\.challenge\(\{ factorId: m\.factorId \}\)/.test(app) && /mfa\.verify\(\{ factorId: m\.factorId, challengeId: ch\.id, code \}\)/.test(app) && /if \(ve\) \{ S\.mfa = \{ \.\.\.m, err: t\("mfa_bad"\) \}/.test(app),
  "…the code is checked by Supabase; a wrong code says so and stays on the step");
ok(/S\.user \? shell\(\) : S\.mfa \? mfaHtml\(\) : loginHtml/.test(app) && /id="mfa-code" inputmode="numeric" autocomplete="one-time-code"/.test(app) && /data-act="signout"/.test(app.slice(app.indexOf("function mfaHtml"), app.indexOf("async function mfaStep"))),
  "…the step has its own screen with a code box and a way out (sign out)");
ok(["mfa_t", "mfa_enroll_h", "mfa_key", "mfa_verify_h", "mfa_code", "mfa_go", "mfa_bad", "mfa_fail"].every((k) => (app.match(new RegExp(`\\b${k}: "`, "g")) || []).length === 2),
  "…every two-step word in Arabic and English");
console.log(`${n} dashboard checks passed`);
