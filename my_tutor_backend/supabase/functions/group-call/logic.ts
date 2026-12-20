// Group lessons (feature 6, 21 Dec 2026): the group call goes through a media server (Cloudflare Realtime SFU),
// because 3 to 7 phones sending video to each other directly would not hold on Syrian mobile data.
// Each person sends their camera and microphone once to the media server and receives the others from it.
//
// The app never sees the Cloudflare key. It asks this function, which checks first with the caller's own sign-in:
//   - the caller is in the group (its tutor, or a student with a paid seat) and the room is open
//     (group_call_allowed: 15 minutes before the start until 2 hours after the end);
//   - a session the caller changes is the caller's own (group_call_owns);
//   - a video or sound the caller asks to receive belongs to someone in the same group (group_call_session_ok).
//
// Actions (POST, JSON body; "group" is the group lesson id):
//   publish      { group, offer, tracks:[{mid, trackName}], session? } -> { sessionId, answer, tracks }
//                (no session: a new one is made for the caller; the app then records it with group_call_publish)
//   pull         { group, session, remote:[{sessionId, trackName}] } -> { offer?, renegotiate, tracks }
//   renegotiate  { group, session, answer }                         -> { ok }
//   close        { group, session, mids:[...], offer? }              -> { answer?, tracks }
// Not set up (no CF_REALTIME_APP_ID / CF_REALTIME_APP_TOKEN secrets) -> 503 { error: "not_set_up" }: the app
// keeps the board and the chat and shows that video is not available yet.

export type Sdp = { type: "offer" | "answer"; sdp: string };
export type Deps = {
  appId: string;
  appToken: string;
  fetch: typeof fetch;
  /** Calls a database function as the caller (their own sign-in). */
  rpc: (jwt: string, fn: string, args: Record<string, unknown>) => Promise<unknown>;
};

export const CF_BASE = "https://rtc.live.cloudflare.com/v1/apps/";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SESSION = /^[A-Za-z0-9_-]{8,128}$/;
const TRACK = /^[A-Za-z0-9_-]{1,64}$/;
const MAX_SDP = 20000;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const isSdp = (x: unknown, type: "offer" | "answer"): x is Sdp =>
  !!x && typeof x === "object" && (x as Sdp).type === type && typeof (x as Sdp).sdp === "string"
  && (x as Sdp).sdp.length > 0 && (x as Sdp).sdp.length <= MAX_SDP;

export async function handle(req: Request, d: Deps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  const auth = req.headers.get("Authorization") ?? "";
  const jwt = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  if (!jwt) return json({ error: "sign_in" }, 401);

  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return json({ error: "bad_request" }, 400); }
  const action = String(b.action ?? "");
  const group = String(b.group ?? "");
  if (!UUID.test(group)) return json({ error: "bad_request" }, 400);

  // Membership and the room's hours first, so nobody learns whether video is set up without being in a group.
  const allowed = await d.rpc(jwt, "group_call_allowed", { p_group: group }).catch(() => false);
  if (allowed !== true) return json({ error: "not_allowed" }, 403);
  if (!d.appId || !d.appToken) return json({ error: "not_set_up" }, 503);

  const cf = async (method: string, path: string, body?: unknown) => {
    const r = await d.fetch(CF_BASE + encodeURIComponent(d.appId) + path, {
      method,
      headers: { Authorization: `Bearer ${d.appToken}`, "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok || (data && typeof data === "object" && (data as Record<string, unknown>).errorCode)) {
      throw new Error("media_server");
    }
    return data as Record<string, unknown>;
  };
  const owns = async (session: unknown) =>
    typeof session === "string" && SESSION.test(session)
    && (await d.rpc(jwt, "group_call_owns", { p_group: group, p_session: session }).catch(() => false)) === true;

  try {
    if (action === "publish") {
      if (!isSdp(b.offer, "offer")) return json({ error: "bad_request" }, 400);
      const tracks = Array.isArray(b.tracks) ? b.tracks : [];
      if (tracks.length === 0 || tracks.length > 4) return json({ error: "bad_request" }, 400);
      for (const t of tracks) {
        if (!t || typeof t !== "object" || typeof t.mid !== "string" || !TRACK.test(String(t.trackName ?? ""))) {
          return json({ error: "bad_request" }, 400);
        }
      }
      let session = b.session as string | undefined;
      if (session !== undefined && session !== null) {
        if (!(await owns(session))) return json({ error: "not_allowed" }, 403);
      } else {
        const s = await cf("POST", "/sessions/new");
        session = String(s.sessionId ?? "");
        if (!SESSION.test(session)) throw new Error("media_server");
      }
      const r = await cf("POST", `/sessions/${session}/tracks/new`, {
        sessionDescription: b.offer,
        tracks: tracks.map((t: Record<string, unknown>) => ({ location: "local", mid: String(t.mid), trackName: String(t.trackName) })),
      });
      return json({ sessionId: session, answer: r.sessionDescription ?? null, tracks: r.tracks ?? [] });
    }

    if (action === "pull") {
      if (!(await owns(b.session))) return json({ error: "not_allowed" }, 403);
      const remote = Array.isArray(b.remote) ? b.remote : [];
      if (remote.length === 0 || remote.length > 24) return json({ error: "bad_request" }, 400);
      const seen = new Map<string, boolean>();
      for (const t of remote) {
        const sid = String(t?.sessionId ?? "");
        if (!SESSION.test(sid) || !TRACK.test(String(t?.trackName ?? ""))) return json({ error: "bad_request" }, 400);
        if (!seen.has(sid)) {
          seen.set(sid, (await d.rpc(jwt, "group_call_session_ok", { p_group: group, p_session: sid }).catch(() => false)) === true);
        }
        if (!seen.get(sid)) return json({ error: "not_allowed" }, 403);
      }
      const r = await cf("POST", `/sessions/${b.session}/tracks/new`, {
        tracks: remote.map((t: Record<string, unknown>) => ({ location: "remote", sessionId: String(t.sessionId), trackName: String(t.trackName) })),
      });
      return json({ offer: r.sessionDescription ?? null, renegotiate: r.requiresImmediateRenegotiation === true, tracks: r.tracks ?? [] });
    }

    if (action === "renegotiate") {
      if (!(await owns(b.session))) return json({ error: "not_allowed" }, 403);
      if (!isSdp(b.answer, "answer")) return json({ error: "bad_request" }, 400);
      await cf("PUT", `/sessions/${b.session}/renegotiate`, { sessionDescription: b.answer });
      return json({ ok: true });
    }

    if (action === "close") {
      if (!(await owns(b.session))) return json({ error: "not_allowed" }, 403);
      const mids = Array.isArray(b.mids) ? b.mids.map(String).filter((m) => m.length > 0 && m.length <= 16) : [];
      if (mids.length === 0 || mids.length > 24) return json({ error: "bad_request" }, 400);
      const body: Record<string, unknown> = { tracks: mids.map((mid) => ({ mid })), force: !isSdp(b.offer, "offer") };
      if (isSdp(b.offer, "offer")) body.sessionDescription = b.offer;
      const r = await cf("PUT", `/sessions/${b.session}/tracks/close`, body);
      return json({ answer: r.sessionDescription ?? null, tracks: r.tracks ?? [] });
    }
  } catch {
    return json({ error: "media_server" }, 502);
  }
  return json({ error: "bad_request" }, 400);
}
