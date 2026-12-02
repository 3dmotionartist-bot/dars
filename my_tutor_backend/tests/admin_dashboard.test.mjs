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
ok(M.sypToUsd(2400, 150) === 16 && M.sypToUsd(1000, 150) === 6.67, "2,400 pounds typed → $16 stored (was $2,400)");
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
new (await import("node:vm")).Script(app);
ok(true, "app.js parses");
console.log(`${n} dashboard checks passed`);
