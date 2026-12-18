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

// Build 83 (7.6): a guest on a video link whose camera was busy (NotReadableError) was told "not allowed".
const me = html.match(/function mediaError\(e, video\) \{[\s\S]*?\n  \}/);
ok(!!me, "the page has mediaError()");
const mediaError = new Function(me[0] + "; return mediaError;")();
const err = (name, message = "") => ({ name, message });
const busy = mediaError(err("NotReadableError", "Could not start video source"), true);
ok(busy.key === "busyCam" && busy.voice, "7.6: a busy camera says so and offers voice only");
ok(mediaError(err("TrackStartError"), true).key === "busyBoth" && mediaError(err("AbortError"), true).voice, "TrackStartError / AbortError = busy");
const micBusy = mediaError(err("NotReadableError", "Could not start audio source"), true);
ok(micBusy.key === "busyMic" && !micBusy.voice, "a busy microphone says so, and voice only is not offered");
ok(mediaError(err("NotReadableError"), false).key === "busyMic" && !mediaError(err("NotReadableError"), false).voice, "voice-only try failing = the microphone");
const none = mediaError(err("NotFoundError", "Requested device not found"), true);
ok(none.key === "noBoth" && none.voice, "no camera found: voice only offered");
ok(mediaError(err("DevicesNotFoundError"), false).key === "noMic" && mediaError(err("OverconstrainedError"), true).key === "noBoth", "DevicesNotFound / Overconstrained = not found");
ok(mediaError(err("NotAllowedError"), true).key === "denied" && mediaError(err("SecurityError"), false).key === "deniedMic", "NotAllowed / Security = permission refused");
ok(mediaError(err("TypeError"), true).key === "mediaOther" && mediaError(null, true).key === "mediaOther", "anything else: a plain could-not-start text");
for (const k of ["denied", "deniedMic", "busyCam", "busyMic", "busyBoth", "noCam", "noMic", "noBoth", "mediaOther", "voiceOnly", "retry"]) {
  const n = (html.match(new RegExp("\\b" + k + ": \"", "g")) || []).length;
  ok(n === 2, "text " + k + " is there in Arabic and English");
}
ok(/\$\("voiceOnly"\)\.onclick = \(\) => retryMedia\(false\)/.test(html), "Join with voice only retries without the camera");
ok(/\$\("retryMedia"\)\.onclick/.test(html) && /id="mediaErr"/.test(html), "the Try again button and the reason panel are there");
ok(!/catch \(e\) \{ status\(T\.denied\); note\(T\.denied\); return; \}/.test(html), "every error is no longer shown as not allowed");
ok(/let wantVideo = linkVideo/.test(html) && /if \(linkVideo\) \{ r\.style\.display = "block"/.test(html), "voice only on a video link still shows the other person's video");
ok(/send\("hello", \{ name: myName, video: wantVideo/.test(html), "hello says video:false after voice only");

// Tester 18 Dec: with Realtime's public access off, a page with no sign-in is refused: it says so and offers the apps
ok(/s === "CHANNEL_ERROR" && !peerId\) \{[\s\S]{0,300}status\(T\.appOnly\)/.test(html) && (html.match(/appOnly: "/g) || []).length === 2,
  "a refused join explains that the call opens in the Dars app or web app");

if (failed) { console.log(failed + " FAILED"); process.exit(1); }
