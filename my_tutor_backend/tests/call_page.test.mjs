// Session 2 leftovers (N.10): checks on the browser call page (my_tutor_call/index.html), no browser needed.
// Run: node tests/call_page.test.mjs   (part of tests/run.sh)
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const html = readFileSync(join(here, "..", "..", "my_tutor_call", "index.html"), "utf8");
let failed = 0;
const ok = (cond, label) => {
  if (cond) console.log("ok   " + label);
  else { failed++; console.log("FAIL " + label); }
};

ok(/\[hidden\]\s*\{\s*display:\s*none\s*!important;?\s*\}/.test(html), "N.10: a hidden link is never drawn (the empty green button on a computer)");

const m = html.match(/function hasRelay\(list\) \{[\s\S]*?\n  \}/);
ok(!!m, "the page has hasRelay()");
const hasRelay = new Function(m[0] + "; return hasRelay;")();
ok(hasRelay([{ urls: ["stun:s:3478"] }, { urls: ["turn:r:3478"], username: "u", credential: "c" }]), "a list with a turn: address is a relay");
ok(hasRelay([{ urls: "turns:r:443" }]), "… also a single turns: address");
ok(!hasRelay([{ urls: ["stun:s:3478"] }]) && !hasRelay([]) && !hasRelay(null) && !hasRelay(undefined), "STUN only / nothing is not a relay");

const load = html.match(/async function loadRelay\(\) \{[\s\S]*?\n  \}/);
ok(!!load, "the page has loadRelay()");
ok(load && /hasRelay\(j\.iceServers\)/.test(load[0]) && !/j\.source === "cloudflare" &&/.test(load[0]),
  "N.10: the relay is used whatever its source (it was Cloudflare only, so a browser never had one)");

if (failed) { console.log(failed + " FAILED"); process.exit(1); }
