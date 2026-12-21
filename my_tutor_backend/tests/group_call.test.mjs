// Tests for the group-call edge function (group lessons, 21 Dec 2026), with a fake Cloudflare media server and database.
// Run: node --experimental-strip-types tests/group_call.test.mjs   (Node 22.6+; part of tests/run.sh)
import { handle, CF_BASE } from "../supabase/functions/group-call/logic.ts";

let failed = 0;
const ok = (cond, label) => { if (cond) console.log("ok   " + label); else { failed++; console.log("FAIL " + label); } };

const G = "11111111-2222-3333-4444-555555555555";
const JWT = "eyJ.user.sig";
const OFFER = { type: "offer", sdp: "v=0\r\n..." };
const ANSWER = { type: "answer", sdp: "v=0\r\nanswer" };

function deps(over = {}) {
  const calls = { cf: [], rpc: [] };
  const d = {
    appId: "app-1", appToken: "secret-token",
    fetch: async (url, init) => {
      calls.cf.push({ url, method: init.method, body: init.body ? JSON.parse(init.body) : undefined, auth: init.headers.Authorization });
      if (url.endsWith("/sessions/new")) return new Response(JSON.stringify({ sessionId: "sessNEW00001" }), { status: 201 });
      if (url.includes("/tracks/new")) {
        const body = JSON.parse(init.body);
        return body.tracks[0].location === "remote"
          ? new Response(JSON.stringify({ requiresImmediateRenegotiation: true, sessionDescription: { type: "offer", sdp: "pull" }, tracks: body.tracks }), { status: 200 })
          : new Response(JSON.stringify({ sessionDescription: ANSWER, tracks: body.tracks }), { status: 200 });
      }
      return new Response(JSON.stringify({}), { status: 200 });
    },
    rpc: async (jwt, fn, args) => {
      calls.rpc.push([fn, args]);
      if (fn === "group_call_allowed") return true;
      if (fn === "group_call_owns") return args.p_session === "sessMINE0001";
      if (fn === "group_call_session_ok") return args.p_session === "sessPEER0001";
      return false;
    },
    ...over,
  };
  return { d, calls };
}
const req = (body, jwt = JWT) => new Request("https://x.supabase.co/functions/v1/group-call", {
  method: "POST", headers: { "Content-Type": "application/json", ...(jwt ? { Authorization: `Bearer ${jwt}` } : {}) },
  body: JSON.stringify(body),
});

{
  const { d, calls } = deps();
  const r = await handle(req({ action: "publish", group: G, offer: OFFER, tracks: [{ mid: "0", trackName: "u1-video" }] }), d);
  const j = await r.json();
  ok(r.status === 200 && j.sessionId === "sessNEW00001" && j.answer.type === "answer", "publish: a new media-server session, the answer comes back");
  ok(calls.cf[0].url === CF_BASE + "app-1/sessions/new" && calls.cf[1].body.tracks[0].location === "local", "…the camera is sent as a local track");
  ok(calls.cf.every((c) => c.auth === "Bearer secret-token") && !JSON.stringify(j).includes("secret-token"), "…the Cloudflare key is used, never returned");
}
{
  const { d, calls } = deps();
  const r = await handle(req({ action: "publish", group: G, offer: OFFER, tracks: [{ mid: "0", trackName: "a" }] }, ""), d);
  ok(r.status === 401 && calls.cf.length === 0, "no sign-in: refused before anything else");
}
{
  const { d, calls } = deps({ rpc: async (j, fn) => (fn === "group_call_allowed" ? false : true) });
  const r = await handle(req({ action: "publish", group: G, offer: OFFER, tracks: [{ mid: "0", trackName: "a" }] }), d);
  ok(r.status === 403 && calls.cf.length === 0, "not in the group (or the room is closed): refused, the media server is never asked");
}
{
  const { d, calls } = deps({ appId: "", appToken: "" });
  const r = await handle(req({ action: "publish", group: G, offer: OFFER, tracks: [{ mid: "0", trackName: "a" }] }), d);
  ok(r.status === 503 && (await r.json()).error === "not_set_up" && calls.cf.length === 0, "Cloudflare not set up yet: not_set_up, so the app keeps the board and chat");
}
{
  const { d, calls } = deps();
  const r = await handle(req({ action: "publish", group: G, session: "sessOTHER001", offer: OFFER, tracks: [{ mid: "1", trackName: "a" }] }), d);
  ok(r.status === 403 && calls.cf.length === 0, "adding tracks to someone else's session is refused");
}
{
  const { d, calls } = deps();
  const r = await handle(req({ action: "pull", group: G, session: "sessMINE0001", remote: [{ sessionId: "sessPEER0001", trackName: "t-video" }] }), d);
  const j = await r.json();
  ok(r.status === 200 && j.renegotiate === true && j.offer.sdp === "pull" && calls.cf[0].body.tracks[0].location === "remote",
    "pull: a group member's video comes with an offer to answer");
}
{
  const { d, calls } = deps();
  const r = await handle(req({ action: "pull", group: G, session: "sessMINE0001", remote: [{ sessionId: "sessSTRANGER", trackName: "t-video" }] }), d);
  ok(r.status === 403 && calls.cf.length === 0, "pulling a session from outside the group is refused");
}
{
  const { d, calls } = deps();
  const r = await handle(req({ action: "renegotiate", group: G, session: "sessMINE0001", answer: ANSWER }), d);
  ok(r.status === 200 && calls.cf[0].method === "PUT" && calls.cf[0].url.endsWith("/sessions/sessMINE0001/renegotiate"), "renegotiate: the answer goes to the media server");
}
{
  const { d, calls } = deps();
  const r = await handle(req({ action: "close", group: G, session: "sessMINE0001", mids: ["0", "1"] }), d);
  ok(r.status === 200 && calls.cf[0].url.endsWith("/tracks/close") && calls.cf[0].body.force === true, "close: tracks closed (forced when no offer)");
}
{
  const { d } = deps({ fetch: async () => new Response(JSON.stringify({ errorCode: "x" }), { status: 400 }) });
  const r = await handle(req({ action: "publish", group: G, offer: OFFER, tracks: [{ mid: "0", trackName: "a" }] }), d);
  ok(r.status === 502 && (await r.json()).error === "media_server", "a media-server error comes back as media_server, without its details");
}
{
  const { d } = deps();
  const bad = [
    { action: "publish", group: "not-a-uuid", offer: OFFER, tracks: [{ mid: "0", trackName: "a" }] },
    { action: "publish", group: G, offer: { type: "offer", sdp: "x".repeat(20001) }, tracks: [{ mid: "0", trackName: "a" }] },
    { action: "publish", group: G, offer: OFFER, tracks: [{ mid: "0", trackName: "bad name!" }] },
    { action: "pull", group: G, session: "sessMINE0001", remote: [] },
    { action: "fly", group: G },
  ];
  const codes = await Promise.all(bad.map(async (b) => (await handle(req(b), d)).status));
  ok(codes.every((c) => c === 400), "bad requests are refused (group id, oversized offer, track names, empty pull, unknown action)");
}
if (failed) { console.log(failed + " group-call checks FAILED"); process.exit(1); }
console.log("group-call checks passed");
