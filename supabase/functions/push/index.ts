// 푸시 알림 보내기 (Firebase Cloud Messaging HTTP v1)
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
    const { data: saText, error: e1 } = await db.rpc("fcm_service_account");
    if (e1 || !saText) return json({ error: "FCM 열쇠가 아직 없어요" }, 500);
    const at = await accessToken(JSON.parse(saText));
    const { data: toks } = await db.from("push_tokens").select("token,platform").eq("customer_id", b.customerId);
    let sent = 0;
    for (const t of toks || []) {
      const r = await fetch(`https://fcm.googleapis.com/v1/projects/${at.project}/messages:send`, {
        method: "POST", headers: { Authorization: "Bearer " + at.token, "Content-Type": "application/json" },
        body: JSON.stringify({ message: {
          token: t.token,
          notification: { title: String(b.title || "맨슐랭").slice(0, 80), body: String(b.body || "").slice(0, 200) },
          data: { url: String(b.url || "") },
          android: { priority: "HIGH", notification: { channel_id: "manchelin", color: "#2C4233" } },
          apns: { payload: { aps: { sound: "default" } } },
        } }),
      });
      if (r.ok) { sent++; continue; }
      const err = await r.json().catch(() => ({}));
      const code = JSON.stringify(err);
      // 앱을 지웠거나 만료된 폰은 목록에서 빼요
      if (r.status === 404 || /UNREGISTERED|INVALID_ARGUMENT/.test(code)) await db.from("push_tokens").delete().eq("token", t.token);
    }
    return json({ ok: true, sent });
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
