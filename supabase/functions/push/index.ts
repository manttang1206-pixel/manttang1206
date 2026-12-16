// 푸시 알림 보내기 — 안드로이드: Firebase Cloud Messaging HTTP v1 / 아이폰: Apple APNs (토큰 방식)
// 요청: { action: 'send', customerId, title, body, url }  — DB(x-cron-secret) 또는 관리자만
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region, x-cron-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });

const b64url = (buf: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof buf === "string" ? new TextEncoder().encode(buf) : new Uint8Array(buf as ArrayBuffer);
  let s = ""; for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
let cached: { token: string; exp: number; project: string } | null = null;
async function accessToken(sa: { client_email: string; private_key: string; project_id: string }) {
  if (cached && cached.exp > Date.now() + 60_000) return cached;
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({ iss: sa.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600 }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(head + "." + claim));
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=" + head + "." + claim + "." + b64url(sig),
  });
  const t = await r.json();
  if (!r.ok) throw new Error("FCM 인증 실패: " + (t.error_description || t.error));
  cached = { token: t.access_token, exp: Date.now() + t.expires_in * 1000, project: sa.project_id };
  return cached;
}

// ---------- 아이폰 (APNs) ----------
type Apns = { key_id: string; team_id: string; p8: string; bundle: string; sandbox?: boolean };
let apnsJwt: { jwt: string; exp: number } | null = null;
async function apnsToken(k: Apns) {
  if (apnsJwt && apnsJwt.exp > Date.now()) return apnsJwt.jwt;
  const head = b64url(JSON.stringify({ alg: "ES256", kid: k.key_id }));
  const claim = b64url(JSON.stringify({ iss: k.team_id, iat: Math.floor(Date.now() / 1000) }));
  const pem = k.p8.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  // WebCrypto는 JWT가 원하는 r||s 형식(64바이트)으로 서명을 돌려줘요
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(head + "." + claim));
  apnsJwt = { jwt: head + "." + claim + "." + b64url(sig), exp: Date.now() + 40 * 60_000 }; // 애플은 20~60분마다 새로 만들라고 해요
  return apnsJwt.jwt;
}
async function sendApns(k: Apns, token: string, title: string, body: string, url: string) {
  const host = k.sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  const r = await fetch(`https://${host}/3/device/${token}`, {
    method: "POST",
    headers: { authorization: "bearer " + await apnsToken(k), "apns-topic": k.bundle, "apns-push-type": "alert", "apns-priority": "10", "content-type": "application/json" },
    body: JSON.stringify({ aps: { alert: { title, body }, sound: "default" }, url }),
  });
  if (r.ok) return { ok: true, gone: false };
  const e = await r.json().catch(() => ({} as { reason?: string }));
  // 앱을 지웠거나 잘못된 토큰이면 목록에서 빼요
  return { ok: false, gone: r.status === 410 || /BadDeviceToken|Unregistered|DeviceTokenNotForTopic/.test(String(e.reason)), reason: e.reason };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    // 누가 보냈는지 확인: DB 예약 작업(x-cron-secret) 또는 관리자
    let ok = !!Deno.env.get("CRON_SECRET") && req.headers.get("x-cron-secret") === Deno.env.get("CRON_SECRET");
    if (!ok) {
      const uc = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
      const { data: { user } } = await uc.auth.getUser();
      if (user) { const { data: a } = await db.from("admins").select("user_id").eq("user_id", user.id).maybeSingle(); ok = !!a; }
    }
    if (!ok) return json({ error: "권한이 없어요" }, 403);

    const b = await req.json();
    if (b.action !== "send") return json({ error: "알 수 없는 요청이에요" }, 400);
    const { data: toks } = await db.from("push_tokens").select("token,platform").eq("customer_id", b.customerId);
    const title = String(b.title || "맨슐랭").slice(0, 80), body = String(b.body || "").slice(0, 200), link = String(b.url || "");
    const android = (toks || []).filter((t) => t.platform !== "ios"), ios = (toks || []).filter((t) => t.platform === "ios");
    let sent = 0;
    const errors: string[] = [];
    if (android.length) {
      const { data: saText, error: e1 } = await db.rpc("fcm_service_account");
      if (e1 || !saText) errors.push("FCM 열쇠가 아직 없어요");
      else {
        const at = await accessToken(JSON.parse(saText));
        for (const t of android) {
          const r = await fetch(`https://fcm.googleapis.com/v1/projects/${at.project}/messages:send`, {
            method: "POST", headers: { Authorization: "Bearer " + at.token, "Content-Type": "application/json" },
            body: JSON.stringify({ message: {
              token: t.token,
              notification: { title, body },
              data: { url: link },
              android: { priority: "HIGH", notification: { channel_id: "manchelin", color: "#2C4233" } },
            } }),
          });
          if (r.ok) { sent++; continue; }
          const code = JSON.stringify(await r.json().catch(() => ({})));
          // 앱을 지웠거나 만료된 폰은 목록에서 빼요
          if (r.status === 404 || /UNREGISTERED|INVALID_ARGUMENT/.test(code)) await db.from("push_tokens").delete().eq("token", t.token);
          else errors.push("fcm " + r.status);
        }
      }
    }
    if (ios.length) {
      const { data: kText, error: e2 } = await db.rpc("apns_key");
      if (e2 || !kText) errors.push("APNs 열쇠가 아직 없어요");
      else {
        const k = JSON.parse(kText) as Apns;
        for (const t of ios) {
          const r = await sendApns(k, t.token, title, body, link);
          if (r.ok) { sent++; continue; }
          if (r.gone) await db.from("push_tokens").delete().eq("token", t.token);
          else errors.push("apns " + r.reason);
        }
      }
    }
    return json({ ok: true, sent, errors });
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
